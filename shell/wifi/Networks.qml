pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "." as Wifi
import ".."

DeviceList {
  id: root
  title: "Network"
  readonly property bool available: interactive && !Wifi.State.busy
  readonly property var nearby: Wifi.State.enabled ? Wifi.State.networks.filter(n => n.ssid) : []
  property string editing: ""
  property string error: ""
  property var attempt: null
  // Keep the editor and its pointer target stable during scan updates.
  property var editingOrder: []
  devices: editing ? editingOrder : nearby
  selectedIndex: editing ? editingOrder.findIndex(n => n.ssid === editing) : -1
  listTop: headings.y + headings.height
  listBottomPadding: 8
  viewportHeight: listTop + (Wifi.State.enabled ? 5 * PanelStyle.rowHeight : 0) + 10
  emptyText: !Wifi.State.enabled ? "" : scan.running ? "Scanning…" : "No Wi-Fi networks found."

  function refresh() {
    if (!Wifi.State.panelOpen || !Wifi.State.enabled || !Wifi.State.device
        || Wifi.State.busy || scan.running)
      return;
    scan.running = true;
  }

  Component.onCompleted: Qt.callLater(refresh)

  Process {
    id: scan
    command: ["nmcli", "--wait", "12", "--get-values", "IN-USE", "device", "wifi",
              "list", "ifname", Wifi.State.device, "--rescan", "yes"]
    stdout: StdioCollector {}
  }

  function reset() {
    editing = "";
    error = "";
    message = "";
    editingOrder = [];
  }

  function edit(network) {
    editingOrder = nearby.some(n => n.ssid === network.ssid) ? nearby : [network, ...nearby];
    editing = network.ssid;
  }

  function choose(network) {
    if (!available || network.connected) return;
    reset();
    if (network.locked && !network.known) {
      if (network.enterprise)
        stackController.push("join", network);
      else
        edit(network);
    } else {
      connectTo(network, "");
    }
  }

  function connectTo(network, secret) {
    if (!available) return;
    attempt = network;
    error = "";
    Wifi.State.connectNetwork(network.ssid, secret, false);
  }

  Connections {
    target: Wifi.State
    function onPanelOpenChanged() {
      if (Wifi.State.panelOpen) root.refresh();
      else scan.running = false;
    }
    function onEnabledChanged() {
      root.reset();
      if (Wifi.State.enabled) root.refresh();
      else scan.running = false;
    }
    function onDeviceChanged() { root.refresh(); }
    function onBusyChanged() {
      if (Wifi.State.busy) scan.running = false;
    }
    function onConnectedSsidChanged() {
      if (root.editing && Wifi.State.connectedSsid === root.editing) root.reset();
    }
    function onActionFinished(kind, success, message) {
      if (!root.interactive) return;
      if (kind === "toggle") {
        root.message = success ? "" : message;
        if (success && Wifi.State.enabled) root.refresh();
        return;
      }
      if (kind === "wired") {
        root.message = success ? "" : message;
        return;
      }
      if (kind !== "connect" || !root.attempt) return;
      const network = root.attempt;
      root.attempt = null;
      if (success) {
        root.reset();
        root.revealRow(0);
      } else if (network.locked && !network.enterprise
                 && (root.editing || message === "Incorrect password")) {
        if (!root.editing) root.edit(network);
        root.error = message === "Incorrect password" ? "Incorrect password. Try again." : message;
      } else {
        root.message = message;
      }
    }
  }

  Column {
    id: headings
    x: 20; y: 60
    NetworkHeading {
      visible: wired.count > 0
      label: "Wired"; page: "ethernet"; icon: "ethernet"
    }
    Repeater {
      id: wired
      model: Wifi.State.wiredAdapters
      delegate: Item {
        required property var modelData
        width: PanelStyle.fieldWidth; height: 52
        Text {
          id: status
          text: parent.modelData.connected ? "Connected" : "Disconnected"
          color: Theme.colors.text
          font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.Medium
        }
        Rectangle {
          x: status.width + 8
          anchors.verticalCenter: status.baseline
          anchors.verticalCenterOffset: -status.font.pixelSize * Theme.fontCapCenter
          anchors.alignWhenCentered: false
          visible: parent.modelData.connected
          width: 6; height: 6; radius: 3; color: PanelStyle.enabledMark
        }
        Text {
          y: 20; width: 176; elide: Text.ElideRight
          text: parent.modelData.name; textFormat: Text.PlainText
          color: Theme.colors.text; opacity: 0.65
          font.family: Theme.fontFamily; font.pixelSize: 12
        }
        ActionButton {
          anchors.right: parent.right; y: 4
          width: 92; height: 28; radius: 14
          text: parent.modelData.connected ? "Disconnect" : "Connect"
          interactive: root.available
          activeFocusOnTab: true
          onClicked: Wifi.State.setWiredConnected(parent.modelData.name, !parent.modelData.connected)
        }
      }
    }
    NetworkHeading {
      id: wifiHeading
      label: "Wi-Fi"; page: "wifi"; icon: "signal-3"
      busy: scan.running && Wifi.State.enabled && !Wifi.State.busy
      Rectangle {
        visible: wired.count > 0
        width: parent.width; height: 1; color: PanelStyle.outline
      }
      Toggle {
        anchors.right: parent.right; anchors.rightMargin: wifiHeading.hasSettings ? 28 : 0
        anchors.verticalCenter: parent.verticalCenter
        transformOrigin: Item.Right; scale: 0.8 // whole pixels at 125% scaling
        trackAlpha: PanelStyle.drawerToggleAlpha
        checked: Wifi.State.enabled
        busy: !root.available
        onToggled: checked => Wifi.State.setWifiEnabled(checked)
      }
    }
  }

  deviceDelegate: Component { NetworkRow {
    required property var modelData
    required property int index
    width: PanelStyle.rowWidth
    network: modelData
    interactive: root.available
    editing: root.editing === network.ssid
    error: editing ? root.error : ""
    connecting: Wifi.State.busy && Wifi.State.pendingSsid === network.ssid
    onRowClicked: root.choose(network)
    onSubmitted: secret => root.connectTo(network, secret)
    onCancelled: root.reset()
    onEdited: root.error = ""
    onReveal: root.revealRow(index)
  } }
  footer: Wifi.State.enabled && !wifiHeading.hasSettings ? addNetwork : null
  Component { id: addNetwork; Item {
    id: addNetworkRow
    width: PanelStyle.rowWidth
    height: PanelStyle.rowHeight

    Rectangle {
      anchors.fill: parent
      radius: PanelStyle.rowRadius
      color: addNetworkPointer.containsMouse ? PanelStyle.drawerRowHover
          : Qt.alpha(PanelStyle.drawerRowHover, 0)

      Behavior on color {
        ColorAnimation { duration: PanelStyle.controlDuration }
      }
    }

    Image {
      x: 12; width: 20; height: 20
      anchors.verticalCenter: parent.verticalCenter
      opacity: 0.5
      source: Qt.resolvedUrl("../assets/wifi/add.svg")
      sourceSize: Qt.size(40, 40)
      smooth: true
      antialiasing: true
    }
    Text {
      x: 40
      anchors.baseline: parent.verticalCenter
      anchors.baselineOffset: font.pixelSize * Theme.fontCapCenter
      opacity: 0.5
      text: "Join other network"
      color: Theme.colors.text
      font.family: Theme.fontFamily
      font.weight: Font.Medium
      font.pixelSize: 14
    }
    MouseArea {
      id: addNetworkPointer
      anchors.fill: parent
      enabled: root.available
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: { root.reset(); root.stackController.push("add", null); }
    }
  } }
}
