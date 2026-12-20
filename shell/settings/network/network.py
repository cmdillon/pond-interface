"""NetworkManager operations for Pond's Network page. Never request secrets."""
import json
from ipaddress import ip_address
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import time
from uuid import UUID, uuid4

import doh

PROVIDERS = {
    'Cisco OpenDNS': ('208.67.222.222 208.67.220.220 2620:119:35::35 2620:119:53::53',
                      'dns.opendns.com', 'https://dns.opendns.com/dns-query'),
    'Cloudflare': ('1.1.1.1 1.0.0.1 2606:4700:4700::1111 2606:4700:4700::1001',
                   'one.one.one.one', 'https://cloudflare-dns.com/dns-query'),
    'Google': ('8.8.8.8 8.8.4.4 2001:4860:4860::8888 2001:4860:4860::8844',
               'dns.google', 'https://dns.google/dns-query'),
    'NextDNS': ('45.90.28.0 45.90.30.0 2a07:a8c0:: 2a07:a8c1::',
                '{id}.dns.nextdns.io', 'https://dns.nextdns.io/{id}'),
    'Quad9': ('9.9.9.9 149.112.112.112 2620:fe::fe 2620:fe::9',
              'dns.quad9.net', 'https://dns.quad9.net/dns-query'),
}
KINDS = {'802-3-ethernet': 'Ethernet', '802-11-wireless': 'Wi-Fi',
         'vpn': 'VPN', 'wireguard': 'VPN'}
FIELDS = ('connection.type,connection.dns-over-tls,ipv4.method,ipv4.ignore-auto-dns,ipv4.dns,'
          'ipv6.method,ipv6.ignore-auto-dns,ipv6.dns,connection.autoconnect,'
          'IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.DNS')


def run(*args):
    p = subprocess.run(args, text=True, capture_output=True, timeout=60)
    if p.returncode:
        raise RuntimeError(p.stderr.strip() or f'{args[0]} failed.')
    return p.stdout


def nm(*args):
    return run('nmcli', '--wait', '40', '--terse', '--escape', 'no', *args)


def profiles():
    rows = []
    for line in nm('-f', 'UUID,TYPE,STATE,DEVICE,NAME', 'connection', 'show').splitlines():
        uuid, kind, state, device, name = line.split(':', 4)
        if kind in KINDS:
            rows.append(dict(uuid=uuid, kind=KINDS[kind], name=name, device=device,
                             active=state == 'activated', state=state))
    return rows


def resolved():
    try:
        return 'systemd-resolved' in run(
            'busctl', 'get-property', 'org.freedesktop.NetworkManager',
            '/org/freedesktop/NetworkManager/DnsManager',
            'org.freedesktop.NetworkManager.DnsManager', 'Mode')
    except (RuntimeError, OSError):
        return False


def proxy_available():
    return Path('/usr/bin/dnsproxy').is_file() and any(
        (prefix / 'pond-interface/doh.py').is_file() and
        (prefix / 'systemd/system/pond-doh@.service').is_file()
        for prefix in (Path('/usr/lib'), Path('/usr/local/lib')))


def proxy_key(uuid, servers):
    if not servers.startswith('127.'):
        return ''
    pattern = f'pond-doh@{UUID(uuid).hex}-*.service'
    # Persistent instances are linked here by systemctl enable.
    for unit in Path('/etc/systemd/system/multi-user.target.wants').glob(pattern):
        key = unit.stem.removeprefix('pond-doh@')
        if doh.listener(key) == servers:
            return key
    return ''


