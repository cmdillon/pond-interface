pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import "." as Network
import ".." as Settings
import "../.." as Shell
import "../../wifi" as Wifi

Settings.Page {
  id: root
  required property string kind
  readonly property bool wireless: kind === "Wi-Fi"
  readonly property bool ethernet: kind === "Ethernet"
  readonly property var profiles: Network.State.rows.filter(row => row.kind === kind)
  readonly property var connected: profiles.filter(row => row.active)
  readonly property var saved: profiles.filter(row => !row.active)
  readonly property bool busy: Network.State.busy || (wireless && Wifi.State.busy)
  property string loading
  objectName: "networkProfiles"
  title: kind
  bodyTop: 84
  contentHeight: fields.height + 30
  implicitHeight: Math.min(availableHeight, 740, bodyTop + contentHeight)
  overlay: Settings.ModalScrollBar { view: root.scrollItem }
  backAction: () => {
    if (newProfile.editing) {
      if (!root.busy) newProfile.finish();
      return;
    }
    Network.State.error = "";
    Settings.State.back();
  }

  Connections {
    target: Network.State
    function onErrorChanged() {
      if (root.enabled && Network.State.error) root.scrollItem.contentY = 0;
    }
    function onCompleted(operation, uuid, result) {
      if (!root.enabled) return;
      if (operation === "add-ethernet" && newProfile.editing) {
        newProfile.finish();
        Settings.State.openPage("connection", {uuid: result.uuid, details: result.details});
      } else if (operation === "details" && uuid === root.loading) {
        root.loading = "";
        Settings.State.openPage("connection", {uuid: uuid, details: result.details});
      }
    }
  }
  Connections {
    target: Wifi.State
    enabled: root.wireless && root.enabled
    function onActionFinished(kind, success, message) {
      if (!success) Network.State.error = message;
      Network.State.refresh();
    }
  }

  Component {
    id: profileRow
    Settings.Field {
      required property var modelData
      objectName: "profile-" + modelData.uuid
      width: fields.width; navigation: true
      enabled: !root.busy && !newProfile.editing
      title: modelData.name
      value: Network.State.busy && root.loading === modelData.uuid ? "Opening…"
          : modelData.state === "activating" ? "Connecting…" : modelData.device || ""
      onClicked: {
        root.loading = modelData.uuid;
        Network.State.execute("details", modelData.uuid);
      }
    }
  }

  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 18
    Settings.Note {
      visible: !!text
      text: Network.State.error || (root.wireless && Wifi.State.busy ? Wifi.State.statusText : "")
      color: Network.State.error ? Shell.Theme.colors.errorText : Shell.Theme.colors.text
      opacity: 1
    }
    Column {
      visible: root.wireless
      width: parent.width; spacing: 8
      enabled: !root.busy
      Settings.Field {
        width: parent.width; title: "Wi-Fi"; toggle: true
        checked: Wifi.State.enabled
        onToggled: checked => {
          Network.State.error = "";
          Wifi.State.setWifiEnabled(checked);
        }
      }
      Settings.Field {
        width: parent.width; title: "Connect to hidden network"; navigation: true
        enabled: Wifi.State.enabled && !!Wifi.State.device
        opacity: enabled ? 1 : 0.4
        onClicked: {
          Network.State.error = "";
          Settings.State.openPage("joinWifi", {network: null});
        }
      }
    }
    Column {
      visible: root.connected.length > 0
      width: parent.width; spacing: 8
      Settings.Note {
        text: root.connected.length === 1 ? "Connected network" : "Connected networks"
        font.weight: Font.Medium
      }
      Repeater { model: root.connected; delegate: profileRow }
    }
    Column {
      width: parent.width; spacing: 8
      Item {
        width: parent.width; height: root.ethernet ? addProfile.height : heading.implicitHeight
        Settings.Note {
          id: heading
          anchors.verticalCenter: parent.verticalCenter
          text: root.wireless ? "Saved networks" : root.ethernet ? "Saved profiles" : "Saved connections"
          font.weight: Font.Medium
        }
        Controls.Button {
          id: addProfile
          objectName: "addEthernetProfile"
          anchors.right: parent.right
          visible: root.ethernet && !newProfile.editing
          enabled: !root.busy
          text: "Add profile"
          hoverEnabled: true
          focusPolicy: Qt.StrongFocus
          height: 32; horizontalPadding: 10; verticalPadding: 0
          implicitWidth: implicitContentWidth + 2 * horizontalPadding
          readonly property bool emphasized: hovered || visualFocus || down
          background: Rectangle {
            radius: Shell.PanelStyle.rowRadius
            color: addProfile.down ? Shell.PanelStyle.rowHover
                : addProfile.emphasized ? Shell.PanelStyle.controlHover : Qt.alpha(Shell.PanelStyle.controlHover, 0)
            Behavior on color { ColorAnimation { duration: Shell.PanelStyle.controlDuration; easing.type: Easing.OutCubic } }
          }
          contentItem: Row {
            spacing: 4
            opacity: addProfile.emphasized ? 1 : 0.8
            Behavior on opacity { NumberAnimation { duration: Shell.PanelStyle.controlDuration; easing.type: Easing.OutCubic } }
            Image {
              anchors.verticalCenter: parent.verticalCenter
              width: 16; height: 16; sourceSize: Qt.size(32, 32)
              source: Qt.resolvedUrl("../../assets/wifi/add.svg")
            }
            Settings.Note {
              anchors.verticalCenter: parent.verticalCenter
              width: implicitWidth; opacity: 1
              text: addProfile.text; font.weight: Font.Medium
            }
          }
          HoverHandler { cursorShape: Qt.PointingHandCursor }
          Keys.onReturnPressed: clicked()
          Keys.onEnterPressed: clicked()
          onClicked: newProfile.begin()
        }
      }
      Network.ConnectionName {
        id: newProfile
        visible: editing
        width: parent.width
        enabled: !root.busy
        adding: true
        name: ""
        onEditingChanged: {
          Network.State.error = "";
          if (!editing) addProfile.forceActiveFocus();
        }
        onSave: name => Network.State.execute("add-ethernet", "", name)
      }
      Settings.Note {
        visible: newProfile.editing
        text: root.busy ? "Creating profile…" : "You can configure this profile before connecting."
      }
      Repeater { model: root.saved; delegate: profileRow }
      Settings.Note {
        visible: !root.saved.length && (!root.ethernet || !newProfile.editing)
        text: root.wireless ? "No saved networks" : root.ethernet ? "No saved profiles" : "No saved connections"
      }
    }
    Loader {
      width: parent.width
      active: root.wireless
      sourceComponent: Network.VisibleNetworks {}
    }
    Settings.Field {
      visible: root.kind === "VPN" && Network.State.editor
      width: parent.width; title: "Add VPN"; navigation: true
      onClicked: Network.State.edit(["--create", "--type=vpn"])
    }
  }
}
