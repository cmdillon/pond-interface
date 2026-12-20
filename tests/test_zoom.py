"""Exercise screen zoom preferences without touching a live Hyprland session."""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'shell/settings/system'))
import control


class ZoomTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.lua = Path(directory.name) / 'pond-zoom.lua'
        self.settings = Path(directory.name) / 'hypr-input.json'
        self.enterContext(patch.multiple(control, IS_HYPRLAND=True, HYPR_ZOOM_LUA=self.lua,
                                         HYPR_INPUT_JSON=self.settings))
        self.run = self.enterContext(patch.object(control, 'run'))
        self.status = self.enterContext(patch.object(control, 'status'))

    def test_apply_and_reload_preserve_input_preferences(self):
        self.settings.write_text(json.dumps({'kb_layout': 'th', 'pointers': {'mouse': {'speed': 0.7}}}))
        control.set_zoom('tracking', '"edge"')
        control.set_zoom('maximum', '16')
        control.set_zoom('enabled', 'false')
        expected = 'pondConfigureZoom(false, 100, 16, "edge")'
        self.run.assert_called_with('hyprctl', 'eval', expected)
        self.assertEqual(self.lua.read_text().splitlines()[-1], expected)
        state = control._hypr_input_state()
        self.assertEqual(state['kb_layout'], 'th')
        self.assertEqual(state['pointers']['mouse']['speed'], 0.7)
        self.assertEqual(state['zoom'], dict(enabled=False, sensitivity=100, maximum=16, tracking='edge'))

    def test_invalid_values_never_reach_lua(self):
        for key, value in [('tracking', 'unknown'), ('maximum', 0), ('sensitivity', -1),
                           ('enabled', 'false'), ('unknown', True)]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                control.set_zoom(key, json.dumps(value))
        self.run.assert_not_called()
        self.assertFalse(self.lua.exists())

    def test_failed_apply_keeps_saved_settings(self):
        control.set_zoom('sensitivity', '75')
        previous = self.lua.read_text()
        self.run.side_effect = RuntimeError('Hyprland unavailable')
        with self.assertRaises(RuntimeError):
            control.set_zoom('sensitivity', '150')
        self.assertEqual(self.lua.read_text(), previous)
        self.assertEqual(control._hypr_input_state()['zoom']['sensitivity'], 75)

    def test_set_zoom_skips_full_status_and_plugin_query(self):
        result = control.set_zoom('maximum', '4')
        self.assertEqual(result, {'zoom': dict(enabled=True, sensitivity=100, maximum=4, tracking='follow')})
        self.status.assert_not_called()
        self.run.assert_called_once_with('hyprctl', 'eval', 'pondConfigureZoom(true, 100, 4, "follow")')


class SystemLoadTests(unittest.TestCase):
    def test_normal_load_skips_plugin_query_and_parses_layouts_once(self):
        control.layouts.cache_clear()
        self.addCleanup(control.layouts.cache_clear)
        with patch.object(control, 'IS_HYPRLAND', True), \
                patch.object(control, '_hypr_input_state', return_value={'pointers': {}}), \
                patch.object(control, 'run', return_value='{"keyboards":[{"main":true,"layout":"us"}]}') as run, \
                patch.object(control, 'timezones', return_value=[]), \
                patch('subprocess.run') as subproc:
            subproc.return_value.stdout = 'ID_INPUT_TOUCHPAD=1'
            result = control.load()
        run.assert_called_once_with('hyprctl', '-j', 'devices')
        self.assertEqual(control.layouts.cache_info().misses, 1)
        self.assertEqual(result['selectedLanguages'], ['us'])
        self.assertEqual(result['zoom'], control.ZOOM_DEFAULTS)