def read_profile(uuid):
    values = nm('-g', FIELDS, 'connection', 'show', 'uuid', uuid).splitlines()
    kind, tls, v4, auto4, dns4, v6, auto6, dns6, auto = values[:9]
    if KINDS.get(kind) not in ('Ethernet', 'Wi-Fi'):
        raise ValueError('Use the VPN editor for this profile.')
    live = dict(zip(('ipv4', 'gateway', 'dns4', 'ipv6', 'dns6'),
                    (v.replace(' | ', '\n') for v in values[9:])))
    families = [n for n, method in [(4, v4), (6, v6)] if method in ('auto', 'manual', 'dhcp')]
    servers = [s for s in re.split(r'[,|\s]+', dns4 + ',' + dns6) if s]
    key = proxy_key(uuid, dns4)
    mode, host, url = 'plain', '', ''
    if key:
        mode = 'https'
        addr, url = doh.unpack(key)
        addresses = [addr]
    else:
        addresses = [s.split('#')[0] for s in servers]
        names = {s.partition('#')[2] for s in servers}
        if tls == '2' and len(names) == 1 and '' not in names:
            mode, host = 'tls', names.pop()
        elif not servers and auto4 == auto6 == 'no' and tls == '-1':
            mode = 'auto'
        elif tls not in ('0', '-1') or any('://' in s or '#' in s for s in servers):
            mode = 'other'
    if mode != 'auto' and any(flag == 'no' for n, flag in [(4, auto4), (6, auto6)] if n in families):
        mode = 'other'
    provider, profile_id = 'Custom', ''
    for name, (ips, tls_name, endpoint) in PROVIDERS.items():
        if name == 'NextDNS':
            if mode not in ('tls', 'https'):
                continue
            candidate = host.split('.')[0] if mode == 'tls' else url.rsplit('/', 1)[-1]
            if not re.fullmatch('[a-z0-9]{6}', candidate):
                continue
            tls_name = tls_name.format(id=candidate)
            endpoint = endpoint.format(id=candidate)
        expected = [ip for ip in ips.split() if ip_address(ip).version in families]
        if ((mode == 'https' and endpoint == url and addresses == expected[:1]) or
                (addresses == expected and (mode == 'plain' or mode == 'tls' and host == tls_name))):
            provider = name
            if name == 'NextDNS':
                profile_id = candidate
            break
    return dict(mode=mode, provider=provider, profileId=profile_id, addresses=', '.join(addresses), host=host, url=url,
                families=families, key=key, auto=auto == 'yes', live=live, snapshot=values[:8])


def endpoint(uuid, families, requested):
    """Validate the same server addresses and names for both probes and saves."""
    mode, provider = requested['mode'], requested['provider']
    if mode not in ('plain', 'tls', 'https') or not families:
        raise ValueError('Choose an available DNS mode.')
    if provider == 'Custom':
        ips, host, url = (requested[k].strip() for k in ('addresses', 'host', 'url'))
        if mode == 'https' and len(re.split(r'[,\s]+', ips)) != 1:
            raise ValueError('Enter one HTTPS server IP address.')
    else:
        ips, host, url = PROVIDERS[provider]
        if provider == 'NextDNS':
            if mode == 'plain':
                raise ValueError('Use TLS or HTTPS with a NextDNS profile ID.')
            profile_id = requested.get('profileId', '').strip().lower()
            if not re.fullmatch('[a-z0-9]{6}', profile_id):
                raise ValueError('Enter the six-character NextDNS profile ID.')
            host, url = host.format(id=profile_id), url.format(id=profile_id)

    addresses = []
    for raw in re.split(r'[,\s]+', ips):
        ip = ip_address(raw)
        if ip.is_unspecified or ip.is_multicast or '%' in raw:
            raise ValueError('Enter a DNS server IP address.')
        if ip.version not in families:
            if provider == 'Custom':
                raise ValueError(f'IPv{ip.version} is disabled on this connection.')
            continue
        addresses.append(ip)
    if not addresses:
        raise ValueError('Enter an IP address supported by this connection.')
    if mode == 'https':
        if 4 not in families:
            raise ValueError('The local HTTPS proxy requires IPv4 on this connection.')
        key = doh.instance(uuid, str(addresses[0]), url)
        return addresses[:1], url, key
    return addresses, doh.hostname(host) if mode == 'tls' else '', ''


def plan(uuid, current, requested):
    mode = requested['mode']
    families = current['families']
    if not families:
        raise ValueError('Enable IPv4 or IPv6 before changing DNS.')
    if mode in ('tls', 'https') and not resolved():
        raise ValueError('Encrypted DNS requires NetworkManager with systemd-resolved.')
    servers = {4: [], 6: []}
    key = ''
    if mode != 'auto':
        addresses, name, key = endpoint(uuid, families, requested)
        if key:
            servers[4].append(doh.listener(key))
        else:
            for ip in addresses:
                servers[ip.version].append(str(ip) + ('#' + name if name else ''))
    args = ['connection.dns-over-tls', {'auto': 'default', 'tls': 'yes'}.get(mode, 'no')]
    for n in families:
        args += [f'ipv{n}.ignore-auto-dns', 'no' if mode == 'auto' else 'yes',
                 f'ipv{n}.dns', ','.join(servers[n])]
    return args, key


def proxy(key, enable):
    unit = f'pond-doh@{key}.service'
    run('systemctl', 'enable' if enable else 'disable', '--now', unit)


def check_proxy(key):
    for _ in range(20):
        try:
            with socket.create_connection((doh.listener(key), 53), timeout=0.15):
                break
        except OSError:
            time.sleep(0.1)
    else:
        raise RuntimeError('DNS proxy did not start.')
    run('systemctl', 'is-active', f'pond-doh@{key}.service')


