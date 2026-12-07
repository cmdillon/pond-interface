pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  property bool recording: false
  property string outputFile: ""
  property int elapsedSeconds: 0

  readonly property string formattedTime: {
    const total = Math.max(0, elapsedSeconds);
    const hrs = Math.floor(total / 3600);
    const mins = Math.floor((total % 3600) / 60);
    const secs = total % 60;
    const mm = String(mins).padStart(2, "0");
    const ss = String(secs).padStart(2, "0");
    return hrs > 0 ? `${hrs}:${mm}:${ss}` : `${mm}:${ss}`;
  }

  function setRecording(active, path) {
    const next = !!active;
    if (next && !recording)
      elapsedSeconds = 0;
    recording = next;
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

  Timer {
    interval: 1000
    repeat: true
    running: root.recording
    onTriggered: root.elapsedSeconds += 1
  }

  IpcHandler {
    target: "capture"
    function setRecording(active: bool, path: string): void {
      root.setRecording(active, path);
    }
    function stop(): void {
      root.stop();
    }
  }
}
