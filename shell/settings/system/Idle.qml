pragma Singleton
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

Singleton {
  id: root
  // Keep auto-sleep off by default; suspend/resume can freeze on some NVIDIA laptops.
  readonly property var defaults: ({
    pluggedIn: {lock: 600, display: 900, sleep: 0},
    battery: {lock: 300, display: 600, sleep: 0}
  })
  readonly property var choices: [0, 60, 120, 180, 300, 600, 900, 1200, 1500, 1800, 2700, 3600, 7200, 10800, 14400, 18000]
  readonly property var options: choices.map(seconds => ({label: label(seconds), value: String(seconds)}))
  property var timeouts: ({
    pluggedIn: Object.assign({}, defaults.pluggedIn),
    battery: Object.assign({}, defaults.battery)
  })
  readonly property string source: UPower.onBattery ? "battery" : "pluggedIn"
  // Session-only override. A wall-clock deadline also accounts for time asleep.
  property int durationMinutes: 0
  property double deadline: 0
  property double now: 0
  readonly property bool keepAwake: durationMinutes !== 0
  readonly property bool timed: durationMinutes > 0
  readonly property int minutesLeft: timed ? Math.ceil(Math.max(0, deadline - now) / 60000) : 0
  readonly property real progress: timed ? Math.max(0, Math.min(1, (deadline - now) / (durationMinutes * 60000))) : 0
  readonly property string statusText: !timed ? (keepAwake ? "Until turned off" : "Off")
      : (minutesLeft >= 60 ? Math.floor(minutesLeft / 60) + " hr " : "")
        + (minutesLeft % 60 ? minutesLeft % 60 + " min " : "") + "left"
  readonly property var current: timeouts[source]
  readonly property var effective: keepAwake ? {lock: 0, display: 0, sleep: 0} : current
  readonly property string summary: {
    if (keepAwake) return "Keep Awake";
    const active = [current.lock, current.display, current.sleep].filter(s => s > 0);
    return active.length ? label(Math.min(...active)) : "Never";
  }

  Process {
    running: root.keepAwake
    command: ["systemd-inhibit", "--what=idle:sleep", "--who=Pond", "--why=Keep Awake", "--mode=block", "sleep", "infinity"]
  }

  function toggleKeepAwake() {
    setKeepAwake(keepAwake ? 0 : -1);
  }

  function extendKeepAwake() {
    if (!timed) return;
    deadline += 15 * 60000;
    durationMinutes += 15;
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.timed
    onTriggered: {
      root.now = Date.now();
      if (root.now >= root.deadline) root.setKeepAwake(0, true);
    }
  }

  function setKeepAwake(minutes, expired = false) {
    const wasAwake = keepAwake;
    now = Date.now();
    deadline = minutes > 0 ? now + minutes * 60000 : 0;
    durationMinutes = minutes;
    if (wasAwake === keepAwake) return;
    Quickshell.execDetached([
      "pw-play", "--media-role", "Notification", "--volume", expired ? "0.5" : "0.8",
      Quickshell.shellDir + "/assets/keep-awake-" + (keepAwake ? "on" : "off") + ".oga"
    ]);
  }

  function label(seconds) {
    if (!seconds) return "Never";
    const hours = seconds >= 3600;
    const count = Math.round(seconds / (hours ? 3600 : 60));
    return count + (hours ? " hour" : " min") + (count === 1 ? "" : "s");
  }
  function set(power, key, seconds) {
    timeouts = Object.assign({}, timeouts, {[power]: Object.assign({}, timeouts[power], {[key]: seconds})});
    file.setText(JSON.stringify(timeouts) + "\n");
  }

  FileView {
    id: file
    path: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/pond-interface/idle.json"
    atomicWrites: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        const saved = JSON.parse(text());
        root.timeouts = {
          pluggedIn: Object.assign({}, root.defaults.pluggedIn, saved.pluggedIn),
          battery: Object.assign({}, root.defaults.battery, saved.battery)
        };
      } catch (e) { console.warn("Idle timeouts:", e); }
    }
  }
}
