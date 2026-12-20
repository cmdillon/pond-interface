"""Exercise the settings backend without changing any NetworkManager profiles."""
import shutil
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import call, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'shell/settings/network'))
import doh
import network

UUID = '00000000-0000-4000-8000-000000000000'
CURRENT = dict(families=[4, 6], key='', snapshot=['initial'])
NEXT = dict(mode='https', provider='NextDNS', profileId='A1B2c3', snapshot=['initial'])


class EthernetProfileTests(unittest.TestCase):
    @patch.object(network, 'read_profile', return_value=dict(auto=False))
    @patch.object(network, 'nm')
    def test_create_without_switching_connections(self, nm, read):
        active = f'{UUID}:802-3-ethernet:activated:eth0:Home'
        new_id = '00000000-0000-4000-8000-000000000001'
        nm.side_effect = [active, '', active + f'\n{new_id}:802-3-ethernet:::Office: desk']
        with patch.object(network, 'uuid4', return_value=new_id):
            result = network.main(['add-ethernet', '', '  Office: desk  '])
        self.assertEqual(result['uuid'], new_id)
        self.assertEqual(nm.call_count, 3)
        self.assertEqual(nm.call_args_list[1], call(
            'connection', 'add', 'type', 'ethernet', 'con-name', 'Office: desk', 'ifname', '*',
            'connection.uuid', result['uuid'], 'connection.autoconnect', 'no'))
        self.assertEqual([r['active'] for r in result['rows']], [True, False])
        read.assert_called_once_with(result['uuid'])

    @patch.object(network, 'profiles', return_value=[dict(kind='Ethernet', name='Home')])
    @patch.object(network, 'nm')
    def test_reject_invalid_or_duplicate_name(self, nm, profiles):
        for name in ('  ', 'two\nlines', ' Home '):
            with self.subTest(name=name), self.assertRaises(ValueError):
                network.main(['add-ethernet', '', name])
        nm.assert_not_called()


class ProfileRemovalTests(unittest.TestCase):
    @patch.object(network, 'proxy')
    @patch.object(network, 'read_profile', return_value=dict(key='office-proxy'))
    @patch.object(network, 'nm')
    def test_remove_only_selected_ethernet_profile(self, nm, read, proxy):
        active = '00000000-0000-4000-8000-000000000001:802-3-ethernet:activated:eth0:Office'
        nm.side_effect = [active + f'\n{UUID}:802-3-ethernet:::Office', '', active]
        result = network.main(['remove', UUID])
        self.assertEqual(nm.call_args_list[1], call('connection', 'delete', 'uuid', UUID))
        self.assertEqual([row['uuid'] for row in result['rows']], [active.split(':')[0]])
        read.assert_called_once_with(UUID)
        proxy.assert_called_once_with('office-proxy', False)

    @patch.object(network, 'read_profile')
    @patch.object(network, 'nm')
    def test_remove_vpn_without_reading_ethernet_dns_settings(self, nm, read):
        for kind in ('vpn', 'wireguard'):
            with self.subTest(kind=kind):
                nm.reset_mock()
                nm.side_effect = [f'{UUID}:{kind}:::Work', '', '']
                self.assertEqual(network.main(['remove', UUID])['rows'], [])
                self.assertEqual(nm.call_args_list[1], call('connection', 'delete', 'uuid', UUID))
        read.assert_not_called()

    @patch.object(network, 'nm')
    def test_cannot_remove_active_changing_or_missing_profiles(self, nm):
        for entry in ('802-3-ethernet:activated', '802-3-ethernet:activating',
                      'vpn:activated', 'wireguard:deactivating', '802-11-wireless:', ''):
            with self.subTest(entry=entry):
                nm.reset_mock()
                nm.return_value = f'{UUID}:{entry}::Office' if entry else ''
                with self.assertRaises(ValueError):
                    network.main(['remove', UUID])
                nm.assert_called_once_with('-f', 'UUID,TYPE,STATE,DEVICE,NAME', 'connection', 'show')

    @patch.object(network, 'proxy')
    @patch.object(network, 'read_profile', return_value=dict(key='office-proxy'))
    @patch.object(network, 'nm', side_effect=[f'{UUID}:802-3-ethernet:::Office', RuntimeError('Cancelled')])
    def test_failed_removal_leaves_proxy_running(self, nm, read, proxy):
        with self.assertRaisesRegex(RuntimeError, 'Cancelled'):
            network.main(['remove', UUID])
        proxy.assert_not_called()

    @patch.object(network, 'proxy')
    @patch.object(network, 'read_profile', return_value=dict(key='test-proxy'))
    @patch.object(network, 'nm')
    def test_forget_wifi_profile_and_stop_its_proxy(self, nm, read, proxy):
        nm.side_effect = [f'{UUID}:802-11-wireless:::Cafe', '', '']
        result = network.main(['forget', UUID])
        self.assertEqual(nm.call_args_list[1], call('connection', 'delete', 'uuid', UUID))
        self.assertEqual(result['rows'], [])
        proxy.assert_called_once_with('test-proxy', False)

    @patch.object(network, 'nm')
    def test_forget_rejects_active_or_non_wifi_profiles(self, nm):
        for kind, state in [('802-11-wireless', 'activated'), ('802-11-wireless', 'activating'),
                            ('802-3-ethernet', ''), ('vpn', '')]:
            nm.reset_mock()
            nm.return_value = f'{UUID}:{kind}:{state}::Cafe'
            with self.subTest(kind=kind, state=state), self.assertRaises(ValueError):
                network.main(['forget', UUID])
            nm.assert_called_once_with('-f', 'UUID,TYPE,STATE,DEVICE,NAME', 'connection', 'show')


