pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  // Keep only paths, newest first. Full-resolution data is needed only on drag.
  property var paths: []
  readonly property int count: paths.length
  property string peekOutput: ""
  property string copiedPath: ""
  property bool dragging: false
  readonly property string script: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config")
      + "/hypr/screenshot.sh"
  signal editing()

  FileView {
    id: history
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
        + "/pond-interface/screenshots.json"
    blockLoading: true
    // A dismissal immediately after a capture must be the last write on disk.
    blockWrites: true
    atomicWrites: true
    printErrors: false
    onSaveFailed: error => console.warn("Saving screenshot history:", error)
  }

  Component.onCompleted: {
    try {
      const saved = JSON.parse(history.text() || "[]");
      if (Array.isArray(saved))
        paths = saved.filter(path => typeof path === "string" && path.startsWith("/") && path.endsWith(".png"));
    } catch (e) {
      console.warn("Loading screenshot history:", e);
    }
  }

  function update(next) {
    paths = next;
    history.setText(JSON.stringify(next) + "\n");
    if (!count) peekOutput = "";
    if (!paths.includes(copiedPath)) copiedPath = "";
  }

  function receive(path, output, original, copied) {
    if (!path || !path.startsWith("/") || !path.endsWith(".png")) return;
    if (original) {
      // Finishing an edit must not resurrect an entry cleared while Satty was open.
      if (!paths.includes(original)) return;
      update(paths.map(item => item === original ? path : item));
    } else {
      update([path, ...paths.filter(item => item !== path)]);
    }
    if (copied) showCopied(path);
    if (path === paths[0]) {
      peekOutput = output;
      peekTimer.restart();
    }
  }

  function dismiss(path) {
    update(paths.filter(item => item !== path));
  }

  function clear() {
    update([]);
  }

  function edit(path) {
    peekOutput = "";
    editing();
    Quickshell.execDetached([script, "edit", path]);
  }

  function copy(path) {
    if (!path || copier.running) return;
    copier.filePath = path;
    copier.running = true;
  }

  function showCopied(path) {
    copiedPath = path;
    copyTag.restart();
  }

  Process {
    id: copier
    property string filePath
    command: [root.script, "copy", filePath]
    onExited: code => {
      if (code === 0 && root.paths.includes(filePath)) root.showCopied(filePath);
    }
  }

  // The sidebar can slide away again without expiring any screenshots.
  Timer {
    id: peekTimer
    interval: 2400
    onTriggered: root.peekOutput = ""
  }

  Timer {
    id: copyTag
    interval: 1800
    onTriggered: root.copiedPath = ""
  }
}
