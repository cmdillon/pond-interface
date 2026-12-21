"""Encode a per-profile DoH endpoint in a systemd template instance."""
import base64
import hashlib
from ipaddress import ip_address
import os
import re
import sys
from urllib.parse import urlsplit
from uuid import UUID


def hostname(value):
    if len(value) > 253 or not all(re.fullmatch(r'[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?', part)
                                   for part in value.split('.')):
        raise ValueError('Enter a DNS server hostname, such as dns.quad9.net.')
    return value.lower()


def instance(uuid, address, endpoint):
    url = urlsplit(endpoint)
    if (url.scheme != 'https' or not url.hostname or url.netloc != url.hostname
            or not re.fullmatch(r'/[a-zA-Z0-9_./~-]+', url.path) or url.query or url.fragment):
        raise ValueError('Use an HTTPS URL with a hostname and path, without credentials or a query.')
    hostname(url.hostname)
    ip = ip_address(address)
    if ip.is_loopback or ip.is_unspecified or ip.is_multicast or '%' in address:
        raise ValueError('Enter the remote IP address of the HTTPS server.')
    data = f'{ip} {endpoint}'.encode()
    key = UUID(uuid).hex + '-' + base64.urlsafe_b64encode(data).decode().rstrip('=')
    if len(key) > 220:
        raise ValueError('This HTTPS endpoint is too long.')
    return key


def unpack(key):
    uuid, encoded = key.split('-', 1)
    address, endpoint = base64.urlsafe_b64decode(encoded + '===').decode().split(' ', 1)
    if key != instance(uuid, address, endpoint):
        raise ValueError('Invalid DNS proxy configuration.')
    return address, endpoint


def listener(key):
    # Avoid both of resolved's stub listeners and the usual localhost address.
    digest = hashlib.sha256(key.encode()).digest()
    return f'127.{1 + digest[0] % 254}.{digest[1]}.{digest[2]}'


def stamp(address, endpoint):
    # A DNS stamp pins the upstream IP without a plaintext bootstrap lookup.
    def field(text):
        data = text.encode()
        return bytes([len(data)]) + data

    url = urlsplit(endpoint)
    addr = f'[{address}]' if ':' in address else address
    raw = b'\x02' + bytes(8) + field(addr) + b'\x00' + field(url.hostname) + field(url.path)
    return 'sdns://' + base64.urlsafe_b64encode(raw).decode().rstrip('=')


if __name__ == '__main__':
    key = sys.argv[1]
    upstream = stamp(*unpack(key))
    os.execv('/usr/bin/dnsproxy', ['dnsproxy', '-l', listener(key), '-p', '53', '-u', upstream])
