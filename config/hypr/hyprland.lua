-- Pond Interface configuration for Hyprland (0.57+ Lua config).
-- Designed for overlapping floating windows in user-defined zones
-- with Pond's Quickshell sidebar and Minimap acting as visual Alt+Tab.

local shellCmd = "qs -c pond-hypr"
local mainMod  = "SUPER"

------------------
---- MONITORS ----
------------------

hl.monitor({
    output   = "eDP-1",
    mode     = "2560x1600@165",
    position = "0x0",
    scale    = 1.25,
    vrr      = 1,
})

-- Fallback for any external monitor plugged in.
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

hl.env("XCURSOR_THEME", "capitaine-cursors")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-------------------
---- AUTOSTART ----
-------------------

hl.on("hyprland.start", function()
    -- Only load a build matching this running compositor. Loading reloads the config.
    if not hl.plugin.macos_zoom then
        hl.exec_cmd([[
            dir="$HOME/.local/lib/pond-interface/zoom"
            [ -d "$dir" ] || exit 0
            abi=$(hyprctl -j version | jq -er .abiHash) || exit 0
            plugin="$dir/$abi/macos-zoom.so"
            if [ -f "$plugin" ]; then hyprctl plugin load "$plugin"; fi
        ]])
    end
    -- Polkit authentication is handled natively by Pond's Quickshell Polkit.Window on WlrLayer.Overlay
    -- (so password prompts appear directly over Settings/Updates without hiding them).
    -- hl.exec_cmd("systemctl --user start hyprpolkitagent.service || /usr/lib/hyprpolkitagent/hyprpolkitagent")
    hl.exec_cmd("systemctl --user start pond-hypr.service || " .. shellCmd)
end)

-----------------------
---- LOOK AND FEEL ----
-----------------------

hl.config({
    general = {
        gaps_in          = 10,
        gaps_out         = 10,
        border_size      = 2,
        resize_on_border = true,
        allow_tearing    = false,
        layout           = "dwindle",
        col = {
            active_border   = "rgba(8a8a8a99)",
            inactive_border = "rgba(50505055)",
        },
    },

    decoration = {
        rounding         = 12,
        rounding_power   = 2,
        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled      = true,
            range        = 16,
            render_power = 3,
            color        = "rgba(00000044)",
        },

        blur = {
            enabled  = true,
            size     = 8,
            passes   = 3,
            vibrancy = 0.2,
            xray     = false,
        },
    },

    animations = {
        enabled = true,
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        focus_on_activate       = true,
        animate_manual_resizes  = true,
        mouse_move_enables_dpms = true,
        key_press_enables_dpms  = true,
    },

    layers = {
        allow_new_top_layers_over_existing_fullscreen = true,
    },

    input = {
        kb_layout          = "us",
        numlock_by_default = true,
        follow_mouse       = 1,
        accel_profile      = "flat",
        sensitivity        = -0.5,

        touchpad = {
            tap_to_click   = true,
            natural_scroll = true,
            disable_while_typing = false,
        },
    },
})

-- Smooth Pond-like animations
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},   {0.32, 1} } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},  {0.75, 1} } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},   {0.1, 1}  } })
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 260, damping = 26 })

hl.animation({ leaf = "global",        enabled = true, speed = 10,   bezier = "default" })
hl.animation({ leaf = "zoomFactor",    enabled = true, speed = 2.5,  bezier = "quick" })
hl.animation({ leaf = "border",        enabled = true, speed = 5.0,  bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true, speed = 4.5,  spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true, speed = 4.0,  spring = "easy", style = "popin 90%" })
hl.animation({ leaf = "windowsOut",    enabled = true, speed = 1.6,  bezier = "quick", style = "popin 90%" })
hl.animation({ leaf = "fade",          enabled = true, speed = 3.0,  bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true, speed = 3.8,  bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true, speed = 3.8,  bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true, speed = 1.5,  bezier = "quick", style = "fade" })

