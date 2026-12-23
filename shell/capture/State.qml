pragma Singleton
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import ".." as Shell

Singleton {
  id: root

  property bool barVisible: false
  property string targetOutputName: ""
  property bool annotate: false
  property bool autoCopy: true
  property int selectedIndex: 0

  property bool recording: false
  property bool pillAutoHide: true
  property string outputFile: ""
  property int elapsedSeconds: 0

  property string _pendingAction: ""

  readonly property string formattedTime: {
    const total = Math.max(0, elapsedSeconds);
    const hrs = Math.floor(total / 3600);
    const mins = Math.floor((total % 3600) / 60);
    const secs = total % 60;
    const mm = String(mins).padStart(2, "0");
    const ss = String(secs).padStart(2, "0");
    return hrs > 0 ? `${hrs}:${mm}:${ss}` : `${mm}:${ss}`;
  }

  function openBar() {
    targetOutputName = Shell.NiriMsg.focusedOutputName || Shell.Displays.primary || "";
    selectedIndex = 0;
    barVisible = true;
  }

  function closeBar() {
    barVisible = false;
  }

  function toggleBar() {
    if (barVisible) closeBar();
    else openBar();
  }

  function savePreferences() {
    configFile.setText(JSON.stringify({ annotate, autoCopy }, null, 2) + "\n");
  }

  function toggleAnnotate() {
    annotate = !annotate;
    savePreferences();
  }

  function toggleAutoCopy() {
    autoCopy = !autoCopy;
    savePreferences();
  }

  function launch(action) {
    barVisible = false;
    _pendingAction = String(action || "");
    launchTimer.restart();
  }

  function _runPending() {
    const action = _pendingAction;
    _pendingAction = "";
    if (!action) return;

    const cfg = "\"${XDG_CONFIG_HOME:-$HOME/.config}/hypr";
    let cmd = "";
    switch (action) {
      case "region":
        cmd = `${cfg}/screenshot.sh\" ${annotate ? "annotate-region" : "region"}`;
        break;
      case "screen":
        cmd = `${cfg}/screenshot.sh\" ${annotate ? "annotate-screen" : "screen"}`;
        break;
      case "record-region":
        cmd = `${cfg}/screenrecord.sh\" toggle-region`;
        break;
      case "record-screen":
        cmd = `${cfg}/screenrecord.sh\" toggle-screen`;
        break;
      case "color":
        cmd = `${cfg}/screenshot.sh\" color`;
        break;
      case "stop":
        cmd = `${cfg}/screenrecord.sh\" stop`;
        break;
      default:
        return;
    }
    Quickshell.execDetached(["sh", "-c", cmd]);
  }

  function setRecording(active, path, autoHide) {
    const next = !!active;
    if (next && !recording)
      elapsedSeconds = 0;
    recording = next;
    pillAutoHide = (autoHide === undefined) ? true : !!autoHide;
    outputFile = next ? String(path || "") : "";
    if (!next)
      elapsedSeconds = 0;
  }

  function stop() {
    Quickshell.execDetached([
      "sh", "-c",
      "\"${XDG_CONFIG_HOME:-$HOME/.config}/hypr/screenrecord.sh\" stop"
    ]);
  }

  // Wait briefly so CaptureBar disappears cleanly before grim/slurp runs.
  Timer {
    id: launchTimer
    interval: 120
    repeat: false
    onTriggered: root._runPending()
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.recording
    onTriggered: root.elapsedSeconds += 1
  }

  FileView {
    id: configFile
    path: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/pond-interface/capture.json"
    atomicWrites: true
    blockWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        const parsed = JSON.parse(text());
        if (typeof parsed.annotate === "boolean")
          root.annotate = parsed.annotate;
        if (typeof parsed.autoCopy === "boolean")
          root.autoCopy = parsed.autoCopy;
      } catch (e) {
        console.warn("pond capture: invalid capture.json:", e);
      }
    }
  }

  IpcHandler {
    target: "capture"
    function toggle(): void { root.toggleBar(); }
    function open(): void { root.openBar(); }
    function close(): void { root.closeBar(); }
    function setRecording(active: bool, path: string, autoHide: bool): void {
      root.setRecording(active, path, autoHide);
    }
    function stop(): void {
      root.stop();
    }
  }
}
