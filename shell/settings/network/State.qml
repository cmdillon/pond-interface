pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import ".." as Settings

// Keep an in-flight save alive if the settings window is dismissed.
Singleton {
  id: root
  readonly property string helper: Quickshell.shellDir + "/settings/network/network.py"
  readonly property bool visible: Settings.State.opened && Settings.State.path.some(entry => entry.name === "network")
  readonly property bool busy: action.running
  property var rows: []
  property var providers: ({})
  property bool editor: false
  property bool tls: false
  property bool https: false
  property string error
  signal completed(string operation, string uuid, var result)

  function refresh() {
    if (visible && !busy && !query.running) query.running = true;
  }
  function execute(operation, uuid, argument = "", payload = null) {
    if (busy) return;
    error = "";
    action.operation = operation;
    action.uuid = uuid;
    action.input = payload ? JSON.stringify(payload) : "";
    action.stdinEnabled = !!payload;
    action.command = ["python3", helper, operation, uuid, argument];
    action.running = true;
  }
  function edit(args) {
    Settings.State.close();
    Quickshell.execDetached(["nm-connection-editor"].concat(args));
  }
  function parse(text) {
    try { return JSON.parse(text); }
    catch (e) { return {error: "Unable to read NetworkManager settings."}; }
  }
  onRowsChanged: {
    // A profile can disappear while either of its pages is open.
    if (!visible || !["connection", "dns"].includes(Settings.State.page)) return;
    const path = Settings.State.path;
    const id = path[path.length - 1].properties.uuid;
    if (!rows.some(row => row.uuid === id))
      Settings.State.back(Settings.State.page === "dns" ? 2 : 1);
  }
  onVisibleChanged: if (visible) { error = ""; refresh(); }
  Process {
    id: query
    command: ["python3", root.helper, "list"]
    environment: ({LC_ALL: "C.UTF-8"})
    stdout: StdioCollector {
      onStreamFinished: {
        const data = root.parse(text);
        if (data.error) { root.error = data.error; return; }
        if (!root.busy) root.rows = data.rows;
        root.providers = data.providers;
        root.editor = data.editor;
        root.tls = data.tls;
        root.https = data.https;
      }
    }
  }
  Process {
    running: root.visible
    command: ["nmcli", "monitor"]
    stdout: SplitParser { onRead: debounce.restart() }
  }
  Timer { id: debounce; interval: 300; onTriggered: root.refresh() }
  Process {
    id: action
    property string operation
    property string uuid
    property string input
    environment: ({LC_ALL: "C.UTF-8"})
    onStarted: if (input) { write(input); stdinEnabled = false; }
    stdout: StdioCollector {
      onStreamFinished: {
        const data = root.parse(text);
        if (data.error) { root.error = data.error; debounce.restart(); return; }
        root.rows = data.rows;
        root.completed(action.operation, action.uuid, data);
      }
    }
  }
}
