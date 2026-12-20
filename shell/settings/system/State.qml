pragma Singleton
import QtQuick
import ".." as Settings
import Quickshell
import Quickshell.Io

Singleton {
  id: root
  readonly property string helper: decodeURIComponent(Qt.resolvedUrl("control.py").toString().replace(/^file:\/\//, ""))
  property var languages: []
  property var timezones: []
  property var selectedLanguages: []
  property var languageNames: []
  property string timezone: ""
  property string timezoneLabel: ""
  readonly property string timezoneCity: timezone.split("/").pop().replace(/_/g, " ")
  property string error: ""
  property var pointers: ({
    mouse: {speed: 0.5, scroll: 1, acceleration: true, natural: false},
    touchpad: {speed: 0.5, scroll: 1, acceleration: true, natural: true}
  })
  property string pointerDevice: "touchpad"
  property var zoom: null
  property bool continuousZoom: false
  readonly property bool busy: action.running
  readonly property bool active: Settings.State.opened && ["system", "mouse", "zoom", "keyboard", "time", "timezone"].indexOf(Settings.State.page) >= 0
  readonly property bool zoomActive: active && Settings.State.supportsZoom && Settings.State.page === "zoom"
  onActiveChanged: if (active) { error = ""; query.running = true; }
  onZoomActiveChanged: if (zoomActive) zoomPlugin.running = true
  Process {
    id: query
    command: ["python3", root.helper, "load"]
    stdout: StdioCollector { onStreamFinished: root.accept(text) }
  }
  Process {
    id: zoomPlugin
    command: ["hyprctl", "-j", "plugin", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const plugins = JSON.parse(text);
          root.continuousZoom = Array.isArray(plugins) && plugins.some(plugin => plugin.name === "macos-zoom");
        } catch (e) { root.continuousZoom = false; }
      }
    }
    onExited: code => { if (code !== 0) root.continuousZoom = false; }
  }
  Process {
    id: action
    stdout: StdioCollector { onStreamFinished: root.accept(text) }
  }
  Timer {
    id: mouseCommit
    interval: 300
    onTriggered: if (root.busy) restart(); else root.apply(["mouse", JSON.stringify(root.pointers)])
  }
  function accept(text) {
    try {
      const result = JSON.parse(text);
      if (result.error) { error = result.error; return; }
      if (result.languages) languages = result.languages;
      if (result.timezones) timezones = result.timezones;
      if (result.timezone !== undefined) {
        if (timezone && timezone !== result.timezone) Date.timeZoneUpdated();
        selectedLanguages = result.selectedLanguages;
        languageNames = result.languageNames;
        timezone = result.timezone;
        timezoneLabel = result.timezoneLabel;
        if (!mouseCommit.running) pointers = result.pointers;
        pointerDevice = result.pointerDevice;
      }
      if ("zoom" in result) zoom = result.zoom;
      error = "";
    } catch (e) { error = "Could not read system settings"; }
  }
  function apply(args) {
    if (busy) return;
    error = "";
    action.command = ["python3", root.helper].concat(args);
    action.running = true;
  }
  function toggleLanguage(id) { apply(["keyboard", id]); }
  function setZoom(key, value) { apply(["zoom", key, JSON.stringify(value)]); }
  function setTimezone(id) { if (id !== timezone) apply(["timezone", id]); }
  function setPointer(device, key, value) {
    pointers = Object.assign({}, pointers, {[device]: Object.assign({}, pointers[device], {[key]: value})});
    mouseCommit.restart();
  }
}
