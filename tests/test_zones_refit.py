"""Exercise shell/zones/Refit.js via Node without touching a live Hyprland session."""
import json
import subprocess
import unittest
from pathlib import Path

REFIT_JS = Path(__file__).resolve().parents[1] / 'shell/zones/Refit.js'

TWO_COL = [
    {'x': 0.0, 'y': 0.0, 'w': 0.5, 'h': 1.0},
    {'x': 0.5, 'y': 0.0, 'w': 0.5, 'h': 1.0},
]
THREE_COL = [
    {'x': 0.0, 'y': 0.0, 'w': 0.25, 'h': 1.0},
    {'x': 0.25, 'y': 0.0, 'w': 0.50, 'h': 1.0},
    {'x': 0.75, 'y': 0.0, 'w': 0.25, 'h': 1.0},
]


def _run_plan(output_name, windows, old_area, new_area, tracked=None, zones=None, gap=10):
    payload = json.dumps({
        'output': output_name,
        'windows': windows,
        'oldArea': old_area,
        'newArea': new_area,
        'tracked': tracked or {},
        'zones': zones if zones is not None else TWO_COL,
        'gap': gap,
    })
    script = (
        f"const fs = require('fs');\n"
        f"eval(fs.readFileSync({json.dumps(str(REFIT_JS))}, 'utf8'));\n"
        f"const p = JSON.parse(fs.readFileSync(0, 'utf8'));\n"
        f"process.stdout.write(JSON.stringify(planRefit(p.output, p.windows, p.oldArea, p.newArea, p.tracked, p.zones, p.gap)));\n"
    )
    proc = subprocess.run(['node', '-e', script], input=payload, capture_output=True, text=True, check=True)
    return json.loads(proc.stdout)


def _area(width, height, mon_x=0, mon_y=0, x=0, y=0):
    return {'monX': mon_x, 'monY': mon_y, 'x': x, 'y': y, 'width': width, 'height': height}


def _win(addr, x, y, width, height, floating=True, fullscreen=False, pinned=False):
    return {
        'address': addr, 'x': x, 'y': y, 'width': width, 'height': height,
        'isFloating': floating, 'isFullscreen': fullscreen, 'isPinned': pinned,
    }


class ZoneRefitTests(unittest.TestCase):
    def test_inferred_and_tracked_zones_refit_both_up_and_down(self):
        # 1.25x (2048x1280) -> 1.33x (1920x1200) -> 1.25x (2048x1280)
        area_125 = _area(2048, 1280)
        area_133 = _area(1920, 1200)
        windows = [
            _win('0xfull', 10, 10, 2028, 1260),
            _win('0xleft', 10, 10, 1009, 1260),
            _win('0xright', 1029, 10, 1009, 1260),
            _win('0xfloat_ok', 488, 305, 1072, 670),
        ]
        # First scale change: no tracked map yet (e.g. after reload), zones inferred from oldArea.
        plan1 = _run_plan('eDP-1', windows, area_125, area_133)
        by_addr = {m['address']: m for m in plan1['moves']}
        self.assertEqual(set(by_addr), {'0xfull', '0xleft', '0xright'})
        self.assertEqual(by_addr['0xfull'], {'address': '0xfull', 'x': 10, 'y': 10, 'width': 1900, 'height': 1180})
        self.assertEqual(by_addr['0xleft'], {'address': '0xleft', 'x': 10, 'y': 10, 'width': 945, 'height': 1180})
        self.assertEqual(by_addr['0xright'], {'address': '0xright', 'x': 965, 'y': 10, 'width': 945, 'height': 1180})

        # Scale back down to 1.25x: tracked windows expand back to exact 2048x1280 rects.
        updated_wins = [
            _win('0xfull', 10, 10, 1900, 1180),
            _win('0xleft', 10, 10, 945, 1180),
            _win('0xright', 965, 10, 945, 1180),
            _win('0xfloat_ok', 488, 305, 1072, 670),
        ]
        plan2 = _run_plan('eDP-1', updated_wins, area_133, area_125, tracked=plan1['trackedUpdates'])
        by_addr2 = {m['address']: m for m in plan2['moves']}
        self.assertEqual(by_addr2['0xfull'], {'address': '0xfull', 'x': 10, 'y': 10, 'width': 2028, 'height': 1260})
        self.assertEqual(by_addr2['0xleft'], {'address': '0xleft', 'x': 10, 'y': 10, 'width': 1009, 'height': 1260})
        self.assertEqual(by_addr2['0xright'], {'address': '0xright', 'x': 1029, 'y': 10, 'width': 1009, 'height': 1260})

    def test_manual_drag_detaches_tracked_zone_and_clamps_only_overflow(self):
        area_133 = _area(1920, 1200)
        area_160 = _area(1600, 1000)
        tracked = {
            '0xmoved': {
                'output': 'eDP-1',
                'norm': {'x': 0.5, 'y': 0.0, 'w': 0.5, 'h': 1.0},
                'rect': {'x': 965, 'y': 10, 'width': 945, 'height': 1180},
            }
        }
        windows = [
            # Manually dragged to center-ish, fits inside 1600x1000 -> untouched, detached.
            _win('0xmoved', 200, 100, 900, 700),
            # Unsnapped window overflowing right & bottom -> nudged inside without shrinking.
            _win('0xnudge', 304, 190, 1440, 900),
            # Unsnapped window larger than new work area -> shrunk and clamped.
            _win('0xshrink', 100, 100, 1700, 1100),
        ]
        plan = _run_plan('eDP-1', windows, area_133, area_160, tracked=tracked)
        self.assertEqual(plan['trackedRemovals'], ['0xmoved'])
        by_addr = {m['address']: m for m in plan['moves']}
        self.assertNotIn('0xmoved', by_addr)
        self.assertEqual(by_addr['0xnudge'], {'address': '0xnudge', 'x': 150, 'y': 90, 'width': 1440, 'height': 900})
        self.assertEqual(by_addr['0xshrink'], {'address': '0xshrink', 'x': 10, 'y': 10, 'width': 1580, 'height': 980})

    def test_multi_monitor_offset_and_skips_tiled_fullscreen_pinned(self):
        old_area = _area(2560, 1440, mon_x=2048, mon_y=0)
        new_area = _area(1920, 1080, mon_x=1600, mon_y=0)
        # Span of zones 0+1 in 25/50/25 layout -> x:0..0.75 on 2560x1440 => x=10, w=1900, h=1420
        windows = [
            _win('0xspan', 1600 + 10, 10, 1900, 1420),
            _win('0xtiled', 1600 + 10, 10, 2540, 1420, floating=False),
            _win('0xfs', 1600, 0, 2560, 1440, fullscreen=True),
            _win('0xpin', 1600 + 100, 100, 2200, 1200, pinned=True),
        ]
        plan = _run_plan('DP-1', windows, old_area, new_area, zones=THREE_COL)
        self.assertEqual(len(plan['moves']), 1)
        mv = plan['moves'][0]
        self.assertEqual(mv['address'], '0xspan')
        self.assertEqual(mv['x'], 1600 + 10)
        self.assertEqual(mv['y'], 10)
        self.assertEqual(mv['width'], 1420)
        self.assertEqual(mv['height'], 1060)


if __name__ == '__main__':
    unittest.main()
