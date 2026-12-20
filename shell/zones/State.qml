pragma Singleton
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import ".." as Shell

// Tiling Shell-style overlapping zone manager for Hyprland.
// Supports visual layout switching, live interactive layout editing,
// multi-zone spanning, and overlapping floating windows per zone.
Singleton {
  id: root

  property bool visible: false
  property bool editing: false
  property string targetOutputName: ""
  property string targetWindowAddress: ""
  property int gap: 10
  // Auto-snap mode for newly opened floating windows: "off" | "empty-first" | "cursor"
  property string autoSnapMode: "off"
  readonly property var validAutoSnapModes: ["off", "empty-first", "cursor"]

  function autoSnapLabel() {
    if (autoSnapMode === "empty-first") return "Auto: Smart";
    if (autoSnapMode === "cursor") return "Auto: Cursor";
    return "Auto: Off";
  }

  function setAutoSnapMode(mode) {
    if (validAutoSnapModes.indexOf(mode) < 0 || mode === autoSnapMode) return;
    autoSnapMode = mode;
    _saveConfig();
  }

  function cycleAutoSnapMode() {
    const idx = Math.max(0, validAutoSnapModes.indexOf(autoSnapMode));
    setAutoSnapMode(validAutoSnapModes[(idx + 1) % validAutoSnapModes.length]);
  }

  // Built-in layouts tailored for both laptops and large/ultrawide monitors.
  readonly property var defaultLayouts: [
    {
      id: "ultrawide-focus",
      name: "Focus 25/50/25",
      zones: [
        { x: 0.00, y: 0.0, w: 0.25, h: 1.0 },
        { x: 0.25, y: 0.0, w: 0.50, h: 1.0 },
        { x: 0.75, y: 0.0, w: 0.25, h: 1.0 }
      ]
    },
    {
      id: "three-columns",
      name: "3 Columns",
      zones: [
        { x: 0.0,   y: 0.0, w: 1 / 3, h: 1.0 },
        { x: 1 / 3, y: 0.0, w: 1 / 3, h: 1.0 },
        { x: 2 / 3, y: 0.0, w: 1 / 3, h: 1.0 }
      ]
    },
    {
      id: "two-columns",
      name: "2 Columns",
      zones: [
        { x: 0.0, y: 0.0, w: 0.5, h: 1.0 },
        { x: 0.5, y: 0.0, w: 0.5, h: 1.0 }
      ]
    },
    {
      id: "main-stack",
      name: "Main + Stack",
      zones: [
        { x: 0.0, y: 0.0, w: 0.6, h: 1.0 },
        { x: 0.6, y: 0.0, w: 0.4, h: 0.5 },
        { x: 0.6, y: 0.5, w: 0.4, h: 0.5 }
      ]
    },
    {
      id: "focus-side-stack",
      name: "Focus + Stack",
      zones: [
        { x: 0.00, y: 0.0, w: 0.25, h: 1.0 },
        { x: 0.25, y: 0.0, w: 0.50, h: 1.0 },
        { x: 0.75, y: 0.0, w: 0.25, h: 0.5 },
        { x: 0.75, y: 0.5, w: 0.25, h: 0.5 }
      ]
    },
    {
      id: "quadrants",
      name: "2×2 Grid",
      zones: [
        { x: 0.0, y: 0.0, w: 0.5, h: 0.5 },
        { x: 0.5, y: 0.0, w: 0.5, h: 0.5 },
        { x: 0.0, y: 0.5, w: 0.5, h: 0.5 },
        { x: 0.5, y: 0.5, w: 0.5, h: 0.5 }
      ]
    }
  ]

  property var layouts: defaultLayouts
  // Per-monitor active layout id: { "DP-1": "ultrawide-focus", "eDP-1": "two-columns" }
  property var monitorLayoutIds: ({})

  function cloneLayout(layout) {
    return {
      id: String(layout.id || ("custom-" + Date.now())),
      name: String(layout.name || "Custom Layout"),
      zones: (layout.zones || []).map(z => ({
        x: Number(z.x),
        y: Number(z.y),
        w: Number(z.w),
        h: Number(z.h)
      }))
    };
  }

  function activeOutputName() {
    if (targetOutputName) return targetOutputName;
    if (Shell.NiriMsg.focusedOutputName) return Shell.NiriMsg.focusedOutputName;
    return Shell.Displays.primary || "";
  }

  function layoutIdFor(outputName) {
    const saved = monitorLayoutIds[outputName];
    if (saved && layouts.some(l => l.id === saved))
      return saved;
    const mon = Shell.NiriMsg.monitors[outputName];
    if (mon && (mon.width >= 2200 || (mon.height > 0 && mon.width / mon.height >= 2.0)))
      return layouts[0]?.id || "ultrawide-focus";
    const twoCol = layouts.find(l => l.id === "two-columns");
    return twoCol ? twoCol.id : (layouts[0]?.id || "");
  }

  function layoutFor(outputName) {
    const id = layoutIdFor(outputName);
    return layouts.find(l => l.id === id) || layouts[0];
  }

  function setLayoutFor(outputName, layoutId) {
    if (!outputName || !layouts.some(l => l.id === layoutId)) return;
    const next = Object.assign({}, monitorLayoutIds);
    next[outputName] = layoutId;
    monitorLayoutIds = next;
    _saveState();
  }

  function cycleLayout(outputName, delta) {
    const out = outputName || activeOutputName();
    if (!out || !layouts.length) return;
    const currentId = layoutIdFor(out);
    const idx = Math.max(0, layouts.findIndex(l => l.id === currentId));
    const step = delta === -1 ? -1 : 1;
    const nextIdx = (idx + step + layouts.length) % layouts.length;
    setLayoutFor(out, layouts[nextIdx].id);
  }

  function saveLayout(editedLayout, outputName) {
    if (!editedLayout || !Array.isArray(editedLayout.zones) || editedLayout.zones.length === 0)
      return;
    const clean = cloneLayout(editedLayout);
    const list = layouts.map(l => cloneLayout(l));
    const existingIdx = list.findIndex(l => l.id === clean.id);
    if (existingIdx >= 0)
      list[existingIdx] = clean;
    else
      list.push(clean);
    layouts = list;
    _saveConfig();
    const out = outputName || activeOutputName();
    if (out)
      setLayoutFor(out, clean.id);
  }

  function makeDraftLayout() {
    const num = layouts.filter(l => String(l.id).startsWith("custom-")).length + 1;
    return {
      id: "custom-" + Date.now(),
      name: "Custom " + num,
      zones: [
        { x: 0.0, y: 0.0, w: 0.5, h: 1.0 },
        { x: 0.5, y: 0.0, w: 0.5, h: 1.0 }
      ]
    };
  }

  function createLayout(outputName) {
    const out = outputName || activeOutputName();
    const fresh = makeDraftLayout();
    saveLayout(fresh, out);
    return fresh;
  }

  function deleteLayout(layoutId, outputName) {
    if (layouts.length <= 1) return;
    const list = layouts.filter(l => l.id !== layoutId).map(l => cloneLayout(l));
    if (list.length === layouts.length) return;
    layouts = list;
    _saveConfig();
    const out = outputName || activeOutputName();
    if (out && monitorLayoutIds[out] === layoutId)
      setLayoutFor(out, list[0].id);
  }

  function resetDefaults(outputName) {
    layouts = defaultLayouts.map(l => cloneLayout(l));
    gap = 10;
    _saveConfig();
    const out = outputName || activeOutputName();
    if (out && !layouts.some(l => l.id === monitorLayoutIds[out]))
      setLayoutFor(out, layouts[0].id);
  }

  function setGap(newGap) {
    const clamped = Math.max(0, Math.min(32, Math.round(newGap)));
    if (clamped === gap) return;
    gap = clamped;
    _saveConfig();
  }

  function workArea(outputName, screenFallback) {
    const mon = Shell.NiriMsg.monitors[outputName];
    if (mon && mon.width > 0 && mon.height > 0) {
      const r = mon.reserved || [0, 0, 0, 0];
      return {
        monX: mon.x,
        monY: mon.y,
        x: r[0],
        y: r[1],
        width: Math.max(200, mon.width - r[0] - r[2]),
        height: Math.max(200, mon.height - r[1] - r[3])
      };
    }
    const w = screenFallback ? screenFallback.width : 1920;
    const h = screenFallback ? screenFallback.height : 1080;
    return {
      monX: 0,
      monY: 0,
      x: 0,
      y: 0,
      width: Math.max(200, w),
      height: Math.max(200, h)
    };
  }

  function pixelRectForNormalized(area, rect) {
    const g = root.gap;
    const innerX = area.x + g;
    const innerY = area.y + g;
    const innerW = Math.max(100, area.width - g * 2);
    const innerH = Math.max(100, area.height - g * 2);

    const x1 = rect.x;
    const y1 = rect.y;
    const x2 = Math.min(1, rect.x + rect.w);
    const y2 = Math.min(1, rect.y + rect.h);

    const leftPad = x1 > 0.001 ? Math.floor(g / 2) : 0;
    const topPad = y1 > 0.001 ? Math.floor(g / 2) : 0;
    const rightPad = x2 < 0.999 ? Math.ceil(g / 2) : 0;
    const bottomPad = y2 < 0.999 ? Math.ceil(g / 2) : 0;

    const px = Math.round(innerX + x1 * innerW) + leftPad;
    const py = Math.round(innerY + y1 * innerH) + topPad;
    const pr = Math.round(innerX + x2 * innerW) - rightPad;
    const pb = Math.round(innerY + y2 * innerH) - bottomPad;

    return {
      x: px,
      y: py,
      width: Math.max(100, pr - px),
      height: Math.max(100, pb - py)
    };
  }

  // Count how many windows on the monitor's active workspace currently overlap/occupy this zone rect.
  function windowCountInZone(outputName, area, normRect) {
    const mon = Shell.NiriMsg.monitors[outputName];
    if (!mon) return 0;
    const activeWsId = mon.activeWorkspaceId;
    if (!(activeWsId > 0)) return 0;
    const zr = pixelRectForNormalized(area, normRect);
    const gx = area.monX + zr.x;
    const gy = area.monY + zr.y;
    let count = 0;
    for (const id in Shell.NiriMsg._windows) {
      const w = Shell.NiriMsg._windows[id];
      if (!w || w.workspaceId !== activeWsId) continue;
      const cx = w.x + w.width / 2;
      const cy = w.y + w.height / 2;
      if (cx >= gx && cx <= gx + zr.width && cy >= gy && cy <= gy + zr.height)
        count++;
    }
    return count;
  }

  function unionNormalizedRect(zones, indices) {
    if (!indices || !indices.length) return null;
    let minX = 1, minY = 1, maxX = 0, maxY = 0;
    for (const idx of indices) {
      const z = zones[idx];
      if (!z) continue;
      minX = Math.min(minX, z.x);
      minY = Math.min(minY, z.y);
      maxX = Math.max(maxX, z.x + z.w);
      maxY = Math.max(maxY, z.y + z.h);
    }
    if (maxX <= minX || maxY <= minY) return null;
    return { x: minX, y: minY, w: maxX - minX, h: maxY - minY };
  }

  function snapToNormalized(outputName, normRect, windowAddress, screenFallback, destination) {
    if (!normRect) return;
    const out = outputName || activeOutputName();
    const area = workArea(out, screenFallback);
    const localRect = pixelRectForNormalized(area, normRect);
    const globalX = Math.round(area.monX + localRect.x);
    const globalY = Math.round(area.monY + localRect.y);
    const w = Math.round(localRect.width);
    const h = Math.round(localRect.height);

    const addrLiteral = JSON.stringify(String(windowAddress || targetWindowAddress || Shell.NiriMsg.activeWindow?.address || ""));
    const lua =
      "local addr = " + addrLiteral + "; "
      + "local w = (addr ~= \"\") and hl.get_window(\"address:\" .. addr) or hl.get_active_window(); "
      + "if w then "
      + "  local raw = tostring(w.address or \"\"); "
      + "  local sel = \"address:\" .. (raw:sub(1, 2) == \"0x\" and raw or (\"0x\" .. raw)); "
      + "  if not w.floating then hl.dispatch(hl.dsp.window.float({ action = \"enable\", window = sel })) end; "
      + (destination ? "hl.dispatch(hl.dsp.window.move({ workspace = " + Number(destination)
          + ", follow = false, window = sel })); " : "")
      + "  hl.dispatch(hl.dsp.window.resize({ x = " + w + ", y = " + h + ", relative = false, window = sel })); "
      + "  hl.dispatch(hl.dsp.window.move({ x = " + globalX + ", y = " + globalY + ", relative = false, window = sel })); "
      + (destination ? "" : "  hl.dispatch(hl.dsp.focus({ window = sel })); "
          + "  hl.dispatch(hl.dsp.window.alter_zorder({ mode = \"top\", window = sel })); ")
      + "end";

    Shell.NiriMsg.evalHypr(lua, () => Shell.NiriMsg.refresh());
    close();
  }

  function snapToZones(outputName, indices, screenFallback) {
    const out = outputName || activeOutputName();
    const layout = layoutFor(out);
    if (!layout || !layout.zones) return;
    const norm = unionNormalizedRect(layout.zones, indices);
    if (!norm) return;
    snapToNormalized(out, norm, targetWindowAddress, screenFallback);
  }

  function open(startEditing) {
    targetOutputName = Shell.NiriMsg.focusedOutputName || Shell.Displays.primary || "";
    targetWindowAddress = Shell.NiriMsg.activeWindow?.address || "";
    editing = !!startEditing;
    visible = true;
  }

  function close() {
    visible = false;
    editing = false;
    targetWindowAddress = "";
  }

  function toggle() {
    if (visible) close();
    else open(false);
  }

  property var _pendingAutoSnap: []

  Connections {
    target: Shell.NiriMsg
    function onWindowOpened(address, workspaceName, appClass, title) {
      root._scheduleAutoSnap(address, workspaceName, appClass, title);
    }
  }

  Timer {
    id: autoSnapTimer
    interval: 90
    onTriggered: root._flushAutoSnap()
  }

  function _scheduleAutoSnap(address, workspaceName, appClass, title) {
    if (autoSnapMode === "off" || !address) return;
    if (workspaceName && workspaceName.indexOf("special:") === 0) return;
    const cls = String(appClass || "").toLowerCase();
    const ttl = String(title || "").toLowerCase();
    if (/polkit|pinentry|zenity|kdialog|xdg-desktop-portal|vicinae|nm-connection-editor|blueman|satty/.test(cls))
      return;
    if (/picture-in-picture|notificationtoasts_/.test(ttl))
      return;
    if (_pendingAutoSnap.indexOf(address) < 0)
      _pendingAutoSnap.push(address);
    autoSnapTimer.restart();
  }

  function _flushAutoSnap() {
    if (_pendingAutoSnap.length === 0) return;
    const batch = _pendingAutoSnap.slice();
    _pendingAutoSnap = [];
    for (const addr of batch)
      _autoSnapAddress(addr);
  }

  function _autoSnapAddress(address) {
    if (autoSnapMode === "off" || !address) return;
    const out = Shell.NiriMsg.focusedOutputName || Shell.Displays.primary || "";
    const layout = layoutFor(out);
    if (!layout || !layout.zones || layout.zones.length === 0) return;
    const area = workArea(out, null);

    // Build global pixel rects sorted primary-first (largest area first, ties left-to-right).
    const indexed = layout.zones.map((z, idx) => {
      const r = pixelRectForNormalized(area, z);
      return {
        idx: idx,
        x: Math.round(area.monX + r.x),
        y: Math.round(area.monY + r.y),
        w: Math.round(r.width),
        h: Math.round(r.height),
        area: z.w * z.h
      };
    });
    indexed.sort((a, b) => {
      if (Math.abs(b.area - a.area) > 0.01) return b.area - a.area;
      if (a.x !== b.x) return a.x - b.x;
      return a.y - b.y;
    });

    const luaZones = "{" + indexed.map(z =>
      "{x=" + z.x + ",y=" + z.y + ",w=" + z.w + ",h=" + z.h + "}"
    ).join(",") + "}";

    const selLit = JSON.stringify("address:" + address);
    const modeLit = JSON.stringify(autoSnapMode);
    const lua =
      "local sel = " + selLit + "; "
      + "local w = hl.get_window(sel); "
      + "if not w or not w.mapped or not w.floating or w.pinned or (w.fullscreen and w.fullscreen ~= 0) then return end; "
      + "local sz = w.size; "
      + "if sz and sz.x > 0 and sz.y > 0 and sz.x < 360 and sz.y < 260 then return end; "
      + "local zones = " + luaZones + "; "
      + "local mode = " + modeLit + "; "
      + "local target = zones[1]; "
      + "if mode == \"cursor\" then "
      + "  local p = hl.get_cursor_pos(); "
      + "  if p then for _, z in ipairs(zones) do "
      + "    if p.x >= z.x and p.x <= z.x + z.w and p.y >= z.y and p.y <= z.y + z.h then target = z; break end "
      + "  end end "
      + "else "
      + "  local others = w.workspace and hl.get_workspace_windows(w.workspace) or {}; "
      + "  local occupied = {}; local bestRank = 999999; local activeZone = nil; "
      + "  for _, o in ipairs(others) do "
      + "    if o.address ~= w.address and o.mapped and not o.hidden and o.at and o.size then "
      + "      local cx = o.at.x + o.size.x / 2; local cy = o.at.y + o.size.y / 2; "
      + "      for zi, z in ipairs(zones) do "
      + "        if cx >= z.x and cx <= z.x + z.w and cy >= z.y and cy <= z.y + z.h then "
      + "          occupied[zi] = true; "
      + "          local r = o.focus_history_id or 999999; "
      + "          if r < bestRank then bestRank = r; activeZone = z end "
      + "          break "
      + "        end "
      + "      end "
      + "    end "
      + "  end "
      + "  local emptyFound = nil; "
      + "  for zi, z in ipairs(zones) do if not occupied[zi] then emptyFound = z; break end end "
      + "  target = emptyFound or activeZone or zones[1]; "
      + "end; "
      + "if target then "
      + "  hl.dispatch(hl.dsp.window.resize({ x = target.w, y = target.h, relative = false, window = sel })); "
      + "  hl.dispatch(hl.dsp.window.move({ x = target.x, y = target.y, relative = false, window = sel })); "
      + "  hl.dispatch(hl.dsp.window.alter_zorder({ mode = \"top\", window = sel })); "
      + "end";

    Shell.NiriMsg.evalHypr(lua, () => Shell.NiriMsg.refresh());
  }

  IpcHandler {
    target: "zones"
    function toggle(): void { root.toggle(); }
    function open(): void { root.open(false); }
    function edit(): void { root.open(true); }
    function close(): void { root.close(); }
    function cycleLayout(): void { root.cycleLayout(root.activeOutputName(), 1); }
    function setLayout(layoutId: string): void { root.setLayoutFor(root.activeOutputName(), layoutId); }
    function setAutoSnap(mode: string): void { root.setAutoSnapMode(mode); }
    function cycleAutoSnap(): void { root.cycleAutoSnapMode(); }
    function snap(zoneNumber: int): void {
      const idx = zoneNumber - 1;
      if (idx < 0) return;
      root.snapToZones(root.activeOutputName(), [idx], null);
    }
    function snapSpan(fromZone: int, toZone: int): void {
      const a = Math.min(fromZone, toZone) - 1;
      const b = Math.max(fromZone, toZone) - 1;
      if (a < 0) return;
      const list = [];
      for (let i = a; i <= b; i++) list.push(i);
      root.snapToZones(root.activeOutputName(), list, null);
    }
    function snapHalf(side: string): void {
      const rects = {
        left:   { x: 0.0, y: 0.0, w: 0.5, h: 1.0 },
        right:  { x: 0.5, y: 0.0, w: 0.5, h: 1.0 },
        top:    { x: 0.0, y: 0.0, w: 1.0, h: 0.5 },
        bottom: { x: 0.0, y: 0.5, w: 1.0, h: 0.5 }
      };
      if (rects[side])
        root.snapToNormalized(root.activeOutputName(), rects[side], "", null);
    }
    function snapFull(): void {
      root.snapToNormalized(root.activeOutputName(), { x: 0.0, y: 0.0, w: 1.0, h: 1.0 }, "", null);
    }
  }

  function _saveConfig() {
    const payload = JSON.stringify({
      gap: root.gap,
      autoSnapMode: root.autoSnapMode,
      layouts: root.layouts
    }, null, 2) + "\n";
    configFile.setText(payload);
  }

  function _saveState() {
    const payload = JSON.stringify({ monitorLayoutIds: root.monitorLayoutIds }, null, 2) + "\n";
    stateFile.setText(payload);
  }

  FileView {
    id: configFile
    path: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/pond-interface/zones.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        const parsed = JSON.parse(text());
        if (typeof parsed.gap === "number" && parsed.gap >= 0 && parsed.gap <= 32)
          root.gap = Math.round(parsed.gap);
        if (typeof parsed.autoSnapMode === "string" && root.validAutoSnapModes.indexOf(parsed.autoSnapMode) >= 0)
          root.autoSnapMode = parsed.autoSnapMode;
        if (Array.isArray(parsed.layouts) && parsed.layouts.length > 0)
          root.layouts = parsed.layouts;
      } catch (e) {
        console.warn("pond zones: invalid zones.json:", e);
      }
    }
  }

  FileView {
    id: stateFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/pond-interface/zones-state.json"
    printErrors: false
    onLoaded: {
      try {
        const parsed = JSON.parse(text());
        if (parsed && typeof parsed.monitorLayoutIds === "object")
          root.monitorLayoutIds = parsed.monitorLayoutIds;
      } catch (e) {
        console.warn("pond zones: invalid zones-state.json:", e);
      }
    }
  }
}
