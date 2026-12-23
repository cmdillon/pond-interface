"""Check session routing without running a compositor or power command."""
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'shell/settings'))
import session


class SessionTests(unittest.TestCase):
    def setUp(self):
        self.run = self.enterContext(patch.object(session.subprocess, 'run'))
        self.enterContext(patch.dict(os.environ, {}, clear=True))

    def test_logout_exits_hyprland(self):
        os.environ['HYPRLAND_INSTANCE_SIGNATURE'] = 'test'
        session.run('logout')
        self.run.assert_called_once_with(['hyprctl', 'dispatch', 'hl.dsp.exit()'], check=True)

    def test_logout_uses_settings_confirmation_on_niri(self):
        os.environ['NIRI_SOCKET'] = 'test'
        session.run('logout')
        self.run.assert_called_once_with(['niri', 'msg', 'action', 'quit', '--skip-confirmation'], check=True)

    def test_logout_without_compositor_does_nothing(self):
        with self.assertRaises(RuntimeError):
            session.run('logout')
        self.run.assert_not_called()

    def test_lock_still_uses_pond_lockscreen(self):
        os.environ['HYPRLAND_INSTANCE_SIGNATURE'] = 'test'
        self.run.return_value.returncode = 0
        session.run('lock')
        self.run.assert_called_once()
        self.assertEqual(self.run.call_args.args[0][-4:], ['ipc', 'call', 'lockscreen', 'lock'])
