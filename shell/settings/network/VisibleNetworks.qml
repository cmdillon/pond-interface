pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "." as Network
import ".." as Settings
import "../.." as Shell
import "../../wifi" as Wifi

Column {
  id: root
  spacing: 8
  readonly property bool available: Wifi.State.enabled && !!Wifi.State.device
  readonly property bool scanningEnabled: available && enabled && Settings.State.opened
      && Settings.State.page === "wifi" && !Wifi.State.panelOpen
  readonly property var nearby: available ? Wifi.State.networks.filter(n =>
      n.ssid && !n.connected && n.ssid !== Wifi.State.connectedSsid) : []
  property bool scanFailed: false
  property string connectingId
  // Preserve keyboard focus and pointer targets as signal strengths fluctuate.
  ListModel { id: results }
  function syncResults() {
    if (!scanningEnabled) return;
    const current = new Set(nearby.map(n => n.ssid));
    for (let i = results.count - 1; i >= 0; --i) {
      const ssid = results.get(i).ssid;
      if (!current.delete(ssid)) results.remove(i);
    }
    for (const ssid of current) results.append({ssid: ssid});
  }
  onNearbyChanged: syncResults()
  Connections {
    target: Network.State
    function onBusyChanged() { if (!Network.State.busy) root.connectingId = ""; }
  }
  Binding { target: Wifi.State; property: "settingsOpen"; value: root.scanningEnabled }

  // Quickshell supplies the live results. nmcli waits for the requested scan,
  // so the spinner reflects that scan rather than the time between scans.
  Timer {
    interval: 15000; repeat: true; triggeredOnStart: true
    running: root.scanningEnabled
    onTriggered: {
      if (scan.running || Wifi.State.busy || Network.State.busy) return;
      root.scanFailed = false;
      scan.running = true;
    }
  }
  Process {
    id: scan
    command: ["nmcli", "--wait", "12", "--get-values", "IN-USE", "device", "wifi",
              "list", "ifname", Wifi.State.device, "--rescan", "yes"]
    stdout: StdioCollector {}
    onExited: code => root.scanFailed = root.scanningEnabled && code !== 0
  }
  onScanningEnabledChanged: {
    if (scanningEnabled) syncResults();
    else scan.running = false;
  }

  Row {
    spacing: 8
    Settings.Note {
      width: implicitWidth
      text: "Visible networks"
      font.weight: Font.Medium
    }
    Settings.ScanSpinner {
      objectName: "wifiScanSpinner"
      visible: scan.running && root.scanningEnabled
      Accessible.name: "Scanning for Wi-Fi networks"
    }
  }
  Settings.Note {
    visible: !!text
    text: !Wifi.State.enabled ? "Turn on Wi-Fi to see nearby networks."
        : !Wifi.State.device ? "No Wi-Fi adapter available."
        : root.scanFailed ? "Couldn’t refresh networks. Retrying automatically."
        : root.nearby.length ? "" : scan.running ? "Scanning…" : "No networks found."
  }
  Repeater {
    model: results
    delegate: Rectangle {
      id: row
      required property string ssid
      readonly property var network: root.nearby.find(n => n.ssid === ssid)
      readonly property string profileId: network?.uuids[0] || ""
      visible: !!network
      objectName: "visibleNetwork"
      width: root.width; height: 51; radius: Shell.PanelStyle.rowRadius
      color: hover.hovered || activeFocus ? Shell.PanelStyle.controlHover : Shell.Theme.colors.settingsRow
      enabled: !Wifi.State.busy && !Network.State.busy
      activeFocusOnTab: true
      Accessible.role: Accessible.Button
      Accessible.name: ssid + (network?.locked ? ", secured" : ", open")
          + (profileId ? ", saved" : "") + ", " + network?.bars + " of 3 bars"
      Accessible.onPressAction: join()
      Keys.onReturnPressed: join()
      Keys.onSpacePressed: join()
      function join() {
        if (!enabled || !network) return;
        Network.State.error = "";
        if (profileId) {
          root.connectingId = profileId;
          Network.State.execute("up", profileId);
        } else if (network.locked) {
          Settings.State.openPage("joinWifi", {network: network});
        } else {
          Wifi.State.connectNetwork(ssid, "", false);
        }
      }
      Wifi.SignalIcon {
        x: 18
        anchors.verticalCenter: parent.verticalCenter
        anchors.alignWhenCentered: false
        bars: row.network?.bars || 1
      }
      Text {
        x: 50; width: (note.visible ? note.x : lockIcon.visible ? lockIcon.x : parent.width - 20) - x - 12
        anchors.baseline: parent.verticalCenter
        anchors.baselineOffset: font.pixelSize * Shell.Theme.fontCapCenter
        text: row.ssid; textFormat: Text.PlainText; elide: Text.ElideRight
        color: Shell.Theme.colors.text; opacity: 0.9
        font.family: Shell.Theme.fontFamily; font.pixelSize: 15
      }
      Settings.Note {
        id: note
        width: implicitWidth; visible: !!row.profileId
        anchors.right: lockIcon.visible ? lockIcon.left : parent.right
        anchors.rightMargin: lockIcon.visible ? 10 : 20
        anchors.baseline: parent.verticalCenter
        anchors.baselineOffset: font.pixelSize * Shell.Theme.fontCapCenter
        text: root.connectingId === row.profileId ? "Connecting…" : "Saved"
      }
      Image {
        id: lockIcon
        visible: !!row.network?.locked
        anchors.right: parent.right; anchors.rightMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        anchors.alignWhenCentered: false
        width: 16; height: 16
        source: Qt.resolvedUrl("../../assets/wifi/lock.svg")
        sourceSize: Qt.size(32, 32)
        smooth: true
        antialiasing: true
      }
      HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
      TapHandler { onTapped: row.join() }
    }
  }
}
