"""Check the guide's entries without requiring a running Hyprland session."""
import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'shell/settings/system'))
import keybinds


class GuideKeybindsTest(unittest.TestCase):
    listener = dict(key='mouse:272', non_consuming=True, description='pond-shortcut-guide: dismiss')
    system = dict(key='slash', modmask=64, description='Shell: Show System Shortcuts')

    def rows(self, *bindings):
        with patch.object(keybinds, 'run', return_value=json.dumps(bindings)), \
             patch.object(keybinds, 'key_names', return_value={}):
            return keybinds._hypr_load()['binds']

    def test_guide_actions_share_the_shell_section(self):
        rows = self.rows(self.listener, dict(self.listener, release=True), self.system)
        self.assertEqual(len(rows), 2)
        system, app = rows
        self.assertNotEqual(system['id'], app['id'])
        self.assertEqual((system['section'], system['label'], system['keys']),
                         ('Shell', 'Show System Shortcuts', ['Mod', 'slash']))
        self.assertEqual((app['section'], app['label'], app['keys'], app['tapHold']),
                         ('Shell', 'Show Application Shortcuts', ['Ctrl', 'Ctrl'], True))

    def test_no_gesture_for_absent_or_older_guide(self):
        self.assertEqual(self.rows(), [])
        self.assertEqual(self.rows(self.listener), [])
        self.assertEqual(len(self.rows(self.system)), 1)
        self.assertFalse(any(row.get('tapHold') for row in self.rows(self.system)))
