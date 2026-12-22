pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../installs" as Installs
import "../notifications" as Notifications
import "../polkit" as Polkit
import "../settings" as Settings
import ".." as Shell

Singleton {
  id: root
  property string status: ""
  property string pending: ""
  property string initialTab: "pending"

  property var packages: []
  property var lastRunPackages: []
  readonly property int packageCount: packages.length
  property bool rebootRequired: false
  property var rebootReasons: []
  property string checkedAt: ""
  property string checkError: ""
  property bool loadingPending: false

  property var historySessions: []
  property bool loadingHistory: false

  // Older versions of pm have no background download timer to turn off.
  property bool backgroundAvailable: false
  property bool background: false

  property string liveStage: "Preparing update…"
  property string liveCurrent: ""
  property var liveCompleted: []
  property int liveCompletedCount: 0
  readonly property int liveDisplayTotal: Math.max(packageCount, liveCompletedCount)
  property string liveLastLine: ""
  property string errorMessage: ""
  property int logOffset: -1
  property bool _startingRun: false
  property bool desktopBadgeDismissed: false
  property string _dismissedSignature: ""
  property string _lastNotifiedSignature: ""
  readonly property string updateNotificationId: "internal:pond-updates"
  readonly property bool authPromptActive: Polkit.State.active || Shell.NiriMsg.systemDialogOpen

  signal tabRequested(string tab)

  readonly property string helper: Quickshell.shellDir + "/updates/control.py"
  readonly property string runLogPath: Quickshell.env("XDG_RUNTIME_DIR") + "/pond-update.log"
  readonly property string offsetPath: Quickshell.env("XDG_RUNTIME_DIR") + "/pond-update.offset"
  readonly property string notifiedPath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
      + "/pond-interface/notified-updates.txt"

  Component.onCompleted: {
    try {
      _lastNotifiedSignature = (notifiedFile.text() || "").trim();
    } catch (e) {}
  }

  FileView {
    id: notifiedFile
    path: root.notifiedPath
    blockLoading: true
    atomicWrites: true
    printErrors: false
  }

  Connections {
    target: Notifications.State
    function onInternalActivated(id, desktopEntry) {
      if (id === root.updateNotificationId || desktopEntry === "pond-updates")
        root.openUpdates("pending");
    }
  }

  function openUpdates(tab) {
    initialTab = tab || "pending";
    tabRequested(initialTab);
    if (status !== "updating") refreshPending(false);
    refreshHistory();
    if (Settings.State.opened) Settings.State.openPage("updates");
    else Settings.State.open("", "updates");
  }

  function _currentSignature() {
    if (status !== "available") return status;
    return "available:" + (packages || []).map(p => p.name + "=" + p.new).join(",");
  }

  function dismissDesktopBadge() {
    _dismissedSignature = _currentSignature();
    desktopBadgeDismissed = true;
  }

  function _maybeNotifyMajorUpdates(pkgs) {
    const list = pkgs || [];
    const major = list.filter(p => p.source === "Pond" || !!p.reboot);
    if (major.length === 0) {
      Notifications.State.dismissInternal(updateNotificationId);
      return;
    }
    const sig = major.map(p => p.name + "=" + p.new).sort().join(",");
    if (sig === _lastNotifiedSignature) return;
    _lastNotifiedSignature = sig;
    notifiedFile.setText(sig + "\n");

    const hasPond = major.some(p => p.source === "Pond");
    const title = hasPond ? "Pond OS update available" : "System update available";
    const prioritized = major.slice().sort((a, b) => {
      const ap = a.source === "Pond" ? 0 : 1;
      const bp = b.source === "Pond" ? 0 : 1;
      return ap !== bp ? ap - bp : a.name.localeCompare(b.name);
    });
    const shown = prioritized.slice(0, 2).map(p => p.name);
    const remaining = list.length - shown.length;
    let body = shown.join(", ");
    if (remaining > 0) body += " (+" + remaining + " more)";
    if (root.rebootRequired) body += " · restart required";

    Notifications.State.postInternal(
      updateNotificationId,
      title,
      body,
      "Pond Updates",
      Qt.resolvedUrl("../assets/updates/available.svg"),
      "pond-updates",
      9000
    );
  }

  function refreshPending(clearLastRun) {
    if (pendingQuery.running) return;
    if (clearLastRun) {
      lastRunPackages = [];
      errorMessage = "";
      checkError = "";
      desktopBadgeDismissed = false;
      _dismissedSignature = "";
      if (status === "complete") status = "";
    }
    loadingPending = true;
    pendingQuery.running = true;
  }

  function clearError() {
    errorMessage = "";
  }

  function refreshHistory() {
    if (historyQuery.running) return;
    loadingHistory = true;
    historyQuery.running = true;
  }

  function pollLive() {
    if (liveQuery.running || status !== "updating") return;
    liveQuery.command = ["python3", root.helper, "live", String(root.logOffset), root.runLogPath];
    liveQuery.running = true;
  }

  function start(keepModalOpen) {
    if (status !== "available" && packageCount === 0) return;
    if (status === "updating") return;
    pending = "";
    errorMessage = "";
    checkError = "";
    lastRunPackages = packages.slice();
    liveStage = "Preparing update…";
    liveCurrent = "";
    liveCompleted = [];
    liveCompletedCount = 0;
    liveLastLine = "";
    logOffset = -1;
    desktopBadgeDismissed = false;
    _dismissedSignature = "";
    _startingRun = true;
    status = "updating";
    Notifications.State.dismissInternal(updateNotificationId);
    Installs.State.update("system-update", "Updating", "installing", -1, liveStage);
    statusFile.setText("updating\n");
    startGuardTimer.restart();
    initialLiveTimer.restart();
    if (!keepModalOpen) Settings.State.close();
    Quickshell.execDetached([
      "sh", "-c",
      'trap \'echo failed > "$1"; exit 1\' INT TERM HUP; '
        + 'rm -f "$1.after" "$3"; '
        + 'stat -c%s /var/log/pacman.log 2>/dev/null > "$4" || echo 0 > "$4"; '
        + 'echo updating > "$1"; '
        + 'pm -u > "$3" 2>&1; '
        + 'rc=$?; trap - INT TERM HUP; '
        + 'case $rc in 0) echo complete ;; 2) echo restart ;; *) echo failed ;; esac > "$1"; '
        + 'action=$(cat "$1.after" 2>/dev/null) && [ -n "$action" ] && python3 "$2" "$action"',
      "sh", statusFile.path, Quickshell.shellDir + "/settings/session.py",
      runLogPath, offsetPath
    ]);
  }

  function after(action) {
    pending = pending === action ? "" : action;
    afterFile.setText(pending);
  }

  function isCompleted(name) {
    return liveCompleted.indexOf(name) >= 0;
  }

  function refreshBackground() { backgroundQuery.running = true; }

  function setBackground(enabled) {
    if (backgroundAction.running) return;
    background = enabled;
    backgroundAction.command = ["sudo", "-n", "/usr/bin/systemctl"].concat(enabled
        ? ["enable", "--now", "pond-pm-download.timer"]
        : ["disable", "--now", "pond-pm-download.timer", "pond-pm-download.service"]);
    backgroundAction.running = true;
  }

  Process {
    id: backgroundQuery
    command: ["systemctl", "is-enabled", "--quiet", "pond-pm-download.timer"]
    running: true
    onExited: exitCode => {
      root.backgroundAvailable = exitCode === 0 || exitCode === 1; // 4 when not installed
      if (!backgroundAction.running) root.background = exitCode === 0;
    }
  }

  Process {
    id: backgroundAction
    onExited: root.refreshBackground()
  }

  Timer {
    interval: 12 * 60 * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (root.status !== "updating") root.refreshPending(false);
    }
  }

  Process {
    id: pendingQuery
    command: ["python3", root.helper, "pending"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.loadingPending = false;
        try {
          const data = JSON.parse(text);
          root.checkError = data.checkError || "";
          root.checkedAt = data.checkedAt || "";
          if (typeof data.logOffset === "number" && root.status !== "updating")
            root.logOffset = data.logOffset;
          // Don't wipe existing pending list/status on a transient offline mirror error.
          if (root.checkError === "" || (data.packages && data.packages.length > 0)) {
            root.packages = data.packages || [];
            root.rebootRequired = !!data.rebootRequired;
            root.rebootReasons = data.rebootReasons || [];
            if (root.status === "" || root.status === "available")
              root.status = root.packages.length > 0 ? "available" : "";
            if (root.status === "available" && root._currentSignature() !== root._dismissedSignature)
              root.desktopBadgeDismissed = false;
            if (root.status === "available")
              root._maybeNotifyMajorUpdates(root.packages);
            else if (root.status === "")
              Notifications.State.dismissInternal(root.updateNotificationId);
          }
        } catch (e) {
          console.warn("Updates: could not parse pending updates", e);
        }
      }
    }
    onExited: exitCode => {
      if (exitCode !== 0) root.loadingPending = false;
    }
  }

  Process {
    id: historyQuery
    command: ["python3", root.helper, "history"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.loadingHistory = false;
        try {
          const data = JSON.parse(text);
          root.historySessions = data.sessions || [];
        } catch (e) {
          console.warn("Updates: could not parse history", e);
        }
      }
    }
    onExited: exitCode => {
      if (exitCode !== 0) root.loadingHistory = false;
    }
  }

  Process {
    id: liveQuery
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(text);
          root.liveStage = root.authPromptActive
              ? "Waiting for authentication…"
              : (data.stage || "Updating…");
          root.liveCurrent = data.current || "";
          root.liveCompleted = data.completed || [];
          root.liveCompletedCount = data.completedCount || 0;
          root.liveLastLine = data.lastLine || "";
          if (root.status === "updating") {
            if (root.packages.length === 0 && data.completedDetails && data.completedDetails.length > 0) {
              root.lastRunPackages = data.completedDetails.map(d => ({
                name: d.name, old: d.old || "", new: d.new || "", source: "Arch", reboot: false
              }));
            }
            if (root.authPromptActive) {
              Installs.State.update("system-update", "Authentication needed", "installing", -1, root.liveStage);
            } else {
              const total = root.liveDisplayTotal;
              const pct = total > 0 ? Math.min(99, Math.round((root.liveCompletedCount / total) * 100)) : -1;
              const prefix = total > 0 && root.liveCompletedCount > 0
                  ? root.liveCompletedCount + "/" + total + " · "
                  : "";
              const label = root.liveCurrent
                  ? prefix + root.liveCurrent
                  : (prefix ? "Updating " + root.liveCompletedCount + "/" + total : "Updating");
              Installs.State.update("system-update", label, "installing", pct, root.liveStage);
            }
          }
        } catch (e) {
          console.warn("Updates: could not parse live progress", e);
        }
      }
    }
  }

  Process {
    id: errorQuery
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(text);
          root.errorMessage = data.message || "Update failed before completing.";
        } catch (e) {
          root.errorMessage = "Update failed before completing.";
        }
      }
    }
    onExited: exitCode => {
      if (exitCode !== 0 && root.errorMessage === "")
        root.errorMessage = "Update failed before completing.";
    }
  }

  onAuthPromptActiveChanged: {
    if (root.status !== "updating") return;
    if (root.authPromptActive) {
      root.liveStage = "Waiting for authentication…";
      Installs.State.update("system-update", "Authentication needed", "installing", -1, root.liveStage);
    } else {
      root.pollLive();
    }
  }

  Timer {
    id: startGuardTimer
    interval: 1500
    onTriggered: {
      root._startingRun = false;
      if (root.status === "updating") statusFile.reload();
    }
  }

  Timer {
    id: initialLiveTimer
    interval: 250
    onTriggered: {
      if (root.status !== "updating") return;
      offsetFile.reload();
      root.pollLive();
    }
  }

  Timer {
    id: liveTimer
    interval: 1000
    running: root.status === "updating"
    repeat: true
    triggeredOnStart: false
    onTriggered: {
      if (!root._startingRun) statusFile.reload();
      if (root.logOffset < 0) offsetFile.reload();
      root.pollLive();
    }
  }

  Timer {
    interval: 60 * 60 * 1000
    running: root.status === "complete"
    onTriggered: root.status = ""
  }

  FileView {
    id: offsetFile
    path: root.offsetPath
    preload: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      const parsed = parseInt(text().trim(), 10);
      if (!isNaN(parsed) && parsed >= 0) {
        root.logOffset = parsed;
        if (root.status === "updating") root.pollLive();
      }
    }
  }

  FileView {
    id: statusFile
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/pond-update"
    preload: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      const result = text().trim();
      const wasUpdating = root.status === "updating";
      if (result === "updating") {
        root._startingRun = false;
        offsetFile.reload();
        if (root.packages.length > 0 && root.lastRunPackages.length === 0)
          root.lastRunPackages = root.packages.slice();
        root.status = "updating";
        if (!wasUpdating)
          Installs.State.update("system-update", "Updating", "installing", -1, root.liveStage);
      } else if (root._startingRun) {
        // Ignore stale status left over from a previous run until the new run writes "updating".
        return;
      } else if (result === "restart") {
        root.status = "restart";
        if (root._dismissedSignature !== "restart")
          root.desktopBadgeDismissed = false;
        if (wasUpdating) {
          if (root.packages.length > 0) root.lastRunPackages = root.packages.slice();
          Notifications.State.dismissInternal(root.updateNotificationId);
          Installs.State.update("system-update", "Update complete", "installed", -1, "");
          root.packages = [];
          root.refreshHistory();
        }
      } else if (wasUpdating && result === "complete") {
        root.status = "complete";
        if (root.packages.length > 0) root.lastRunPackages = root.packages.slice();
        Notifications.State.dismissInternal(root.updateNotificationId);
        Installs.State.update("system-update", "Update complete", "installed", -1, "");
        root.packages = [];
        root.refreshHistory();
      } else if (wasUpdating && result === "failed") {
        root.status = "available";
        root.lastRunPackages = [];
        Installs.State.update("system-update", "Update failed", "failed", -1, "");
        errorQuery.command = ["python3", root.helper, "error", root.runLogPath];
        errorQuery.running = true;
        root.refreshPending(false);
      }
    }
  }

  FileView {
    id: afterFile
    path: statusFile.path + ".after"
    preload: true
    printErrors: false
    onLoaded: root.pending = text().trim()
  }
}