-- Same signed coordinates as shell/WorkspaceGrid.js. Keep existing IDs 1–512
-- in row zero. Vacant cells need no state, even across a config reload.
local function signed1024(n) return n >= 512 and n - 1024 or n end
local function gridNeighbor(id, dx, dy)
    if not id or id < 1 or id > 1024 * 1024 then return end
    local x = signed1024((id - 1) % 1024) + dx
    local y = signed1024((id - 1) // 1024) + dy
    if x < -512 or x >= 512 or y < -512 or y >= 512 then return end
    return 1 + x % 1024 + (y % 1024) * 1024
end

local function workspaceAnimation(style)
    hl.animation({ leaf = "workspaces", enabled = true, speed = 2.0, bezier = "almostLinear", style = style })
end
workspaceAnimation("fade")

local function gridStep(dx, dy)
    local current = hl.get_active_workspace()
    if not current then return end
    local target = gridNeighbor(current.id, dx, dy)
    -- Hyprland IDs are global. Skip cells owned by a different display.
    while target do
        local ws = hl.get_workspace(target)
        if not ws or ws.monitor.name == current.monitor.name then break end
        target = gridNeighbor(target, dx, dy)
    end
    if not target then return end
    local edge = dx < 0 and "left" or dx > 0 and "right" or dy < 0 and "top" or "bottom"
    workspaceAnimation("slide " .. edge)
    hl.dispatch(hl.dsp.focus({ workspace = target }))
    workspaceAnimation("fade")
end

for key, delta in pairs({ Left = {-1, 0}, Right = {1, 0}, Up = {0, -1}, Down = {0, 1} }) do
    hl.bind(mainMod .. " + CTRL + " .. key, function() gridStep(delta[1], delta[2]) end)
end

-- Lock the axis at gesture start. Accumulate signed motion so reversing or
-- cancelling a swipe doesn't create a workspace.
local function overviewVisible(closingAddress)
    for _, layer in ipairs(hl.get_layers({ namespace = "pond-overview" })) do
        if layer.mapped and layer.address ~= closingAddress then return true end
    end
    return false
end
local overviewOpen = overviewVisible()

local function gridGesture(axis, direction)
    local distance, inOverview
    hl.gesture({
        fingers = 3,
        direction = direction,
        action = {
            start = function() distance, inOverview = 0, overviewOpen end,
            update = function(event)
                distance = distance + event.delta[axis]
            end,
            finish = function(event)
                if event.cancelled or not distance or distance == 0 then return end
                -- Touchpads report at different rates. Use net travel, not
                -- average delta per event, and keep a small dead zone.
                local threshold = hl.get_config("gestures.workspace_swipe_distance")
                    * hl.get_config("gestures.workspace_swipe_cancel_ratio")
                if math.abs(distance) < math.min(60, threshold) then return end
                if inOverview ~= overviewOpen then return end
                local step = distance > 0 and 1 or -1
                if hl.get_config("gestures.workspace_swipe_invert") then step = -step end
                if inOverview then
                    local key = axis == "x" and (step > 0 and "right" or "left")
                        or (step > 0 and "down" or "up")
                    hl.dispatch(hl.dsp.exec_cmd(shellCmd .. " ipc call overview navigate " .. key))
                else
                    gridStep(axis == "x" and step or 0, axis == "y" and step or 0)
                end
            end,
        },
    })
end
gridGesture("x", "horizontal")
gridGesture("y", "vertical")

-----------------------------------------
---- FLOATING-BY-DEFAULT & RULES --------
-----------------------------------------

-- Every window floats centered at its natural size by default so multiple
-- windows can overlap cleanly in the same zone when snapped.
hl.window_rule({
    name  = "pond-default-float",
    match = { class = ".*" },
    float = true,
})

hl.window_rule({
    name   = "pond-default-center",
    match  = { class = ".+" },
    center = true,
})

hl.window_rule({
    name           = "pond-suppress-maximize",
    match          = { class = ".*" },
    suppress_event = "maximize",
})

-- Trim newly opened floating windows whose saved size exceeds the current
-- monitor (e.g. after a scale change or unplugging a larger display) to an
-- 80% floating cap instead of filling the whole monitor or spilling off-screen.
local function clampOpenedWindow(win)
    if not win or not win.mapped or not win.floating or win.pinned then return end
    if win.fullscreen and win.fullscreen ~= 0 then return end
    local sz, at, mon = win.size, win.at, win.monitor
    if not sz or not at or not mon or sz.x <= 0 or sz.y <= 0 then return end

    local scale = (mon.scale and mon.scale > 0) and mon.scale or 1
    local rotated = (mon.transform or 0) % 2 == 1
    local monW = math.floor((rotated and mon.height or mon.width) / scale + 0.5)
    local monH = math.floor((rotated and mon.width or mon.height) / scale + 0.5)

    local r = mon.reserved or {}
    local g = hl.get_config("general.gaps_out")
    local gL = type(g) == "table" and (g.left or 0) or (tonumber(g) or 0)
    local gR = type(g) == "table" and (g.right or 0) or (tonumber(g) or 0)
    local gT = type(g) == "table" and (g.top or 0) or (tonumber(g) or 0)
    local gB = type(g) == "table" and (g.bottom or 0) or (tonumber(g) or 0)

    local workX = (mon.x or 0) + (r.left or 0)
    local workY = (mon.y or 0) + (r.top or 0)
    local workW = monW - (r.left or 0) - (r.right or 0)
    local workH = monH - (r.top or 0) - (r.bottom or 0)
    local maxW = math.max(100, workW - gL - gR)
    local maxH = math.max(100, workH - gT - gB)

    local oversized = sz.x > maxW or sz.y > maxH
    local offscreen = at.x < workX or at.y < workY
        or at.x + sz.x > workX + workW or at.y + sz.y > workY + workH
    if not oversized and not offscreen then return end

    local newW, newH, newX, newY = sz.x, sz.y, at.x, at.y
    if oversized then
        local capW = math.min(maxW, math.max(100, math.floor(workW * 0.80)))
        local capH = math.min(maxH, math.max(100, math.floor(workH * 0.80)))
        newW = math.min(sz.x, capW)
        newH = math.min(sz.y, capH)
        newX = math.floor(workX + (workW - newW) / 2)
        newY = math.floor(workY + (workH - newH) / 2)
    else
        local minX, maxX = workX + gL, workX + workW - gR - newW
        local minY, maxY = workY + gT, workY + workH - gB - newH
        newX = math.max(minX, math.min(at.x, maxX))
        newY = math.max(minY, math.min(at.y, maxY))
    end

    local raw = tostring(win.address or "")
    if raw == "" then return end
    local sel = "address:" .. (raw:sub(1, 2) == "0x" and raw or ("0x" .. raw))
    if newW ~= sz.x or newH ~= sz.y then
        hl.dispatch(hl.dsp.window.resize({ x = newW, y = newH, relative = false, window = sel }))
    end
    if newX ~= at.x or newY ~= at.y then
        hl.dispatch(hl.dsp.window.move({ x = newX, y = newY, relative = false, window = sel }))
    end
end

hl.on("window.open", function(win)
    clampOpenedWindow(win)
    local raw = win and tostring(win.address or "") or ""
    if raw == "" then return end
    local sel = "address:" .. (raw:sub(1, 2) == "0x" and raw or ("0x" .. raw))
    -- Re-check once after apps like Electron/Chromium apply saved bounds post-map.
    hl.timer(function() clampOpenedWindow(hl.get_window(sel)) end, { timeout = 150, type = "oneshot" })
end)

hl.window_rule({
    name = "pond-fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

hl.window_rule({
    name     = "pond-steam-toasts",
    match    = { class = "steam", title = "^notificationtoasts_\\d+_desktop$" },
    no_focus = true,
})

hl.window_rule({
    name   = "pond-satty-center",
    match  = { class = "^com\\.gabm\\.satty$" },
    float  = true,
    center = true,
})

-- Pond shell layer rules (blur for sidebar/cards/launcher, instant overlay for zones)
hl.layer_rule({
    name         = "pond-shell-blur",
    match        = { namespace = "^pond-(sidebar|volume|brightness|keyboard)$" },
    blur         = true,
    xray         = false,
    ignore_alpha = 0.05,
})

hl.layer_rule({
    name         = "pond-popup-blur",
    match        = { namespace = "^pond-((recording-pill|capture-pill)$|calendar-|battery-|notification-|settings-)" },
    blur         = true,
    xray         = false,
    ignore_alpha = 0.4,
})

hl.layer_rule({
    name    = "pond-capture-dismiss-instant",
    match   = { namespace = "^pond-(capture-dismiss|recording-edge)$" },
    no_anim = true,
})

hl.layer_rule({
    name         = "pond-vicinae-blur",
    match        = { namespace = "^vicinae$" },
    blur         = true,
    xray         = false,
    ignore_alpha = 0.2,
})

hl.layer_rule({
    name    = "pond-zones-instant",
    match   = { namespace = "^pond-zones$" },
    no_anim = true,
})

hl.layer_rule({
    name         = "pond-overview-blur",
    match        = { namespace = "^pond-overview$" },
    blur         = true,
    xray         = false,
    ignore_alpha = 0.05,
    no_anim      = true,
})

hl.layer_rule({
    name    = "pond-wallpaper-static",
    match   = { namespace = "^pond-wallpaper$" },
    no_anim = true,
})

---------------------
---- KEYBINDINGS ----
---------------------

-- Applications & Pond Shell
hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd("kitty"))
hl.bind(mainMod .. " + E",      hl.dsp.exec_cmd("luciole"))
hl.bind(mainMod .. " + I",      hl.dsp.exec_cmd("gtk-launch $(xdg-settings get default-web-browser)"))
hl.bind(mainMod .. " + Space",  hl.dsp.exec_cmd("/usr/bin/vicinae toggle"))
hl.bind(mainMod .. " + V",      hl.dsp.exec_cmd("/usr/bin/vicinae vicinae://launch/clipboard/history?toggle=true"))
hl.bind(mainMod .. " + B",         hl.dsp.exec_cmd(shellCmd .. " ipc call sidebar toggle"))
hl.bind(mainMod .. " + SHIFT + B", hl.dsp.exec_cmd(shellCmd .. " ipc call sidebar toggleExpanded"))
hl.bind(mainMod .. " + ALT + B",   hl.dsp.exec_cmd(shellCmd .. " ipc call sidebar toggleEdgeReveal"))
hl.bind(mainMod .. " + comma",  hl.dsp.exec_cmd(shellCmd .. " ipc call settings toggle"))
hl.bind(mainMod .. " + L",      hl.dsp.exec_cmd("/usr/bin/qs -p /usr/share/pond-interface/lockscreen ipc call lockscreen lock || /usr/bin/qs -d -p /usr/share/pond-interface/lockscreen"))
hl.bind(mainMod .. " + K",      hl.dsp.exec_cmd("hyprctl switchxkblayout all next"))

-- Media & Brightness controls (routed through Pond shell)
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd(shellCmd .. " ipc call volume increase"),     { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd(shellCmd .. " ipc call volume decrease"),     { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd(shellCmd .. " ipc call volume muteOutput"),   { locked = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd(shellCmd .. " ipc call volume muteInput"),    { locked = true })
hl.bind("XF86AudioNext",         hl.dsp.exec_cmd(shellCmd .. " ipc call media next"),          { locked = true })
hl.bind("XF86AudioPrev",         hl.dsp.exec_cmd(shellCmd .. " ipc call media previous"),      { locked = true })
hl.bind("XF86AudioPlay",         hl.dsp.exec_cmd(shellCmd .. " ipc call media playPause"),     { locked = true })
hl.bind("XF86AudioPause",        hl.dsp.exec_cmd(shellCmd .. " ipc call media playPause"),     { locked = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd(shellCmd .. " ipc call brightness increase"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(shellCmd .. " ipc call brightness decrease"), { locked = true, repeating = true })

-- Window controls
hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + T", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle", mode = "fullscreen" }))
hl.bind(mainMod .. " + C", hl.dsp.window.center())

-- Focus & raise stacked windows
hl.bind(mainMod .. " + Left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + Right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + Up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + Down",  hl.dsp.focus({ direction = "down" }))
-- Spatial overview, classic overview and MRU window switcher
hl.bind(mainMod .. " + O", hl.dsp.exec_cmd(shellCmd .. " ipc call overview spatial"))
hl.bind(mainMod .. " + SHIFT + O", hl.dsp.exec_cmd(shellCmd .. " ipc call overview toggle"))
-- Let overview previews handle middle-click themselves while the layer is open.
local middleOverview = hl.bind("mouse:274", hl.dsp.exec_cmd(shellCmd .. " ipc call overview spatial"))
middleOverview:set_enabled(not overviewOpen)
hl.on("layer.opened", function(layer)
    if layer.namespace == "pond-overview" then
        overviewOpen = true
        middleOverview:set_enabled(false)
    end
end)
hl.on("layer.closed", function(layer)
    -- The closing layer is still mapped during this callback.
    if layer.namespace == "pond-overview" then
        overviewOpen = overviewVisible(layer.address)
        middleOverview:set_enabled(not overviewOpen)
    end
end)

hl.gesture({
    fingers = 4, direction = "up",
    action = { finish = function(event)
        if not event.cancelled then hl.dispatch(hl.dsp.exec_cmd(shellCmd .. " ipc call overview spatial")) end
    end },
})
hl.bind("ALT + Tab",          hl.dsp.exec_cmd(shellCmd .. " ipc call overview switchNext"))
hl.bind("ALT + SHIFT + Tab",  hl.dsp.exec_cmd(shellCmd .. " ipc call overview switchPrev"))

-- Move/resize floating windows with Super + LMB / RMB
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Workspaces 1-9 (Ctrl moves & follows, Shift moves silently)
for i = 1, 9 do
    hl.bind(mainMod .. " + " .. i,          hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + CTRL + " .. i,   hl.dsp.window.move({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. i,  hl.dsp.window.move({ workspace = i, follow = false }))
end
hl.bind(mainMod .. " + Tab",        hl.dsp.focus({ workspace = "previous" }))
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Pond Zone Snapper (Tiling Shell-style overlapping zones)
hl.bind(mainMod .. " + Z",         hl.dsp.exec_cmd(shellCmd .. " ipc call zones toggle"))
hl.bind(mainMod .. " + SHIFT + Z", hl.dsp.exec_cmd(shellCmd .. " ipc call zones cycleLayout"))
hl.bind(mainMod .. " + ALT + F",   hl.dsp.exec_cmd(shellCmd .. " ipc call zones snapFull"))
hl.bind(mainMod .. " + ALT + Left",  hl.dsp.exec_cmd(shellCmd .. " ipc call zones snapHalf left"))
hl.bind(mainMod .. " + ALT + Right", hl.dsp.exec_cmd(shellCmd .. " ipc call zones snapHalf right"))
hl.bind(mainMod .. " + ALT + Up",    hl.dsp.exec_cmd(shellCmd .. " ipc call zones snapHalf top"))
hl.bind(mainMod .. " + ALT + Down",  hl.dsp.exec_cmd(shellCmd .. " ipc call zones snapHalf bottom"))
for i = 1, 9 do
    hl.bind(mainMod .. " + ALT + " .. i, hl.dsp.exec_cmd(shellCmd .. " ipc call zones snap " .. i))
end

-- Capture: Pond Capture Bar (Super+S) + direct screenshot, recording, and color picker binds
local configHome      = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
local screenshotCmd   = configHome .. "/hypr/screenshot.sh"
local screenrecordCmd = configHome .. "/hypr/screenrecord.sh"
hl.bind(mainMod .. " + S",         hl.dsp.exec_cmd(shellCmd .. " ipc call capture toggle"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd(screenshotCmd .. " region"))
hl.bind(mainMod .. " + ALT + S",   hl.dsp.exec_cmd(screenshotCmd .. " annotate-screen"))
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd(screenrecordCmd .. " toggle-region"))
hl.bind(mainMod .. " + ALT + R",   hl.dsp.exec_cmd(screenrecordCmd .. " toggle-screen"))
hl.bind(mainMod .. " + SHIFT + C", hl.dsp.exec_cmd(screenshotCmd .. " color"))

-- Session / Power
hl.bind(mainMod .. " + X", hl.dsp.exec_cmd(shellCmd .. " ipc call power toggle"))
hl.bind("CTRL + ALT + Delete", hl.dsp.exit())
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.dpms("off"))

-- Screen zoom. The plugin consumes continuous axis events itself. Ordinary
-- wheel bindings are only needed for the native, stepped fallback.
local zoomKeys = mainMod .. " + ALT + "
local zoomBinds = {}
local boundZoomPlugin, wheelStep, wheelLimit
function pondConfigureZoom(enabled, sensitivity, maximum, tracking)
    local plugin = hl.plugin.macos_zoom
    -- 100% corresponds to the upstream sensitivity of 0.01 and a 1.2× wheel step.
    local speed = sensitivity / 100
    local cfg = {
        cursor = {
            zoom_detached_camera = tracking == "edge",
            zoom_rigid = tracking == "center",
        },
    }
    if not enabled then cfg.cursor.zoom_factor = 1 end
    if plugin then
        cfg.plugin = { macos_zoom = {
            raw_scroll = enabled, modifier = mainMod .. "+ALT", consume_scroll = true,
            sensitivity = speed * 0.01, max_factor = maximum,
            independent_displays = enabled,
        } }
    end
    hl.config(cfg)
    -- Disabling must also restore magnified displays away from the pointer.
    if plugin and not enabled then plugin.adjust("reset") end
    -- The optional shortcut guide shares this Lua state. Reserve the chord
    -- for both smooth and stepped zoom, including live Settings changes.
    pondZoomModifierMask = enabled and (64 | 8) or nil -- Super + Alt

    -- Keep the bindings in place when only speed, limit or tracking changes.
    wheelStep, wheelLimit = 1 + speed * 0.2, maximum
    if enabled and #zoomBinds > 0 and boundZoomPlugin == plugin then return end
    for _, bind in ipairs(zoomBinds) do bind:unbind() end
    zoomBinds = {}
    boundZoomPlugin = plugin
    if not enabled then return end

    local function bind(key, description, action)
        table.insert(zoomBinds, hl.bind(zoomKeys .. key, action, { description = description }))
    end
    local function nativeZoom(factor)
        hl.config({ cursor = { zoom_factor = math.max(1, math.min(wheelLimit, factor)) } })
    end
    if not plugin then
        bind("mouse_up", "Zoom in", function() nativeZoom(hl.get_config("cursor.zoom_factor") * wheelStep) end)
        bind("mouse_down", "Zoom out", function() nativeZoom(hl.get_config("cursor.zoom_factor") / wheelStep) end)
    end
    bind("0", "Reset screen zoom", function()
        if plugin then plugin.adjust("reset") else nativeZoom(1) end
    end)
end

-- Optional Pond Settings GUI overrides (input & displays)
pcall(dofile, configHome .. "/hypr/pond-input.lua")
if not pcall(dofile, configHome .. "/hypr/pond-zoom.lua") then
    pondConfigureZoom(true, 100, 8, "follow")
end
pcall(dofile, configHome .. "/hypr/pond-displays.lua")

-- Optional per-user shortcuts and settings
pcall(dofile, configHome .. "/hypr/local.lua")
