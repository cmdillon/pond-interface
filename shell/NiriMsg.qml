pragma Singleton
import QtQuick
import "WorkspaceGrid.js" as Grid
import Quickshell
import Quickshell.Io
import "screenshot" as Screenshot

// Hyprland IPC adapter preserving Pond's NiriMsg singleton API so Sidebar.qml,
// minimap/Map.qml, minimap/DragSession.qml, KeyboardFeedback.qml, audio/State.qml,
// notifications/State.qml, and settings/State.qml stay untouched for clean upstream rebases.
Singleton {
  id: root

  property var workspaces: []
  property var keyboardLayouts: []
  property int keyboardLayoutIndex: 0
  signal keyboardLayoutSwitched
  signal windowOpened(string address, string workspaceName, string appClass, string title)
  signal systemDialogOpened(string address, string appClass, string title)
  signal windowsUpdated
  property bool overviewOpen: false
  property bool systemDialogOpen: false
  property var dragOrigin: null
  property bool _workspaceLauncherOpen: false
  property var _windows: ({})
  property var _appInfoCache: ({})
  property var _hicolorCache: ({})
  property var workspaceWindows: ({})
  property var _workspaceJsonById: ({})
  property var _workspacesById: ({})
  property ListModel workspaceRows: ListModel {}

  // Additive Hyprland state consumed by shell/zones/.
  property var monitors: ({})
  property var activeWindow: null
  readonly property string screenGeometryKey: Quickshell.screens
      .map(s => s.name + ":" + s.width + "x" + s.height + "@" + s.devicePixelRatio)
      .join(";")
  onScreenGeometryKeyChanged: if (_hasSnapshot) refresh()

  property var _addrToId: ({})
  property var _idToAddr: ({})
  property int _nextWinId: 1
  property var _slotOrder: ({})
  property var _systemDialogAddrs: ({})
  property int _dialogEventSeq: 0
  property int _snapshotDialogSeq: 0
  property bool _refreshPending: false
  property bool _devicesDirty: true
  property bool _snapshotIncludesDevices: false
  property bool _hasSnapshot: false
  property int _lastFocusedWorkspaceId: -1

  readonly property string _hyprSig: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
  readonly property string _socket2Path: _hyprSig
      ? (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hypr/" + _hyprSig + "/.socket2.sock"
      : ""

  readonly property string focusedOutputName: {
    for (const workspace of workspaces) {
      if (workspace.isFocused)
        return String(workspace.output || "");
    }
    for (const name in monitors) {
      if (monitors[name].focused)
        return name;
    }
    return "";
  }

  function _idForAddress(addr) {
    if (!addr || addr === "0x0")
      return -1;
    const key = String(addr);
    if (_addrToId[key] === undefined) {
      const id = _nextWinId++;
      _addrToId[key] = id;
      _idToAddr[id] = key;
    }
    return _addrToId[key];
  }

  function _addressForId(id) {
    return _idToAddr[id] || "";
  }

  function _luaString(value) {
    return JSON.stringify(String(value));
  }

  function evalHypr(luaCode, done) {
    if (!_hyprSig) {
      if (done) done(false);
      return false;
    }
    if (!done) {
      Quickshell.execDetached(["hyprctl", "eval", luaCode]);
      return true;
    }
    return _runCommand(["hyprctl", "eval", luaCode], done);
  }

  function refresh() {
    if (_hyprSig)
      refreshDebounce.restart();
  }

  function _normalizeAddress(rawAddr) {
    const trimmed = String(rawAddr || "").trim();
    if (!trimmed) return "";
    return trimmed.startsWith("0x") ? trimmed : ("0x" + trimmed);
  }

  function _isSystemDialogClass(cls) {
    return /^(hyprpolkitagent|.*pol(icy)?kit.*|pinentry.*|gcr-prompter|.*ssh-askpass|xdg-desktop-portal.*)$/i.test(
      String(cls || "").trim()
    );
  }

  function focusAddress(addr) {
    const normalized = _normalizeAddress(addr);
    if (!normalized) return;
    const sel = _luaString("address:" + normalized);
    evalHypr(
      "hl.dispatch(hl.dsp.focus({ window = " + sel + " })); "
      + "hl.dispatch(hl.dsp.window.alter_zorder({ mode = \"top\", window = " + sel + " }))"
    );
  }

  function focusWindow(id) {
    const addr = _addressForId(id);
    if (!addr) return;
    // Focus and raise to top so clicking a stacked window in the Minimap works as visual Alt+Tab.
    focusAddress(addr);
  }

  function focusWorkspace(id) {
    const wsId = Number(id);
    if (!(wsId > 0)) return;
    evalHypr("hl.dispatch(hl.dsp.focus({ workspace = " + wsId + " }))");
  }

  function onFocusedOutput(workspaceId) {
    const ws = _workspacesById[workspaceId];
    return !!ws && ws.output === focusedOutputName;
  }

  function openLauncher(workspaceId) {
    const wsId = Number(workspaceId);
    const workspace = _workspacesById[wsId];
    if (!workspace) return;
    if (workspace.isFocused) {
      Quickshell.execDetached(["vicinae", "open"]);
      return;
    }
    evalHypr("hl.dispatch(hl.dsp.focus({ workspace = " + wsId + " }))", success => {
      if (success)
        Quickshell.execDetached(["vicinae", "open"]);
    });
  }

  function moveWindow(id, workspaceId, slot, done) {
    const win = _windows[id];
    const addr = _addressForId(id);
    const wsId = Number(workspaceId);
    if (!win || !addr || !(wsId > 0))
      return false;
    _slotOrder[id] = slot;
    if (win.workspaceId === wsId) {
      if (done) Qt.callLater(() => done(true));
      return true;
    }
    const sel = _luaString("address:" + addr);
    return evalHypr(
      "hl.dispatch(hl.dsp.window.move({ workspace = " + wsId + ", follow = false, window = " + sel + " }))",
      success => {
        if (success)
          refresh();
        if (done) done(success);
      }
    );
  }

  function windowExists(id) { return _windows[id] !== undefined; }

  function showWindowOverview(id, done) {
    const win = _windows[id];
    const workspace = win ? _workspacesById[win.workspaceId] : null;
    if (!workspace || dragOrigin)
      return false;
    dragOrigin = Object.assign({}, win, {
      workspaceName: workspace.name,
      overviewOpen: overviewOpen
    });
    if (onFocusedOutput(win.workspaceId)) {
      const addr = _addressForId(id);
      if (addr) {
        const sel = _luaString("address:" + addr);
        return evalHypr("hl.dispatch(hl.dsp.focus({ window = " + sel + " }))", done);
      }
    }
    if (done) Qt.callLater(() => done(true));
    return true;
  }

  function finishWindowDrag(restore, done) {
    const origin = dragOrigin;
    if (!origin)
      return false;
    const finish = success => {
      dragOrigin = null;
      _recompute();
      refresh();
      if (done) done(success);
    };
    if (restore && windowExists(origin.id) && _windows[origin.id].workspaceId !== origin.workspaceId) {
      const addr = _addressForId(origin.id);
      if (addr) {
        const sel = _luaString("address:" + addr);
        return evalHypr(
          "hl.dispatch(hl.dsp.window.move({ workspace = " + Number(origin.workspaceId)
          + ", follow = false, window = " + sel + " }))",
          finish
        );
      }
    }
    Qt.callLater(() => finish(true));
    return true;
  }

  function moveWorkspace(id, targetId, done) {
    if (done) Qt.callLater(() => done(true));
    return true;
  }

  property var _cmdQueue: []
  property var _cmdDone: null

  function _runCommand(argv, done) {
    if (_cmdDone) {
      _cmdQueue.push({ argv: argv, done: done });
      return true;
    }
    _cmdDone = done;
    cmdProc.command = argv;
    cmdProc.running = true;
    return true;
  }

  function _finishCommand(success) {
    const done = _cmdDone;
    _cmdDone = null;
    if (done) done(success);
    if (_cmdQueue.length > 0) {
      const next = _cmdQueue.shift();
      _runCommand(next.argv, next.done);
    }
  }

  Process {
    id: cmdProc
    onExited: (exitCode, exitStatus) => root._finishCommand(exitCode === 0)
  }

  function appMatches(appId, appName, desktopEntry) {
    function normalize(value) {
      return String(value || "").toLowerCase().replace(/\.desktop$/, "").replace(/[^a-z0-9]+/g, "");
    }
    const wanted = desktopEntry || appName;
    if (!appId || !wanted) return false;
    const entry = DesktopEntries.heuristicLookup(appId);
    const target = DesktopEntries.heuristicLookup(wanted);
    if (entry && target) return entry.id === target.id;
    return [appId, entry?.id, entry?.name].some(value => normalize(value) === normalize(wanted));
  }

  function focusApp(appName, desktopEntry) {
    const win = Object.values(_windows).find(w => appMatches(w.appId, appName, desktopEntry));
    if (win) focusWindow(win.id);
    return !!win;
  }

  // Hyprland event stream (.socket2.sock) for instant reactive updates.
  Socket {
    id: eventSocket
    path: root._socket2Path
    connected: root._socket2Path !== ""
    onConnectedChanged: {
      if (connected) {
        reconnectTimer.stop();
        root._devicesDirty = true;
        root.refresh();
      } else if (root._socket2Path !== "") {
        reconnectTimer.restart();
      }
    }
    onError: if (root._socket2Path !== "") reconnectTimer.restart()
    parser: SplitParser {
      onRead: line => root._handleHyprEvent(line)
    }
  }

  Timer {
    id: reconnectTimer
    interval: 1500
    onTriggered: if (root._socket2Path !== "") eventSocket.connected = true
  }

  Timer {
    id: refreshDebounce
    interval: 12
    onTriggered: root._runSnapshot()
  }

  // Periodic safety sync in case a monitor reserved area changes (e.g. sidebar expand/collapse).
  Timer {
    id: safetySync
    interval: 5000
    running: root._hyprSig !== ""
    repeat: true
    onTriggered: root._runSnapshot()
  }

  function _handleHyprEvent(line) {
    const sep = line.indexOf(">>");
    if (sep < 0) return;
    const eventName = line.slice(0, sep);
    const payload = line.slice(sep + 2);

    if (eventName === "activelayout") {
      const comma = payload.indexOf(",");
      const layoutName = comma >= 0 ? payload.slice(comma + 1) : payload;
      const idx = keyboardLayouts.indexOf(layoutName);
      if (idx >= 0) {
        keyboardLayoutIndex = idx;
        keyboardLayoutSwitched();
      } else if (layoutName) {
        keyboardLayouts = [layoutName];
        keyboardLayoutIndex = 0;
        keyboardLayoutSwitched();
      }
      _devicesDirty = true;
      refresh();
      return;
    }

    if (eventName === "openwindow") {
      const parts = payload.split(",");
      const rawAddr = (parts[0] || "").trim();
      const wsName = (parts[1] || "").trim();
      const cls = (parts[2] || "").trim();
      const title = parts.slice(3).join(",");
      const addr = _normalizeAddress(rawAddr);
      if (addr) {
        if (_isSystemDialogClass(cls)) {
          _systemDialogAddrs[addr] = true;
          _dialogEventSeq += 1;
          systemDialogOpen = true;
          systemDialogOpened(addr, cls, title);
        }
        windowOpened(addr, wsName, cls, title);
      }
      refresh();
      return;
    }

    if (eventName === "closewindow") {
      const addr = _normalizeAddress(payload);
      if (addr && _systemDialogAddrs[addr]) {
        delete _systemDialogAddrs[addr];
        _dialogEventSeq += 1;
        systemDialogOpen = Object.keys(_systemDialogAddrs).length > 0;
      }
      refresh();
      return;
    }

    switch (eventName) {
      case "monitoradded":
      case "monitoraddedv2":
      case "monitorremoved":
      case "configreloaded":
        _devicesDirty = true;
        refresh();
        break;
      case "workspace":
      case "workspacev2":
      case "focusedmon":
      case "focusedmonv2":
      case "activewindow":
      case "activewindowv2":
      case "movewindow":
      case "movewindowv2":
      case "createworkspace":
      case "createworkspacev2":
      case "destroyworkspace":
      case "destroyworkspacev2":
      case "moveworkspace":
      case "moveworkspacev2":
      case "renameworkspace":
      case "changefloatingmode":
      case "fullscreen":
      case "urgent":
      case "windowtitle":
      case "windowtitlev2":
        refresh();
        break;
    }
  }

  function _runSnapshot() {
    if (!_hyprSig) return;
    if (snapshotProc.running) {
      _refreshPending = true;
      return;
    }
    _refreshPending = false;
    _snapshotDialogSeq = _dialogEventSeq;
    _snapshotIncludesDevices = _devicesDirty;
    _devicesDirty = false;
    snapshotProc.command = [
      "hyprctl", "--batch",
      _snapshotIncludesDevices
          ? "j/monitors;j/workspaces;j/clients;j/activewindow;j/devices"
          : "j/monitors;j/workspaces;j/clients;j/activewindow"
    ];
    snapshotProc.running = true;
  }

  Process {
    id: snapshotProc
    stdout: StdioCollector {
      onStreamFinished: root._applySnapshot(this.text)
    }
    onExited: {
      if (root._refreshPending) {
        root._refreshPending = false;
        refreshDebounce.restart();
      }
    }
  }

  function _parseJsonPart(text, fallback) {
    if (!text) return fallback;
    try { return JSON.parse(text); } catch (e) { return fallback; }
  }

  function _applySnapshot(raw) {
    if (!raw || !raw.trim()) return;
    const parts = raw.split("\n\n\n");
    let monList, wsList, clientList, activeClient, devices = null;
    if (parts.length >= 4) {
      monList = _parseJsonPart(parts[0], null);
      wsList = _parseJsonPart(parts[1], null);
      clientList = _parseJsonPart(parts[2], null);
      const activeRaw = _parseJsonPart(parts[3], null);
      if (!Array.isArray(monList) || !Array.isArray(wsList) || !Array.isArray(clientList)) {
        console.warn("pond: bad hyprctl batch snapshot");
        if (_snapshotIncludesDevices) _devicesDirty = true;
        return;
      }
      activeClient = activeRaw && activeRaw.address ? activeRaw : null;
      if (parts.length >= 5)
        devices = _parseJsonPart(parts[4], null);
    } else {
      console.warn("pond: unexpected hyprctl batch part count:", parts.length);
      if (_snapshotIncludesDevices) _devicesDirty = true;
      return;
    }

    // Update monitors map
    const monMap = {};
    const activeWsByMon = {};
    let focusedMonName = "";
    for (const m of monList) {
      const transform = Number(m.transform || 0);
      const rotated = (transform % 2) === 1;
      const scale = Number(m.scale || 1) || 1;
      const physW = rotated ? Number(m.height || 0) : Number(m.width || 0);
      const physH = rotated ? Number(m.width || 0) : Number(m.height || 0);
      const logicalW = Math.round(physW / scale);
      const logicalH = Math.round(physH / scale);
      const res = Array.isArray(m.reserved) ? m.reserved : [0, 0, 0, 0];
      const activeWsId = m.activeWorkspace ? Number(m.activeWorkspace.id) : -1;
      monMap[m.name] = {
        id: m.id,
        name: m.name,
        x: Number(m.x || 0),
        y: Number(m.y || 0),
        width: logicalW,
        height: logicalH,
        scale: scale,
        transform: transform,
        reserved: [Number(res[0] || 0), Number(res[1] || 0), Number(res[2] || 0), Number(res[3] || 0)],
        activeWorkspaceId: activeWsId,
        focused: !!m.focused
      };
      activeWsByMon[m.name] = activeWsId;
      if (m.focused)
        focusedMonName = m.name;
    }
    monitors = monMap;

    // Update keyboard layouts from main keyboard when fetched
    if (devices) {
      const keyboards = Array.isArray(devices.keyboards) ? devices.keyboards : [];
      const mainKb = keyboards.find(kb => kb.main) || keyboards[0];
      if (mainKb) {
        const layoutCodes = String(mainKb.layout || "").split(",").map(s => s.trim()).filter(Boolean);
        const activeName = String(mainKb.active_keymap || "");
        if (layoutCodes.length > 1) {
          const activeIdx = Math.max(0, Number(mainKb.active_layout_index || 0));
          keyboardLayouts = layoutCodes;
          keyboardLayoutIndex = activeIdx;
        } else if (activeName) {
          keyboardLayouts = [activeName];
          keyboardLayoutIndex = 0;
        }
      }
    } else if (_snapshotIncludesDevices) {
      _devicesDirty = true;
    }

    // Map live windows (skip hidden/unmapped and special workspaces with id < 1)
    const activeAddr = activeClient ? String(activeClient.address) : "";
    const liveAddrs = {};
    const liveSystemDialogs = {};
    const wins = {};
    const wsActiveWin = {};
    const wsBestFocusRank = {};

    for (const c of clientList) {
      if (!c.mapped || c.hidden) continue;
      const addr = _normalizeAddress(c.address);
      if (!addr || addr === "0x0") continue;
      const cls = String(c.class || c.initialClass || "");
      if (_isSystemDialogClass(cls))
        liveSystemDialogs[addr] = true;
      const wsId = c.workspace ? Number(c.workspace.id) : -1;
      if (!(wsId > 0)) continue;
      const id = _idForAddress(addr);
      liveAddrs[addr] = true;
      const isFocused = addr === activeAddr;
      const at = Array.isArray(c.at) ? c.at : [0, 0];
      const sz = Array.isArray(c.size) ? c.size : [0, 0];
      const focusRank = c.focusHistoryID !== undefined ? Number(c.focusHistoryID) : 999999;

      wins[id] = {
        id: id,
        address: addr,
        pid: Number(c.pid || 0),
        workspaceId: wsId,
        output: String(c.monitor !== undefined ? _monitorNameForId(monList, c.monitor) : ""),
        isFocused: isFocused,
        isFloating: !!c.floating,
        isFullscreen: Boolean(c.fullscreen),
        isPinned: !!c.pinned,
        x: Number(at[0] || 0),
        y: Number(at[1] || 0),
        width: Number(sz[0] || 0),
        height: Number(sz[1] || 0),
        focusHistoryId: focusRank,
        layout: null,
        appId: cls,
        title: String(c.title || "")
      };

      if (isFocused || wsBestFocusRank[wsId] === undefined || focusRank < wsBestFocusRank[wsId]) {
        wsBestFocusRank[wsId] = isFocused ? -1 : focusRank;
        wsActiveWin[wsId] = id;
      }
    }

    if (_snapshotDialogSeq === _dialogEventSeq) {
      _systemDialogAddrs = liveSystemDialogs;
      systemDialogOpen = Object.keys(liveSystemDialogs).length > 0;
    }

    // Prune closed window address mappings and agent states
    for (const id in _windows) {
      const oldWin = _windows[id];
      if (!wins[id]) {
        delete _agents[oldWin.pid];
        delete _slotOrder[id];
      }
    }
    for (const addr in _addrToId) {
      if (!liveAddrs[addr]) {
        const oldId = _addrToId[addr];
        delete _addrToId[addr];
        delete _idToAddr[oldId];
      }
    }

    _windows = wins;
    activeWindow = activeAddr && _addrToId[activeAddr] !== undefined
        ? wins[_addrToId[activeAddr]] || null
        : null;
    windowsUpdated();

    // Build workspaces list (regular workspaces id >= 1) plus one synthetic
    // creation workspace per monitor when that monitor has no empty workspace.
    const usedIds = {};
    const occupied = {};
    for (const id in wins)
      occupied[wins[id].workspaceId] = true;

    const list = [];
    for (const w of wsList) {
      const wsId = Number(w.id);
      if (!(wsId > 0)) continue;
      usedIds[wsId] = true;
      const monName = String(w.monitor || "");
      const isActive = activeWsByMon[monName] === wsId;
      const isFocused = isActive && monName === focusedMonName;
      list.push({
        id: wsId,
        idx: Grid.order(wsId),
        name: String(w.name || wsId),
        output: monName,
        activeWindowId: wsActiveWin[wsId] !== undefined ? wsActiveWin[wsId] : null,
        isActive: isActive,
        isFocused: isFocused,
        isUrgent: false,
        hasWindows: !!occupied[wsId]
      });
    }

    // Put the launcher at the right edge of the active row.
    for (const m of monList) {
      const monName = m.name;
      const monWorkspaces = list.filter(w => w.output === monName);
      const hasEmpty = monWorkspaces.some(w => !w.hasWindows);
      if (!hasEmpty) {
        const active = monWorkspaces.find(w => w.isActive);
        if (!active) continue;
        const freeId = Grid.trailingCell(active, monWorkspaces, usedIds);
        if (!freeId) continue;
        usedIds[freeId] = true;
        list.push({
          id: freeId,
          idx: Grid.order(freeId),
          name: String(freeId),
          output: monName,
          activeWindowId: null,
          isActive: false,
          isFocused: false,
          isUrgent: false,
          hasWindows: false
        });
      }
    }

    list.sort((a, b) => {
      const outputOrder = a.output.localeCompare(b.output);
      return outputOrder !== 0 ? outputOrder : a.idx - b.idx;
    });
    const byId = {};
    for (let i = 0; i < list.length; i++) byId[list[i].id] = list[i];
    _workspacesById = byId;
    workspaces = list;

    // Mirror Pond's empty-workspace launcher behavior on explicit workspace switch
    const focusedWs = list.find(w => w.isFocused);
    if (_hasSnapshot && focusedWs && focusedWs.id !== _lastFocusedWorkspaceId) {
      if (!dragOrigin && !overviewOpen && !focusedWs.hasWindows) {
        _workspaceLauncherOpen = true;
        Quickshell.execDetached(["vicinae", "open"]);
      }
    }
    if (focusedWs)
      _lastFocusedWorkspaceId = focusedWs.id;
    _hasSnapshot = true;

    if (_workspaceLauncherOpen && (overviewOpen || (focusedWs && focusedWs.hasWindows))) {
      _workspaceLauncherOpen = false;
      Quickshell.execDetached(["vicinae", "close"]);
    }

    _recompute();
  }

  function _monitorNameForId(monList, monId) {
    for (const m of monList) {
      if (m.id === monId)
        return String(m.name || "");
    }
    return "";
  }

  property var _agents: ({})

  IpcHandler {
    target: "agents"
    function status(pid: int, state: string, time: real): void {
      const old = root._agents[pid] || {};
      if (old.time > time)
        return;
      root._agents[pid] = { state: state, time: time };
      root._recompute();
    }
  }

  IpcHandler {
    target: "screenshot"
    function receive(path: string): void {
      Screenshot.State.receive(path, Displays.sidebarFor(root.focusedOutputName), "", false);
    }
    function completed(path: string, original: string, copied: bool): void {
      Screenshot.State.receive(path, Displays.sidebarFor(root.focusedOutputName), original, copied);
    }
  }

  function _appInfo(appId) {
    if (_appInfoCache[appId])
      return _appInfoCache[appId];
    const lower = appId.toLowerCase();
    const entry = appId && (DesktopEntries.heuristicLookup(appId)
           || DesktopEntries.byId(appId)
           || DesktopEntries.byId(lower)
           || DesktopEntries.heuristicLookup(lower));
    const iconName = entry?.icon || lower;
    const info = {
      iconName: iconName,
      iconSource: entry && !Quickshell.hasThemeIcon(iconName) && _hicolorIcon(iconName)
          || Quickshell.iconPath(iconName, "application-x-executable")
    };
    if (entry)
      _appInfoCache[appId] = info;
    return info;
  }

  function _hicolorIcon(name) {
    if (!name || name.charAt(0) === "/")
      return "";
    if (_hicolorCache[name] !== undefined)
      return _hicolorCache[name];
    const dataHome = Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share";
    const dataDirs = (Quickshell.env("XDG_DATA_DIRS") || "/usr/local/share:/usr/share").split(":");
    for (const dir of [dataHome, ...dataDirs]) {
      for (const size of ["scalable", "512x512", "256x256", "128x128", "64x64", "48x48"]) {
        const path = dir + "/icons/hicolor/" + size + "/apps/" + name
            + (size === "scalable" ? ".svg" : ".png");
        if (Quickshell.iconPath(path, true)) {
          const url = "file://" + path;
          _hicolorCache[name] = url;
          return url;
        }
      }
    }
    _hicolorCache[name] = "";
    return "";
  }

  function _recompute() {
    if (dragOrigin) return;
    const occupied = {};
    for (const id in _windows)
      occupied[_windows[id].workspaceId] = true;

    let changed = false;
    const anno = new Array(workspaces.length);
    for (let i = 0; i < workspaces.length; i++) {
      const w = workspaces[i];
      const has = !!occupied[w.id];
      if (has !== w.hasWindows) {
        changed = true;
        anno[i] = Object.assign({}, w, { hasWindows: has });
      } else {
        anno[i] = w;
      }
    }
    const wsIdxMap = {};
    if (changed) {
      const byId = {};
      for (let i = 0; i < anno.length; i++) {
        byId[anno[i].id] = anno[i];
        wsIdxMap[anno[i].id] = anno[i].idx;
      }
      _workspacesById = byId;
      workspaces = anno;
    } else {
      for (let i = 0; i < anno.length; i++)
        wsIdxMap[anno[i].id] = anno[i].idx;
    }

    const list = [];
    for (const id in _windows)
      list.push(_windows[id]);
    list.sort((a, b) => {
      const wa = wsIdxMap[a.workspaceId] ?? 999;
      const wb = wsIdxMap[b.workspaceId] ?? 999;
      if (wa !== wb) return wa - wb;
      const sa = _slotOrder[a.id];
      const sb = _slotOrder[b.id];
      if (sa !== undefined && sb !== undefined && sa !== sb) return sa - sb;
      // Group visually left-to-right by zone column, keeping stacked windows stable by id.
      const colA = Math.round(a.x / 80);
      const colB = Math.round(b.x / 80);
      if (colA !== colB) return colA - colB;
      const rowA = Math.round(a.y / 80);
      const rowB = Math.round(b.y / 80);
      if (rowA !== rowB) return rowA - rowB;
      return a.id - b.id;
    });

    const windowsByWorkspace = {};
    for (let i = 0; i < list.length; i++) {
      const w = list[i];
      let bucket = windowsByWorkspace[w.workspaceId];
      if (!bucket) windowsByWorkspace[w.workspaceId] = bucket = [];
      bucket.push(w);
    }

    const byOutput = {};
    const outputHasWindows = {};
    for (let i = 0; i < anno.length; i++) {
      const ws = anno[i];
      const outputName = ws.output || "";
      let bucket = byOutput[outputName];
      if (!bucket) byOutput[outputName] = bucket = [];
      bucket.push(ws);
      if (ws.hasWindows) outputHasWindows[outputName] = true;
    }

    const included = {};
    const creationRows = {};
    for (const outputName in byOutput) {
      const outputWorkspaces = byOutput[outputName];
      let anchorIndex = -Infinity;
      let selectedEmpty = null;
      for (const ws of outputWorkspaces) {
        if (ws.hasWindows || ws.isActive || ws.isFocused)
          anchorIndex = Math.max(anchorIndex, ws.idx);
        if (ws.hasWindows || ws.isActive || ws.isFocused)
          included[ws.id] = true;
        if (!ws.hasWindows && (ws.isActive || ws.isFocused)
            && (!selectedEmpty || ws.isFocused))
          selectedEmpty = ws;
      }

      let creationWorkspace = selectedEmpty;
      if (!creationWorkspace) {
        for (const ws of outputWorkspaces) {
          if (!ws.hasWindows && ws.idx > anchorIndex
              && (!creationWorkspace || ws.idx < creationWorkspace.idx))
            creationWorkspace = ws;
        }
      }
      if (!creationWorkspace) {
        for (const ws of outputWorkspaces) {
          if (!ws.hasWindows && !included[ws.id]) {
            creationWorkspace = ws;
            break;
          }
        }
      }
      if (creationWorkspace) {
        included[creationWorkspace.id] = true;
        creationRows[creationWorkspace.id] = true;
      }
    }

    const rows = [];
    const rowOrdinals = {};
    const workspaceNumbers = {};
    const nextWsWindows = {};
    const nextWsJson = {};
    let wsWindowsChanged = false;
    for (let i = 0; i < anno.length; i++) {
      const ws = anno[i];
      if (!included[ws.id])
        continue;

      const wsWindows = windowsByWorkspace[ws.id] || [];
      const windowRecords = new Array(wsWindows.length);

      for (let wi = 0; wi < wsWindows.length; wi++) {
        const w = wsWindows[wi];
        const info = _appInfo(w.appId);
        const agent = _agents[w.pid];
        const dotState = !agent?.state ? "" : agent.state === "blocked" ? "attention"
            : agent.state === "working" || agent.state === "unread" ? agent.state : "read";
        windowRecords[wi] = {
          winId: w.id,
          iconName: info.iconName,
          iconSource: dotState ? "" : info.iconSource,
          dotState: dotState,
          loaderVariant: w.id % 4 + 1
        };
      }

      const json = JSON.stringify(windowRecords);
      nextWsJson[ws.id] = json;
      if (_workspaceJsonById[ws.id] === json && workspaceWindows[ws.id] !== undefined) {
        nextWsWindows[ws.id] = workspaceWindows[ws.id];
      } else {
        nextWsWindows[ws.id] = windowRecords;
        wsWindowsChanged = true;
      }

      const outputName = ws.output || "";
      const rowOrdinal = rowOrdinals[outputName] || 0;
      rowOrdinals[outputName] = rowOrdinal + 1;
      const creationRow = !!creationRows[ws.id];
      const numberedRow = !creationRow || ws.isActive || ws.isFocused;
      let workspaceNumber = 0;
      if (numberedRow) {
        workspaceNumber = (workspaceNumbers[outputName] || 0) + 1;
        workspaceNumbers[outputName] = workspaceNumber;
      }

      rows.push({
        workspaceId: ws.id,
        outputName: outputName,
        isActive: !!ws.isActive,
        isCreationRow: creationRow,
        outputHasWindows: !!outputHasWindows[outputName],
        activeWindowId: ws.activeWindowId ?? -1,
        windowsJson: json,
        sidebarRowOrdinal: rowOrdinal,
        sidebarWorkspaceNumber: workspaceNumber
      });
    }

    if (!wsWindowsChanged) {
      for (const id in workspaceWindows) {
        if (nextWsWindows[id] === undefined) {
          wsWindowsChanged = true;
          break;
        }
      }
    }
    _workspaceJsonById = nextWsJson;
    if (wsWindowsChanged)
      workspaceWindows = nextWsWindows;

    _syncModel(workspaceRows, rows, "workspaceId", [
      "workspaceId", "outputName", "isActive", "isCreationRow",
      "outputHasWindows", "activeWindowId", "windowsJson",
      "sidebarRowOrdinal", "sidebarWorkspaceNumber"
    ]);
  }

  function _syncModel(model, desired, identityKey, keys) {
    const keyList = keys || (desired.length ? Object.keys(desired[0]) : []);
    for (let i = 0; i < desired.length; i++) {
      const d = desired[i];
      let j = -1;
      if (i < model.count && model.get(i)[identityKey] === d[identityKey]) {
        j = i;
      } else {
        for (let s = i + 1; s < model.count; s++) {
          if (model.get(s)[identityKey] === d[identityKey]) { j = s; break; }
        }
      }
      if (j === -1) {
        model.insert(i, d);
        continue;
      }
      if (j !== i)
        model.move(j, i, 1);
      const cur = model.get(i);
      for (let k = 0; k < keyList.length; k++) {
        const key = keyList[k];
        if (cur[key] !== d[key])
          model.setProperty(i, key, d[key]);
      }
    }
    while (model.count > desired.length)
      model.remove(model.count - 1);
  }
}
