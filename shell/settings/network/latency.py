"""Read-only, direct DNS measurements over the current system route."""
from concurrent.futures import ThreadPoolExecutor
import re
import shutil
import statistics
import subprocess
from urllib.parse import urlsplit


# DNS A query for example.com. The message ID is zero for HTTPS (RFC 8484).
QUERY = bytes.fromhex('0000 0100 0001 0000 0000 0000') + b'\x07example\x03com\x00\x00\x01\x00\x01'


def https_ms(ip, url):
    host = urlsplit(url).hostname
    address = f'[{ip}]' if ':' in ip else ip
    # Pin the IP while keeping the hostname for certificate checks, SNI and HTTP.
    output = subprocess.check_output([
        'curl', '-q', '--silent', '--fail', '--noproxy', '*', '--max-time', '2',
        '--max-filesize', '65535', '--resolve', f'{host}:443:{address}',
        '--header', 'Content-Type: application/dns-message', '--header', 'Accept: application/dns-message',
        '--data-binary', '@-', '--write-out', '\\n%{http_code} %{content_type} %{time_total}', url,
    ], input=QUERY, timeout=3, stderr=subprocess.DEVNULL)
    body, _, stats = output.rpartition(b'\n')
    # Require a successful, untruncated DNS response with the same question and an answer.
    if (not stats.startswith(b'200 application/dns-message ') or len(body) <= len(QUERY)
            or body[:2] != QUERY[:2] or body[2] & 0xfa != 0x80 or body[3] & 15
            or body[4:6] != QUERY[4:6] or body[6:8] == b'\x00\x00'
            or body[12:len(QUERY)].lower() != QUERY[12:]):
        raise ValueError('Invalid HTTPS DNS response.')
    return float(stats.split()[-1]) * 1000


def dig_ms(ip, hostname):
    args = ['dig', '-r', '-u', '@' + ip, 'example.com.', 'A', '+tries=1', '+timeout=2',
            '+noall', '+comments', '+stats']
    if hostname:
        args.extend(['+tls', '+tls-ca', '+tls-hostname=' + hostname])
    output = subprocess.check_output(args, timeout=3, stderr=subprocess.DEVNULL, text=True)
    elapsed = re.search(r'Query time: (\d+) usec', output)
    if not elapsed or 'status: NOERROR,' not in output or not re.search(r'ANSWER: [1-9]', output):
        raise ValueError('No DNS answer.')
    return int(elapsed[1]) / 1000


def measure(mode, targets, selected):
    tool = 'curl' if mode == 'https' else 'dig'
    if not shutil.which(tool):
        raise RuntimeError('Install ' + ('curl' if tool == 'curl' else 'bind (dig)') + ' to test DNS latency.')
    probe = https_ms if mode == 'https' else dig_ms

    def sample(target):
        times = []
        for _ in range(3):
            try:
                times.append(probe(*target))
            except (OSError, ValueError, subprocess.SubprocessError):
                times.append(float('inf'))
        middle = statistics.median(times)
        return middle if middle != float('inf') else None

    with ThreadPoolExecutor(max_workers=6) as pool:
        timings = dict(zip(targets, pool.map(sample, targets.values())))
    valid = [name for name, ms in timings.items() if ms is not None]
    # Keep the current selection on a tie, or if no resolver responded reliably.
    best = min(valid, key=lambda name: (timings[name], name != selected), default='')
    return dict(timings=timings, best=best)