class RenameTests(unittest.TestCase):
    @patch.object(network, 'read_profile', return_value=CURRENT)
    @patch.object(network, 'nm')
    def test_rename_by_uuid(self, nm, read):
        prefix = f'{UUID}:802-11-wireless:activated:wlan0:'
        nm.side_effect = [prefix + 'Cafe', '', prefix + 'My Wi-Fi: café']
        result = network.main(['rename', UUID, '  My Wi-Fi: café  '])
        self.assertEqual(nm.call_args_list[1],
                         call('connection', 'modify', 'uuid', UUID, 'connection.id', 'My Wi-Fi: café'))
        self.assertEqual(result['rows'][0]['name'], 'My Wi-Fi: café')
        self.assertTrue(result['rows'][0]['active'])
        read.assert_called_once_with(UUID)

    @patch.object(network, 'profiles', return_value=[dict(uuid=UUID, kind='VPN')])
    @patch.object(network, 'nm')
    def test_reject_invalid_name(self, nm, profiles):
        for name in ('', '   ', 'two\nlines'):
            with self.subTest(name=name), self.assertRaises(ValueError):
                network.main(['rename', UUID, name])
        nm.assert_not_called()


def custom(mode, addresses, host='', url=''):
    return dict(mode=mode, provider='Custom', addresses=addresses, host=host, url=url)


def settings(request, families=(4, 6)):
    args, key = network.plan(UUID, dict(families=families), request)
    return dict(zip(args[::2], args[1::2])), key


