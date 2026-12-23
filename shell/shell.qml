//@ pragma Env QSG_RENDER_LOOP = threaded
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "battery" as Battery
import "bluetooth" as Bluetooth
import "calendar" as Calendar
import "settings" as Settings
import "settings/appearance" as Appearance
import "settings/system" as System
import "notifications" as Notifications
import "polkit" as Polkit
import "tray" as Tray
import "updates" as Updates
import "zones" as Zones
import "overview" as Overview
import "capture" as Capture
import Pond.Wallpaper as Wallpaper
import Pond.System

ShellRoot {
  id: root
  property bool expanded: false
  property bool sidebarPinned: false
  property bool sidebarEdgeReveal: true

  function saveSidebarConfig() {
    sidebarConfigFile.setText(JSON.stringify({
      pinned: sidebarPinned,
      expanded: expanded,
      edgeReveal: sidebarEdgeReveal,
      showBluetooth: Bluetooth.State.showInSidebar,
      showTray: Tray.State.showInSidebar,
      hiddenTray: Tray.State.hidden
    }, null, 2) + "\n");
  }

  function applySidebarConfig(raw) {
    if (!raw || !raw.trim()) return;
    try {
      const parsed = JSON.parse(raw);
      if (!parsed || typeof parsed !== "object") return;
      if (typeof parsed.pinned === "boolean")
        root.sidebarPinned = parsed.pinned;
      if (typeof parsed.expanded === "boolean")
        root.expanded = parsed.expanded;
      if (typeof parsed.edgeReveal === "boolean")
        root.sidebarEdgeReveal = parsed.edgeReveal;
      Bluetooth.State.showInSidebar = parsed.showBluetooth === true;
      Tray.State.load(parsed);
    } catch (e) {
      console.warn("pond sidebar: invalid sidebar.json:", e);
    }
  }

  Connections {
    target: Bluetooth.State
    function onSidebarVisibilityRequested(visible) {
      Bluetooth.State.showInSidebar = visible;
      root.saveSidebarConfig();
    }
  }

  Connections {
    target: Tray.State
    function onSaveRequested() { root.saveSidebarConfig(); }
  }

  function setSidebarPinned(pinned) {
    const next = !!pinned;
    if (sidebarPinned === next) return;
    sidebarPinned = next;
    saveSidebarConfig();
  }

  function setSidebarExpanded(nextExpanded) {
    const next = !!nextExpanded;
    if (expanded === next) return;
    expanded = next;
    saveSidebarConfig();
  }

  function setEdgeReveal(enabled) {
    const next = !!enabled;
    if (sidebarEdgeReveal === next) return;
    sidebarEdgeReveal = next;
    saveSidebarConfig();
  }

  FileView {
    id: sidebarConfigFile
    path: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/pond-interface/sidebar.json"
    blockLoading: true
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applySidebarConfig(text())
  }

  Component.onCompleted: applySidebarConfig(sidebarConfigFile.text())

  Shortcuts {}

  Logind {
    id: logind
    sleepInhibited: true
    onPreparingForSleepChanged: {
      if (preparingForSleep)
        sleepLock.running = true;
      else
        sleepInhibited = true;
    }
    onLockRequested: Quickshell.execDetached(["python3", Quickshell.shellDir + "/settings/session.py", "lock"])
  }

  Variants {
    readonly property var commands: ({
      lock: ["python3", Quickshell.shellDir + "/settings/session.py", "lock"],
      sleep: ["python3", Quickshell.shellDir + "/settings/session.py", "suspend"]
    })
    model: Object.keys(commands).filter(key => System.Idle.effective[key] > 0)
        .map(key => ({timeout: System.Idle.effective[key], command: commands[key]}))
    delegate: IdleMonitor {
      required property var modelData
      timeout: modelData.timeout
      onIsIdleChanged: if (isIdle) Quickshell.execDetached(modelData.command)
    }
  }

  IdleFade {}
  Zones.Overlay {}
  Overview.Overlay {}
  Capture.CaptureBar {}
  Capture.RecordingPill {}

  Process {
    id: sleepLock
    command: ["sh", "-c", "python3 \"$0\" lock; for _ in $(seq 40); do qs -p /usr/share/pond-interface/lockscreen ipc call lockscreen isSecure 2>/dev/null | grep -qx true && exit; sleep 0.1; done", Quickshell.shellDir + "/settings/session.py"]
    onExited: if (logind.preparingForSleep) logind.sleepInhibited = false
  }

  FileView {
    path: Quickshell.screens.length
        ? (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/pond-interface/manual-shown"
        : ""
    printErrors: false
    onLoadFailed: error => {
      if (error !== FileViewError.FileNotFound) return;
      Settings.State.open("", "manual");
      Qt.callLater(() => setText("shown\n"));
    }
  }

  IpcHandler {
    target: "sidebar"
    function toggle() { root.setSidebarPinned(!root.sidebarPinned); }
    function show() { root.setSidebarPinned(true); }
    function hide() { root.setSidebarPinned(false); }
    function toggleExpanded() { root.setSidebarExpanded(!root.expanded); }
    function toggleEdgeReveal() { root.setEdgeReveal(!root.sidebarEdgeReveal); }
    function setEdgeReveal(enabled: bool) { root.setEdgeReveal(enabled); }
  }

  IpcHandler {
    target: "manual"
    function open() { Settings.State.open("", "manual"); }
  }

  signal powerRequested(string command)
  IpcHandler {
    target: "power"
    function open() { root.powerRequested("open"); }
    function toggle() { root.powerRequested("toggle"); }
    function close() { root.powerRequested("close"); }
  }

  IpcHandler {
    target: "settings"
    function toggle() { Settings.State.toggle(); }
    function open(page: string) {
      if (page && Settings.State.pages.indexOf(page) < 0) return;
      Settings.State.open("", page);
    }
    function close() { Settings.State.close(); }
  }

  DesktopMenu { id: desktopMenu }

  Variants {
    model: Quickshell.screens
    delegate: Scope {
      required property var modelData
      Wallpaper.Window {
        id: wallpaper
        screen: modelData
        custom: Appearance.State.wallpaperMode === "custom"
        dimmed: Theme.translucent
        imageSource: Appearance.State.wallpaperUrl

        IdleInhibitor {
          window: wallpaper
          enabled: System.Idle.keepAwake
        }

        // The shared wallpaper window normally has an empty input region.
        mask: Region { item: desktopPointer }
        MouseArea {
          id: desktopPointer
          anchors.fill: parent
          acceptedButtons: Qt.RightButton
          onClicked: mouse => desktopMenu.open(modelData, mouse.x, mouse.y)
        }
      }
      Updates.DesktopBadge { menuScreen: modelData }
      Settings.Window { menuScreen: modelData }
      Polkit.Window { menuScreen: modelData }
    }
  }

  Variants {
    model: Quickshell.screens.filter(screen => Displays.hasSidebar(screen.name))
    delegate: Scope {
      required property var modelData
      Sidebar {
        id: sidebar
        screen: modelData
        expanded: root.expanded
        pinned: root.sidebarPinned
        edgeReveal: root.sidebarEdgeReveal
        onToggleRequested: root.setSidebarExpanded(!root.expanded)
      }
      Connections {
        target: root
        function onPowerRequested(command) { sidebar.requestPower(command); }
      }
      Notifications.ToastWindow { id: toast; bar: sidebar }
      Notifications.CenterWindow { bar: sidebar }
      Calendar.Window { bar: sidebar }
      Battery.Window { bar: sidebar }
      Battery.Notification { bar: sidebar; above: toast }
      PanelDismissWindow { bar: sidebar }
    }
  }
}
