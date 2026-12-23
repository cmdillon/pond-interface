"""Exercise the window.open clamp hook in config/hypr/hyprland.lua via Lua."""
import json
import subprocess
import unittest
from pathlib import Path

HYPRLAND_LUA = Path(__file__).resolve().parents[1] / 'config/hypr/hyprland.lua'

HARNESS = r"""
local hyprland_path = arg[1]
local case_name = arg[2]

local handlers = {}
local dispatches = {}
local timers = {}
local live_windows = {}
local gaps_out = { left = 10, right = 10, top = 10, bottom = 10 }

local function bind_handle()
    return { set_enabled = function() end, unbind = function() end }
end

hl = {
    plugin = {},
    monitor = function() end,
    env = function() end,
    config = function() end,
    curve = function() end,
    animation = function() end,
    gesture = function() end,
    window_rule = function() end,
    layer_rule = function() end,
    bind = function() return bind_handle() end,
    exec_cmd = function() end,
    get_layers = function() return {} end,
    get_config = function(key)
        if key == "general.gaps_out" then return gaps_out end
        return 0
    end,
    get_window = function(sel) return live_windows[sel] end,
    on = function(event, fn)
        handlers[event] = handlers[event] or {}
        table.insert(handlers[event], fn)
    end,
    timer = function(fn, opts)
        table.insert(timers, { fn = fn, opts = opts })
    end,
    dispatch = function(cmd)
        table.insert(dispatches, cmd)
    end,
    dsp = {
        exec_cmd = function() return {} end,
        focus = function() return {} end,
        exit = function() return {} end,
        dpms = function() return {} end,
        window = {
            close = function() return {} end,
            float = function() return {} end,
            fullscreen = function() return {} end,
            center = function() return {} end,
            drag = function() return {} end,
            resize = function(opts) opts = opts or {}; return { op = "resize", x = opts.x, y = opts.y, window = opts.window } end,
            move = function(opts) opts = opts or {}; return { op = "move", x = opts.x, y = opts.y, window = opts.window } end,
        },
    },
}

-- Avoid sourcing the user's real ~/.config/hypr/*.lua overrides during tests.
local real_dofile = dofile
dofile = function(path)
    if path == hyprland_path then return real_dofile(path) end
end
dofile(hyprland_path)

local function open_win(win)
    dispatches = {}
    timers = {}
    live_windows["address:" .. win.address] = win
    for _, fn in ipairs(handlers["window.open"] or {}) do fn(win) end
end

local function emit()
    local parts = {}
    for _, d in ipairs(dispatches) do
        table.insert(parts, string.format('{"op":%q,"x":%d,"y":%d,"window":%q}', d.op, d.x, d.y, d.window))
    end
    io.write("[" .. table.concat(parts, ",") .. "]")
end

local laptop = { x = 0, y = 0, width = 2560, height = 1600, scale = 1.3333334, transform = 0,
                 reserved = { left = 0, right = 0, top = 0, bottom = 0 } }
local ultrawide = { x = 0, y = 0, width = 3440, height = 1440, scale = 1, transform = 0,
                    reserved = { left = 0, right = 0, top = 0, bottom = 0 } }

if case_name == "kitty_oversized_laptop" then
    open_win({ address = "0x1", mapped = true, floating = true, pinned = false, fullscreen = 0,
               size = { x = 1882, y = 1280 }, at = { x = 19, y = -80 }, monitor = laptop })
    emit()
elseif case_name == "fits_ultrawide_untouched" then
    open_win({ address = "0x2", mapped = true, floating = true, pinned = false, fullscreen = 0,
               size = { x = 1882, y = 1280 }, at = { x = 779, y = 80 }, monitor = ultrawide })
    emit()
elseif case_name == "normal_laptop_untouched" then
    open_win({ address = "0x3", mapped = true, floating = true, pinned = false, fullscreen = 0,
               size = { x = 1200, y = 800 }, at = { x = 360, y = 200 }, monitor = laptop })
    emit()
elseif case_name == "full_zone_laptop_untouched" then
    open_win({ address = "0x4", mapped = true, floating = true, pinned = false, fullscreen = 0,
               size = { x = 1900, y = 1180 }, at = { x = 10, y = 10 }, monitor = laptop })
    emit()
elseif case_name == "narrow_tall_keeps_width" then
    open_win({ address = "0x5", mapped = true, floating = true, pinned = false, fullscreen = 0,
               size = { x = 900, y = 1280 }, at = { x = 510, y = -40 }, monitor = laptop })
    emit()
elseif case_name == "offscreen_only_nudged" then
    open_win({ address = "0x6", mapped = true, floating = true, pinned = false, fullscreen = 0,
               size = { x = 1200, y = 800 }, at = { x = -50, y = 200 }, monitor = laptop })
    emit()
elseif case_name == "electron_late_resize" then
    local w = { address = "0x7", mapped = true, floating = true, pinned = false, fullscreen = 0,
                size = { x = 800, y = 600 }, at = { x = 560, y = 300 }, monitor = laptop }
    open_win(w)
    assert(#dispatches == 0, "should not move before late resize")
    assert(#timers == 1 and timers[1].opts.type == "oneshot")
    w.size = { x = 2028, y = 1260 }
    w.at = { x = -54, y = -30 }
    timers[1].fn()
    emit()
elseif case_name == "skips_tiled_fullscreen_pinned" then
    open_win({ address = "0x8", mapped = true, floating = false, pinned = false, fullscreen = 0,
               size = { x = 2200, y = 1400 }, at = { x = 0, y = 0 }, monitor = laptop })
    open_win({ address = "0x9", mapped = true, floating = true, pinned = false, fullscreen = 2,
               size = { x = 2200, y = 1400 }, at = { x = 0, y = 0 }, monitor = laptop })
    open_win({ address = "0xa", mapped = true, floating = true, pinned = true, fullscreen = 0,
               size = { x = 2200, y = 1400 }, at = { x = 0, y = 0 }, monitor = laptop })
    emit()
else
    error("unknown case: " .. tostring(case_name))
end
"""


