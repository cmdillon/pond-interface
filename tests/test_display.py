"""Exercise Hyprland display scale handling without touching a live session."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

_SPEC = importlib.util.spec_from_file_location(
    'display_control', Path(__file__).resolve().parents[1] / 'shell/settings/display/control.py')
control = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(control)


def _monitor(name='eDP-1', width=2560, height=1600, scale=1.25, x=0, y=0,
             refresh=165.0, vrr=True, modes=None):
    return {
        'name': name,
        'make': 'BOE',
        'model': '0x0A1F',
        'serial': '',
        'width': width,
        'height': height,
        'refreshRate': refresh,
        'x': x,
        'y': y,
        'scale': scale,
        'transform': 0,
        'vrr': vrr,
        'disabled': False,
        'availableModes': modes or [f'{width}x{height}@{refresh:.2f}Hz'],
        'hardwareDetails': {'vrrCapable': True},
    }


class HyprlandScaleTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.lua = Path(directory.name) / 'pond-displays.lua'
        self.enterContext(patch.multiple(control, IS_HYPRLAND=True, HYPR_DISPLAYS_LUA=self.lua))

    def test_status_lists_only_clean_divisors_and_normalizes_hypr_float(self):
        # Hyprland formats float32(200/120) as 1.6666666 and float32(160/120) as 1.3333334.
        for raw_scale, expected_scale, expected_size in [
            (1.6666666, 1.666667, (1536, 960)),
            (1.3333334, 1.333333, (1920, 1200)),
        ]:
            with self.subTest(raw_scale=raw_scale):
                monitors = json.dumps([_monitor(scale=raw_scale)])
                with patch.object(control, 'run', return_value=monitors):
                    result = control.status()
                mon = result['monitors'][0]
                self.assertEqual(mon['scale'], expected_scale)
                self.assertEqual(mon['scales'], [0.25, 0.5, 0.8, 1, 1.25, 1.333333, 1.6, 1.666667, 2])
                self.assertEqual((mon['logical']['width'], mon['logical']['height']), expected_size)

    def test_apply_snaps_invalid_scale_before_reflow_and_lua_save(self):
        before = json.dumps([
            _monitor('eDP-1', 2560, 1600, scale=1.25, x=0, y=0),
            _monitor('DP-1', 1920, 1080, scale=1.0, x=2048, y=0, refresh=60.0),
        ])
        after = json.dumps([
            _monitor('eDP-1', 2560, 1600, scale=1.6, x=0, y=0),
            _monitor('DP-1', 1920, 1080, scale=1.0, x=1600, y=0, refresh=60.0),
        ])
        with patch.object(control, 'run', side_effect=[before, 'ok', after]), \
             patch.object(control.time, 'sleep'):
            result = control.apply('scale', 'eDP-1', '1.5', 'BOE 0x0A1F Unknown')
        saved = self.lua.read_text()
        self.assertIn('output = "eDP-1", mode = "2560x1600@165.00", position = "0x0", scale = 1.6', saved)
        self.assertIn('output = "DP-1", mode = "1920x1080@60.00", position = "1600x0", scale = 1', saved)
        self.assertEqual(result['monitors'][1]['scale'], 1.6)

    def test_resolution_change_snaps_incompatible_scale(self):
        modes = ['1920x1080@60.00Hz', '2560x1600@60.00Hz']
        before = json.dumps([_monitor('eDP-1', 1920, 1080, scale=1.5, refresh=60.0, modes=modes)])
        after = json.dumps([_monitor('eDP-1', 2560, 1600, scale=1.6, refresh=60.0, modes=modes)])
        with patch.object(control, 'run', side_effect=[before, 'ok', after]), \
             patch.object(control.time, 'sleep'):
            control.apply('resolution', 'eDP-1', '2560x1600', 'BOE 0x0A1F Unknown')
        self.assertIn('mode = "2560x1600@60.00", position = "0x0", scale = 1.6', self.lua.read_text())

    def test_vrr_wait_for_succeeds_at_repeating_decimal_scale(self):
        before = json.dumps([_monitor('eDP-1', 2560, 1600, scale=1.6666666, vrr=True)])
        after = json.dumps([_monitor('eDP-1', 2560, 1600, scale=1.6666666, vrr=False)])
        with patch.object(control, 'run', side_effect=[before, 'ok', after]):
            result = control.apply('vrr', 'eDP-1', 'off', 'BOE 0x0A1F Unknown')
        self.assertFalse(result['monitors'][0]['vrrEnabled'])
        self.assertIn('scale = 1.666667, transform = 0, vrr = 0', self.lua.read_text())

    def test_rejects_invalid_scale_values(self):
        before = json.dumps([_monitor()])
        for bad in ('0', '-1.25', 'nan', 'inf'):
            with self.subTest(bad=bad), \
                 patch.object(control, 'run', return_value=before), \
                 self.assertRaises(ValueError):
                control.apply('scale', 'eDP-1', bad, 'BOE 0x0A1F Unknown')
        self.assertFalse(self.lua.exists())

    def test_niri_keeps_unmodified_scales_list(self):
        niri_outputs = {
            'eDP-1': {
                'name': 'eDP-1', 'make': 'BOE', 'model': '0x0A1F', 'serial': None,
                'modes': [{'width': 2560, 'height': 1600, 'refresh_rate': 165000}],
                'current_mode': 0, 'is_custom_mode': False,
                'vrr_supported': True, 'vrr_enabled': True,
                'logical': {'x': 0, 'y': 0, 'width': 2048, 'height': 1280, 'scale': 1.25, 'transform': 'Normal'},
            }
        }
        with patch.object(control, 'IS_HYPRLAND', False):
            result = control.status(niri_outputs)
        self.assertEqual(result['monitors'][0]['scales'], list(control.SCALES))


if __name__ == '__main__':
    unittest.main()
