"""DNS timings and selection with no network access or changes to profiles."""
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'shell/settings/network'))
import latency
import network

UUID = '00000000-0000-4000-8000-000000000000'
DRAFT = dict(mode='tls', provider='Cisco OpenDNS', profileId='', addresses='', host='', url='')


class LatencyTests(unittest.TestCase):
    @patch.object(latency, 'measure')
    def test_selected_uses_only_cisco(self, measure):
        network.test_latency(UUID, [4, 6], DRAFT, False)
        measure.assert_called_once_with('tls', {'Cisco OpenDNS': ('208.67.222.222', 'dns.opendns.com')},
                                        'Cisco OpenDNS')

    @patch.object(latency, 'measure')
    def test_comparison_includes_only_configured_endpoints(self, measure):
        network.test_latency(UUID, [4], DRAFT, True)
        self.assertEqual(set(measure.call_args.args[1]), {'Cisco OpenDNS', 'Cloudflare', 'Google', 'Quad9'})
        draft = dict(DRAFT, mode='https', profileId='abc123', addresses='1.2.3.4',
                     url='https://dns.example.org/dns-query')
        network.test_latency(UUID, [4], draft, True)
        servers = measure.call_args.args[1]
        self.assertEqual(servers['NextDNS'], ('45.90.28.0', 'https://dns.nextdns.io/abc123'))
        self.assertEqual(servers['Custom'], ('1.2.3.4', draft['url']))
        self.assertEqual(servers['Cisco OpenDNS'], ('208.67.222.222', 'https://dns.opendns.com/dns-query'))
        network.test_latency(UUID, [6], dict(draft, mode='plain', addresses=''), True)
        self.assertNotIn('NextDNS', measure.call_args.args[1])
        self.assertEqual(measure.call_args.args[1]['Cisco OpenDNS'], ('2620:119:35::35', ''))

    @patch('latency.shutil.which', return_value='/usr/bin/dig')
    def test_median_timeouts_and_ties(self, which):
        samples = {'a': iter([1, 30, 32]), 'b': iter([20, 15, None]),
                   'c': iter([3, None, None]), 'd': iter([20, 20, 21])}

        def probe(name, host):
            value = next(samples[name])
            if value is None:
                raise subprocess.TimeoutExpired('dig', 2)
            return value

        with patch.object(latency, 'dig_ms', side_effect=probe):
            result = latency.measure('plain', {name: (name, '') for name in samples}, 'd')
        self.assertEqual(result, dict(best='d', timings={'a': 30, 'b': 20, 'c': None, 'd': 20}))

    @patch('latency.shutil.which', return_value='/usr/bin/curl')
    @patch.object(latency, 'https_ms', side_effect=ValueError('invalid reply'))
    def test_all_failed(self, probe, which):
        result = latency.measure('https', {'Custom': ('1.2.3.4', 'https://dns.example.org/query')}, 'Custom')
        self.assertEqual(result, dict(timings={'Custom': None}, best=''))
        self.assertEqual(probe.call_count, 3)

    @patch('latency.subprocess.check_output')
    def test_https_requires_dns_answer(self, run):
        stats = b'\n200 application/dns-message 0.025'
        answer = b'\x00\x00\x81\x80\x00\x01\x00\x01' + latency.QUERY[8:]
        run.return_value = answer + bytes.fromhex('c00c000100010000003c0004c0000201') + stats
        url = 'https://dns.opendns.com/dns-query'
        self.assertEqual(latency.https_ms('208.67.222.222', url), 25)
        self.assertIn('dns.opendns.com:443:208.67.222.222', run.call_args.args[0])
        for reply in (b'bad', latency.QUERY, answer, answer[:3] + b'\x82' + answer[4:] + b'x'):
            run.return_value = reply + stats
            with self.assertRaises(ValueError):
                latency.https_ms('208.67.222.222', url)

    @patch('latency.subprocess.check_output')
    def test_tls_checks_hostname_and_success(self, run):
        run.return_value = 'status: NOERROR, ANSWER: 2,\n;; Query time: 7215 usec'
        self.assertEqual(latency.dig_ms('1.1.1.1', 'one.one.one.one'), 7.215)
        self.assertIn('+tls-ca', run.call_args.args[0])
        self.assertIn('+tls-hostname=one.one.one.one', run.call_args.args[0])
        run.return_value = 'status: SERVFAIL, ANSWER: 0,\n;; Query time: 70 usec'
        with self.assertRaises(ValueError):
            latency.dig_ms('1.1.1.1', 'one.one.one.one')


if __name__ == '__main__':
    unittest.main()