def save_dns(uuid, row, request):
    current = read_profile(uuid)
    if current['snapshot'] != request['snapshot']:
        raise ValueError('The profile changed. Reopen it before applying DNS.')
    args, key = plan(uuid, current, request)
    old = current['key']
    if key and not proxy_available():
        raise ValueError('Install dnsproxy and the Pond HTTPS service first.')
    if key:
        proxy(key, True)
    try:
        if key:
            check_proxy(key)
        # Authorization can take time. Do not overwrite a subsequent edit.
        if key and read_profile(uuid)['snapshot'] != current['snapshot']:
            raise ValueError('The profile changed. Reopen it before applying DNS.')
        nm('connection', 'modify', 'uuid', uuid, *args)
    except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired):
        if key and key != old:
            proxy(key, False)
        raise
    if row['active']:
        try:
            device = row['device']
            if nm('-g', 'GENERAL.CON-UUID', 'device', 'show', device).strip() != uuid:
                return 'DNS saved. Reconnect to apply it.'
            nm('device', 'reapply', device)
        except (RuntimeError, subprocess.TimeoutExpired):
            return 'DNS saved. Reconnect to apply it.'
    if old and old != key:
        try:
            proxy(old, False)
        except (RuntimeError, subprocess.TimeoutExpired):
            return 'DNS saved. The previous proxy could not be stopped.'
    return 'DNS saved'


def test_latency(uuid, families, request, compare):
    import latency

    provider = request['provider']
    candidates = list(PROVIDERS) + ['Custom'] if compare else [provider]
    targets = {}
    for name in candidates:
        try:
            addresses, server, _ = endpoint(uuid, families, dict(request, provider=name))
        except ValueError:
            # NextDNS needs a profile ID and Custom needs a complete endpoint.
            if compare and name in ('NextDNS', 'Custom'):
                continue
            raise
        targets[name] = (str(addresses[0]), server)
    return latency.measure(request['mode'], targets, provider)


def profile_name(value):
    name = value.strip()
    if not name or len(name.splitlines()) != 1:
        raise ValueError('Enter a connection name on one line.')
    return name


def main(args):
    action = args[0]
    rows = profiles()
    if action == 'list':
        return dict(rows=rows, editor=bool(shutil.which('nm-connection-editor')),
                    providers=PROVIDERS, tls=resolved(), https=proxy_available())
    if action == 'add-ethernet':
        name = profile_name(args[2])
        if any(r['kind'] == 'Ethernet' and r['name'] == name for r in rows):
            raise ValueError('An Ethernet profile with this name already exists.')
        uuid = str(uuid4())
        # Let the user configure the new profile before it can take over a link.
        nm('connection', 'add', 'type', 'ethernet', 'con-name', name, 'ifname', '*',
           'connection.uuid', uuid, 'connection.autoconnect', 'no')
        return dict(rows=profiles(), uuid=uuid, details=read_profile(uuid))
    uuid = str(UUID(args[1]))
    row = next((r for r in rows if r['uuid'] == uuid), None)
    if not row:
        raise ValueError('Connection no longer available.')
    message = ''
    if action == 'latency':
        return test_latency(uuid, read_profile(uuid)['families'], json.load(sys.stdin), args[2] == 'fastest')
    if action == 'dns':
        message = save_dns(uuid, row, json.load(sys.stdin))
    elif action in ('forget', 'remove'):
        allowed = ('Wi-Fi',) if action == 'forget' else ('Ethernet', 'VPN')
        if row['kind'] not in allowed:
            raise ValueError('This action does not match the connection type.')
        if row['state']:
            raise ValueError('Disconnect this profile before removing it.')
        key = read_profile(uuid)['key'] if row['kind'] != 'VPN' else ''
        nm('connection', 'delete', 'uuid', uuid)
        if key:
            try:
                proxy(key, False)
            except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
                raise RuntimeError('Profile removed. The DNS proxy could not be stopped.') from error
        return dict(rows=profiles(), message='', details={})
    elif action == 'rename':
        nm('connection', 'modify', 'uuid', uuid, 'connection.id', profile_name(args[2]))
    elif action == 'auto':
        nm('connection', 'modify', 'uuid', uuid, 'connection.autoconnect', args[2])
    elif action in ('up', 'down'):
        nm('connection', action, 'uuid', uuid)
    elif action != 'details':
        raise ValueError('Unknown action.')
    return dict(rows=profiles(), message=message,
                details=read_profile(uuid) if row['kind'] != 'VPN' else {})


if __name__ == '__main__':
    try:
        print(json.dumps(main(sys.argv[1:])))
    except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired, KeyError) as error:
        print(json.dumps(dict(error=str(error))))
