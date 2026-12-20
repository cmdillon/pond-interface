pragma ComponentBehavior: Bound
import QtQuick
import "." as Network
import ".." as Settings
import "../.." as Shell
import "../../wifi" as Wifi

Settings.Page {
  id: root
  objectName: "networkPanel"
  title: "Network"
  bodyTop: 84
  contentHeight: fields.height + 30

  function summary(kind) {
    if (kind === "Wi-Fi") {
      if (!Wifi.State.enabled) return "Off";
      if (Wifi.State.connectedSsid) return Wifi.State.connectedSsid;
    }
    const profiles = Network.State.rows.filter(row => row.kind === kind);
    const active = profiles.filter(row => row.active);
    if (active.length) return active.map(row => row.name).join(", ");
    if (profiles.some(row => row.state === "activating")) return "Connecting…";
    return "Disconnected";
  }

  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 8
    Settings.Note {
      visible: root.enabled && !!text
      text: Network.State.error
      color: Shell.Theme.colors.errorText
      opacity: 1
    }
    Repeater {
      model: [{kind: "Ethernet", page: "ethernet"}, {kind: "Wi-Fi", page: "wifi"}, {kind: "VPN", page: "vpn"}]
      delegate: Settings.Field {
        required property var modelData
        objectName: "network-" + modelData.page
        width: fields.width; navigation: true
        title: modelData.kind
        value: root.summary(modelData.kind)
        onClicked: Settings.State.openPage(modelData.page)
      }
    }
    Settings.Field {
      width: parent.width; title: "Advanced connections"; navigation: true
      visible: Network.State.editor
      onClicked: Network.State.edit([])
    }
    Settings.Note {
      visible: !Network.State.editor; topPadding: 8
      text: "Install nm-connection-editor to add VPNs or edit IP addresses and routes."
    }
  }
}
