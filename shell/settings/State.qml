pragma Singleton

import QtQuick
import "." as Settings
import "../bluetooth" as Bluetooth
import ".." as Shell
import Quickshell

Singleton {
  id: root

  property bool opened: false
  property string page: ""
  property var pageHistory: []
  property string outputName: ""
  signal opening
  property string pendingSessionAction: ""

  readonly property var sessionButtons: [
    {
      slot: 4, y: 0, action: "lock", name: "Lock screen",
      source: Qt.resolvedUrl("../assets/lock.svg"),
      iconWidth: 32, iconHeight: 32,
      hover: "#FFE51D", control: "#632B0F", labelWidth: 170,
      dot: false
    },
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
  readonly property bool supportsZoom: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
  readonly property var pages: [
    "appearance", "wallpaper", "information", "manual", "updates", "display", "arrange", "system", "mouse", "keybinds", "password", "lock", "keyboard", "time", "timezone"
  ].concat(supportsZoom ? ["zoom"] : [])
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
    pageHistory = [];
    page = initialPage;
    opening();
    opened = true;
  }

  function close() {
    opened = false;
  }

  function openPage(name) {
    if (pages.indexOf(name) < 0) return;
    pageHistory = pageHistory.concat(page);
    page = name;
  }

  function back() {
    if (!pageHistory.length) { close(); return; }
    page = pageHistory[pageHistory.length - 1];
    pageHistory = pageHistory.slice(0, -1);
  }

  function toggle(requestedOutputName) {
    const targetOutput = requestedOutputName || focusedOutputName();
    if (opened && outputName === targetOutput)
      close();
    else
      open(targetOutput);
  }

  function requestSessionAction(action) {
    if (!sessionButtons.some(button => button.action === action))
      return;
    pendingSessionAction = action;
    opened = false;
    sessionActionDelay.restart();
  }

  function openBluetooth() {
    const targetOutput = outputName || focusedOutputName();
    close();
    Bluetooth.State.requestPanel("open", targetOutput);
  }

  function focusedOutputName() {
    if (Shell.NiriMsg.focusedOutputName !== "")
      return Shell.NiriMsg.focusedOutputName;
    return Quickshell.screens.length ? Quickshell.screens[0].name : "";
  }
}
