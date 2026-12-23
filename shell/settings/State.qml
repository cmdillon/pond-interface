pragma Singleton

import QtCore
import QtQuick
import "." as Settings
import ".." as Shell
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  property bool opened: false
  onOpenedChanged: {
    if (!opened) path = [];
    else if (!mouseExtension) smoothScrollFile.reload(); // Pick up a new installation.
  }
  // Each entry also carries the parameters needed by its page.
  property var path: []
  readonly property string page: path.length ? path[path.length - 1].name : ""
  // A disabled or unavailable extension contributes no menu entries or IPC routes.
  Loader {
    id: network
    active: Quickshell.env("POND_NETWORK_SETTINGS") !== "0"
    source: "network/Extension.qml"
  }
  readonly property var networkExtension: network.item
  // Pond Smooth Scroll adds its pages below Mouse sensitivity and supplies the row that opens them.
  Loader { id: smoothScroll }
  FileView {
    id: smoothScrollFile
    path: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/quickshell/pond-smooth-scroll/Extension.qml"
    preload: true
    printErrors: false
    onLoaded: if (!smoothScroll.item) smoothScroll.source = path
  }
  readonly property var mouseExtension: smoothScroll.item
  readonly property bool supportsZoom: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
  readonly property var parents: Object.assign({}, networkExtension?.parents, mouseExtension?.parents, supportsZoom ? {zoom: "system"} : {}, {
    appearance: "", bluetooth: "", nearbyBluetooth: "bluetooth", information: "", system: "",
    wallpaper: "appearance", display: "appearance", arrange: "display",
    manual: "information", updates: "information",
    mouse: "system", keybinds: "system", password: "system",
    security: "system", fingerprints: "security", enroll: "fingerprints",
    lock: "system", keyboard: "system", time: "system", timezone: "time"
  })
  property string outputName: ""
  signal opening
  property string pendingSessionAction: ""

  readonly property var lockAction: ({
    action: "lock", name: "Lock screen", source: Qt.resolvedUrl("../assets/lock.svg")
  })
  readonly property var userActions: [
    lockAction,
    {action: "logout", name: "Log out", source: Qt.resolvedUrl("../assets/settings/logout.svg")}
  ]
  // The sidebar Power panel keeps its direct Lock screen action.
  readonly property var sessionButtons: [lockAction].concat(powerActions)
  readonly property var powerActions: [
    {
      slot: 5, y: 137, action: "suspend", name: "Sleep",
      source: Qt.resolvedUrl("../assets/settings/sleep.svg"),
      iconWidth: 32, iconHeight: 32,
      hover: "#E99FFF", control: "#681D4F", labelWidth: 74,
      dot: false
    },
    {
      slot: 6, y: 274, action: "reboot", name: "Restart",
      updatingName: "Restart after update", pendingName: "Restarting after update",
      source: Qt.resolvedUrl("../assets/settings/restart.svg"),
      iconWidth: 32, iconHeight: 32,
      hover: "#CEF058", control: "#1B322D", labelWidth: 99,
      dot: false
    },
    {
      slot: 7, y: 411, action: "shutdown", name: "Power off",
      updatingName: "Shutdown after update", pendingName: "Shutting down after update",
      source: Qt.resolvedUrl("../assets/settings/power.svg"),
      iconWidth: 32, iconHeight: 32,
      hover: "#FE6146", control: "#632B0F", labelWidth: 127,
      dot: true
    }
  ]
  // Only pages that need no parameters can be opened via IPC.
  readonly property var pages: Object.keys(parents)
  signal toast(string text)

  Timer {
    id: sessionActionDelay
    interval: Settings.Style.closeDuration
    onTriggered: {
      const action = root.pendingSessionAction;
      root.pendingSessionAction = "";
      if (action === "")
        return;
      Quickshell.execDetached([
        "python3", Quickshell.shellDir + "/settings/session.py", action
      ]);
    }
  }

  function open(requestedOutputName, initialPage = "") {
    sessionActionDelay.stop();
    pendingSessionAction = "";
    outputName = requestedOutputName || focusedOutputName();
    // Direct launches (including IPC) get the same Back path as the menu.
    const entries = [];
    for (let name = initialPage; name && pages.includes(name); name = parents[name])
      entries.unshift({name: name, properties: {}});
    path = entries;
    opening();
    opened = true;
  }

  function close() {
    opened = false;
  }

  function openPage(name, properties = {}) {
    if (!opened || name === page) return;
    if (!pages.includes(name) && name !== "bluetoothDevice" && !Object.keys(networkExtension?.pages ?? {}).includes(name)) return;
    path = path.concat({name: name, properties: properties});
  }

  function back(levels = 1) {
    if (!path.length) { close(); return; }
    path = path.slice(0, -levels);
  }

  function toggle(requestedOutputName) {
    const targetOutput = requestedOutputName || focusedOutputName();
    if (opened && outputName === targetOutput)
      close();
    else
      open(targetOutput);
  }

  function requestSessionAction(action) {
    if (!userActions.concat(powerActions).some(button => button.action === action))
      return;
    pendingSessionAction = action;
    opened = false;
    sessionActionDelay.restart();
  }

  function focusedOutputName() {
    if (Shell.NiriMsg.focusedOutputName !== "")
      return Shell.NiriMsg.focusedOutputName;
    return Quickshell.screens.length ? Quickshell.screens[0].name : "";
  }
}
