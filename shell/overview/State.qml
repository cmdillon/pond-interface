pragma Singleton
import QtQuick
import "../WorkspaceGrid.js" as Grid
import QtCore
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import ".." as Shell
import "../zones" as Zones

// State and IPC controller for Pond's Visual Overview (Super + Shift + O)
// with 3 switchable Pond-native styles (gallery, stage, split) and
// MRU Visual Window Switcher (Alt + Tab).
Singleton {
  id: root

  property bool visible: false
  // "spatial", "overview" or "switcher"
  property string mode: "overview"
  // "gallery" | "stage" | "split" (persisted to ~/.config/pond-interface/overview.json)
  property string overviewStyle: "stage"
  property string targetOutputName: ""
  property int selectedIndex: 0
  property int workspaceFilter: 0 // 0 = all workspaces (Gallery)
  property int stageWorkspaceId: 1 // currently previewed workspace (Stage)
  property string searchQuery: ""
  // Stable ListModel synced in-place via move() so WindowCard delegates and
  // their ScreencopyView GPU textures survive MRU order changes without flicker.
  property ListModel switcherModel: ListModel {}

  readonly property var validStyles: ["gallery", "stage", "split"]

  Connections {
    target: Shell.NiriMsg
    function onWindowsUpdated() { root._syncSwitcherModel(); }
  }

  Component.onCompleted: _syncSwitcherModel()

  function _syncSwitcherModel() {
    const mru = allWindowsMru();
    const desired = mru.map(w => ({
      winId: w.id,
      address: String(w.address || ""),
      appId: String(w.appId || ""),
      title: String(w.title || ""),
      workspaceId: Number(w.workspaceId || 0),
      output: String(w.output || ""),
      isFocused: !!w.isFocused,
      focusHistoryId: Number(w.focusHistoryId !== undefined ? w.focusHistoryId : 999999)
    }));

    const model = switcherModel;
    for (let i = 0; i < desired.length; i++) {
      const d = desired[i];
      let j = -1;
      for (let s = i; s < model.count; s++) {
        if (model.get(s).winId === d.winId) { j = s; break; }
      }
      if (j === -1) {
        model.insert(i, d);
        continue;
      }
      if (j !== i)
        model.move(j, i, 1);
      const cur = model.get(i);
      for (const key of Object.keys(d)) {
        if (cur[key] !== d[key])
          model.setProperty(i, key, d[key]);
      }
    }
    while (model.count > desired.length)
      model.remove(model.count - 1);
  }

  function setStyle(style) {
    if (validStyles.indexOf(style) < 0) return;
    if (overviewStyle !== style) {
      overviewStyle = style;
      selectedIndex = 0;
      _saveConfig();
    }
  }

  function cycleStyle() {
    const idx = Math.max(0, validStyles.indexOf(overviewStyle));
    setStyle(validStyles[(idx + 1) % validStyles.length]);
  }

  readonly property var _toplevelByAddr: {
    const map = {};
    const list = Hyprland.toplevels ? Hyprland.toplevels.values : [];
    for (let i = 0; i < list.length; i++) {
      const ht = list[i];
      if (ht && ht.address)
        map[_normAddr(ht.address)] = ht.wayland || null;
    }
    return map;
  }

  function _normAddr(addr) {
    const s = String(addr || "");
    return (s.startsWith("0x") || s.startsWith("0X") ? s.slice(2) : s).toLowerCase();
  }

  function waylandToplevelFor(address) {
    const target = _normAddr(address);
    return target ? (_toplevelByAddr[target] ?? null) : null;
  }

  function allWindowsMru() {
    const wins = [];
    for (const id in Shell.NiriMsg._windows) {
      const w = Shell.NiriMsg._windows[id];
      if (w) wins.push(w);
    }
    wins.sort((a, b) => {
      const fa = a.focusHistoryId !== undefined ? a.focusHistoryId : 999999;
      const fb = b.focusHistoryId !== undefined ? b.focusHistoryId : 999999;
      if (fa !== fb) return fa - fb;
      return a.id - b.id;
    });
    return wins;
  }

  function filteredOverviewWindows() {
    const q = (searchQuery || "").trim().toLowerCase();
    const wins = [];
    for (const id in Shell.NiriMsg._windows) {
      const w = Shell.NiriMsg._windows[id];
      if (!w) continue;
      if (overviewStyle === "gallery" && workspaceFilter > 0 && w.workspaceId !== workspaceFilter)
        continue;
      if (overviewStyle === "stage" && stageWorkspaceId > 0 && w.workspaceId !== stageWorkspaceId)
        continue;
      if (q) {
        const hay = (String(w.title || "") + " " + String(w.appId || "")).toLowerCase();
        if (hay.indexOf(q) < 0) continue;
      }
      wins.push(w);
    }
    wins.sort((a, b) => {
      if (overviewStyle === "split") {
        const fa = a.focusHistoryId !== undefined ? a.focusHistoryId : 999999;
        const fb = b.focusHistoryId !== undefined ? b.focusHistoryId : 999999;
        if (fa !== fb) return fa - fb;
      } else {
        if (a.workspaceId !== b.workspaceId) return Grid.order(a.workspaceId) - Grid.order(b.workspaceId);
        const colA = Math.round(a.x / 80);
        const colB = Math.round(b.x / 80);
        if (colA !== colB) return colA - colB;
      }
      return a.id - b.id;
    });
    return wins;
  }

  function activeWorkspaces() {
    const occupied = {};
    for (const id in Shell.NiriMsg._windows) {
      const w = Shell.NiriMsg._windows[id];
      if (w) occupied[w.workspaceId] = (occupied[w.workspaceId] || 0) + 1;
    }
    const list = [];
    const seen = {};
    for (const ws of Shell.NiriMsg.workspaces) {
      if (seen[ws.id]) continue;
      const count = occupied[ws.id] || 0;
      if (count === 0 && !ws.isActive && !ws.isFocused) continue;
      seen[ws.id] = true;
      list.push({
        id: ws.id,
        name: ws.name || String(ws.id),
        output: ws.output || "",
        isActive: !!ws.isActive,
        isFocused: !!ws.isFocused,
        count: count
      });
    }
    list.sort((a, b) => Grid.order(a.id) - Grid.order(b.id));
    return list;
  }

  // Normalized [0..1] rects for every window on wsId, for Spatial Stage mini workspace maps.
  function spatialRectsForWorkspace(wsId) {
    const rects = [];
    for (const id in Shell.NiriMsg._windows) {
      const w = Shell.NiriMsg._windows[id];
      if (!w || w.workspaceId !== wsId) continue;
      const mon = Shell.NiriMsg.monitors[w.output]
          || Shell.NiriMsg.monitors[targetOutputName]
          || Shell.NiriMsg.monitors[Shell.NiriMsg.focusedOutputName];
      const mx = mon ? mon.x : 0;
      const my = mon ? mon.y : 0;
      const mw = mon && mon.width > 0 ? mon.width : 1920;
      const mh = mon && mon.height > 0 ? mon.height : 1080;
      const nx = Math.max(0, Math.min(0.92, (w.x - mx) / mw));
      const ny = Math.max(0, Math.min(0.90, (w.y - my) / mh));
      const nw = Math.max(0.08, Math.min(1 - nx, w.width / mw));
      const nh = Math.max(0.10, Math.min(1 - ny, w.height / mh));
      rects.push({ x: nx, y: ny, w: nw, h: nh, isFocused: !!w.isFocused, id: w.id });
    }
    return rects;
  }

  function nextEmptyWorkspaceId() {
    const spaces = Shell.NiriMsg.workspaces;
    const active = spaces.find(w => w.isFocused);
    return spaces.find(w => w.output === active?.output && !w.hasWindows)?.id ?? 0;
  }

  function activateWindow(win) {
    if (!win) return;
    const winId = win.id !== undefined ? win.id : win.winId;
    if (winId === undefined) return;
    close();
    Shell.NiriMsg.focusWindow(winId);
  }

  function closeWindow(win) {
    if (!win || !win.address) return;
    const sel = JSON.stringify("address:" + win.address);
    Shell.NiriMsg.evalHypr("hl.dispatch(hl.dsp.window.close({ window = " + sel + " }))", () => {
      Shell.NiriMsg.refresh();
    });
  }

  function moveWindowToWorkspace(win, targetWsId) {
    if (!win || !win.address || !(targetWsId > 0)) return;
    const sel = JSON.stringify("address:" + win.address);
    Shell.NiriMsg.evalHypr(
      "hl.dispatch(hl.dsp.window.move({ workspace = " + Number(targetWsId)
      + ", follow = false, window = " + sel + " }))",
      () => Shell.NiriMsg.refresh()
    );
  }

  function openZonesForWindow(win) {
    if (!win) return;
    close();
    Shell.NiriMsg.focusWindow(win.id);
    Zones.State.targetOutputName = win.output || Shell.NiriMsg.focusedOutputName || Shell.Displays.primary || "";
    Zones.State.targetWindowAddress = win.address || "";
    Zones.State.editing = false;
    Zones.State.visible = true;
  }

  function switchWorkspace(wsId) {
    close();
    Shell.NiriMsg.focusWorkspace(wsId);
  }

  function openOverview(spatial = false) {
    Hyprland.refreshToplevels();
    Shell.NiriMsg.refresh();
    if (!spatial)
      _syncSwitcherModel();
    targetOutputName = Shell.NiriMsg.focusedOutputName || Shell.Displays.primary || "";
    const focusedWs = Shell.NiriMsg.workspaces.find(w => w.isFocused) || Shell.NiriMsg.workspaces[0];
    stageWorkspaceId = focusedWs ? focusedWs.id : 1;
    mode = spatial ? "spatial" : "overview";
    workspaceFilter = 0;
    searchQuery = "";
    selectedIndex = 0;
    visible = true;
  }

  function toggleOverview() {
    if (visible && mode === "overview") close();
    else openOverview();
  }

  property bool spatialAvailable: Quickshell.env("POND_SPATIAL_OVERVIEW") !== "0"
  function toggleSpatial() {
    if (!spatialAvailable) toggleOverview();
    else if (visible && mode === "spatial") close();
    else openOverview(true);
  }

  function stepSwitcher(delta) {
    Hyprland.refreshToplevels();
    _syncSwitcherModel();
    const list = allWindowsMru();
    if (list.length === 0) {
      close();
      return;
    }
    if (!visible || mode !== "switcher") {
      targetOutputName = Shell.NiriMsg.focusedOutputName || Shell.Displays.primary || "";
      mode = "switcher";
      searchQuery = "";
      workspaceFilter = 0;
      selectedIndex = list.length > 1 ? (delta < 0 ? list.length - 1 : 1) : 0;
      visible = true;
    } else {
      selectedIndex = (selectedIndex + (delta < 0 ? -1 : 1) + list.length) % list.length;
    }
  }

  function confirmSelection() {
    const list = mode === "switcher" ? allWindowsMru() : filteredOverviewWindows();
    if (list.length > 0) {
      const idx = Math.max(0, Math.min(list.length - 1, selectedIndex));
      activateWindow(list[idx]);
    } else {
      close();
    }
  }

  function close() {
    visible = false;
    searchQuery = "";
    workspaceFilter = 0;
  }

  signal spatialNavigation(int key)

  IpcHandler {
    target: "overview"
    function navigate(direction: string): void {
      if (!root.visible || root.mode !== "spatial") return;
      const key = { left: Qt.Key_Left, right: Qt.Key_Right, up: Qt.Key_Up, down: Qt.Key_Down }[direction];
      if (typeof key === "number") root.spatialNavigation(key);
    }
    function toggle(): void { root.toggleOverview(); }
    function spatial(): void { root.toggleSpatial(); }
    function open(): void { root.openOverview(); }
    function close(): void { root.close(); }
    function switchNext(): void { root.stepSwitcher(1); }
    function switchPrev(): void { root.stepSwitcher(-1); }
    function setStyle(style: string): void { root.setStyle(style); }
    function cycleStyle(): void { root.cycleStyle(); }
  }

  function _saveConfig() {
    configFile.setText(JSON.stringify({ style: root.overviewStyle }, null, 2) + "\n");
  }

  FileView {
    id: configFile
    path: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/pond-interface/overview.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        const parsed = JSON.parse(text());
        if (parsed && root.validStyles.indexOf(parsed.style) >= 0)
          root.overviewStyle = parsed.style;
      } catch (e) {
        console.warn("pond overview: invalid overview.json:", e);
      }
    }
  }
}