def _run_case(case_name):
    proc = subprocess.run(
        ['lua', '-', str(HYPRLAND_LUA), case_name],
        input=HARNESS, capture_output=True, text=True, check=True,
    )
    return json.loads(proc.stdout)


class WindowOpenClampTests(unittest.TestCase):
    def test_kitty_oversized_on_laptop_trimmed_to_80_percent_and_centered(self):
        self.assertEqual(_run_case('kitty_oversized_laptop'), [
            {'op': 'resize', 'x': 1536, 'y': 960, 'window': 'address:0x1'},
            {'op': 'move', 'x': 192, 'y': 120, 'window': 'address:0x1'},
        ])

    def test_window_fitting_ultrawide_is_never_expanded(self):
        self.assertEqual(_run_case('fits_ultrawide_untouched'), [])

    def test_normal_and_exact_work_area_windows_stay_untouched(self):
        self.assertEqual(_run_case('normal_laptop_untouched'), [])
        self.assertEqual(_run_case('full_zone_laptop_untouched'), [])

    def test_narrow_tall_window_trims_only_height_without_widening(self):
        self.assertEqual(_run_case('narrow_tall_keeps_width'), [
            {'op': 'resize', 'x': 900, 'y': 960, 'window': 'address:0x5'},
            {'op': 'move', 'x': 510, 'y': 120, 'window': 'address:0x5'},
        ])

    def test_offscreen_fitting_window_is_nudged_without_resizing(self):
        self.assertEqual(_run_case('offscreen_only_nudged'), [
            {'op': 'move', 'x': 10, 'y': 200, 'window': 'address:0x6'},
        ])

    def test_late_resizing_app_is_clamped_on_oneshot_recheck(self):
        self.assertEqual(_run_case('electron_late_resize'), [
            {'op': 'resize', 'x': 1536, 'y': 960, 'window': 'address:0x7'},
            {'op': 'move', 'x': 192, 'y': 120, 'window': 'address:0x7'},
        ])

    def test_skips_tiled_fullscreen_and_pinned_windows(self):
        self.assertEqual(_run_case('skips_tiled_fullscreen_pinned'), [])


if __name__ == '__main__':
    unittest.main()