@patch.object(network, 'resolved', lambda: True)
class NetworkTests(unittest.TestCase):
    def test_presets_round_trip(self):
        for provider in network.PROVIDERS:
            for mode in ('plain', 'tls', 'https'):
                if provider == 'NextDNS' and mode == 'plain':
                    continue
                with self.subTest(provider=provider, mode=mode):
                    values, key = settings(dict(NEXT, provider=provider, mode=mode))
                    self.assertEqual(values['ipv4.ignore-auto-dns'], 'yes')
                    self.assertEqual(values['ipv6.ignore-auto-dns'], 'yes')
                    tls = '2' if mode == 'tls' else '0'
                    fields = ['802-3-ethernet', tls, 'auto', 'yes', values['ipv4.dns'],
                              'auto', 'yes', values['ipv6.dns'], 'yes']
                    with patch.object(network, 'nm', return_value='\n'.join(fields)), \
                            patch.object(network, 'proxy_key', return_value=key):
                        loaded = network.read_profile(UUID)
                    self.assertEqual((loaded['provider'], loaded['mode']), (provider, mode))
                    if provider == 'NextDNS':
                        self.assertEqual(loaded['profileId'], 'a1b2c3')

    def test_nextdns(self):
        values, key = settings(NEXT)
        self.assertEqual(doh.unpack(key), ('45.90.28.0', 'https://dns.nextdns.io/a1b2c3'))
        self.assertEqual(values['ipv4.dns'], doh.listener(key))
        self.assertEqual(values['ipv6.dns'], '')
        tls, _ = settings(dict(NEXT, mode='tls'))
        self.assertIn('45.90.28.0#a1b2c3.dns.nextdns.io', tls['ipv4.dns'])
        self.assertIn('2a07:a8c1::#a1b2c3.dns.nextdns.io', tls['ipv6.dns'])
        for profile_id in ('', 'a/bcde', 'abc123.dns.nextdns.io', '../dns', 'abc1234'):
            with self.assertRaises(ValueError):
                settings(dict(NEXT, profileId=profile_id))

    def test_auto_reset(self):
        values, key = settings(dict(mode='auto'))
        self.assertFalse(key)
        self.assertEqual(values['connection.dns-over-tls'], 'default')
        for family in ('ipv4', 'ipv6'):
            self.assertEqual(values[family + '.dns'], '')
            self.assertEqual(values[family + '.ignore-auto-dns'], 'no')

    def test_custom_servers(self):
        values, _ = settings(custom('tls', '1.1.1.1, 2606:4700:4700::1111', 'one.one.one.one'))
        self.assertEqual(values['ipv4.dns'], '1.1.1.1#one.one.one.one')
        self.assertEqual(values['ipv6.dns'], '2606:4700:4700::1111#one.one.one.one')
        self.assertNotIn('ipv6.dns', settings(custom('plain', '192.168.1.1'), [4])[0])
        with self.assertRaises(ValueError):
            settings(custom('plain', '::1'), [4])
        for request in (custom('plain', 'bad data'), custom('tls', '9.9.9.9', 'bad#host'),
                        custom('https', '9.9.9.9', url='http://dns.quad9.net/dns-query'),
                        custom('https', '9.9.9.9,8.8.8.8', url='https://dns.quad9.net/dns-query')):
            with self.assertRaises(ValueError):
                settings(request)

    def test_unsupported_resolver(self):
        with patch.object(network, 'resolved', return_value=False):
            for mode in ('tls', 'https'):
                with self.assertRaises(ValueError):
                    settings(dict(NEXT, mode=mode))

    @patch.object(network, 'nm')
    @patch.object(network, 'read_profile', return_value=CURRENT)
    def test_concurrent_edit(self, read, nm):
        with self.assertRaises(ValueError):
            network.save_dns(UUID, {}, dict(NEXT, snapshot=['stale']))
        nm.assert_not_called()

    @patch.object(network, 'proxy_available', return_value=True)
    @patch.object(network, 'read_profile', return_value=CURRENT)
    @patch.object(network, 'check_proxy')
    @patch.object(network, 'proxy')
    @patch.object(network, 'nm', side_effect=RuntimeError('denied'))
    def test_failed_save_removes_new_proxy(self, nm, proxy, check, read, available):
        with self.assertRaisesRegex(RuntimeError, 'denied'):
            network.save_dns(UUID, {}, NEXT)
        _, key = settings(NEXT)
        self.assertEqual(proxy.call_args_list, [call(key, True), call(key, False)])

    @patch.object(network, 'read_profile', return_value=dict(CURRENT, key='old'))
    @patch.object(network, 'proxy')
    @patch.object(network, 'nm', side_effect=['', 'different-uuid'])
    def test_interface_changed_before_reapply(self, nm, proxy, read):
        result = network.save_dns(UUID, dict(active=True, device='eth0'), dict(NEXT, mode='auto'))
        self.assertIn('Reconnect', result)
        self.assertEqual(nm.call_count, 2)
        proxy.assert_not_called()

    @unittest.skipUnless(shutil.which('nmcli'), 'nmcli unavailable')
    def test_networkmanager_offline(self):
        for mode in ('auto', 'plain', 'tls', 'https'):
            args, _ = network.plan(UUID, CURRENT, dict(NEXT, mode=mode, provider='Cloudflare'))
            subprocess.run(['nmcli', '--offline', 'connection', 'add', 'type', 'ethernet',
                            'con-name', 'test', *args], capture_output=True, check=True)


if __name__ == '__main__':
    unittest.main()
