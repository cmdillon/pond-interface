pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".." as Settings
import "../.." as Shell
import "../../bluetooth" as Bluetooth

Settings.Page {
  id: root
  title: "Bluetooth"
  bodyTop: 84
  contentHeight: fields.height + 30
  implicitHeight: Math.min(availableHeight, 740, bodyTop + contentHeight)
  overlay: Settings.ModalScrollBar { view: root.scrollItem }
  Component.onCompleted: Bluetooth.State.errorText = ""

  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 8
    Settings.Field {
      title: Bluetooth.State.powerBusy ? "Changing Bluetooth power…" : "Bluetooth"
      toggle: true; checked: Bluetooth.State.enabled
      enabled: Bluetooth.State.available && !Bluetooth.State.powerBusy
      onToggled: checked => Bluetooth.State.setEnabled(checked)
    }
    Settings.Field {
      title: "Show in sidebar"; toggle: true
      checked: Bluetooth.State.showInSidebar
      onToggled: checked => Bluetooth.State.sidebarVisibilityRequested(checked)
    }
    Settings.Note {
      visible: !!text
      text: !Bluetooth.State.available ? "No Bluetooth adapter found."
          : Bluetooth.State.errorText || (!Bluetooth.State.enabled ? "Turn on Bluetooth to connect to devices." : "")
      color: Bluetooth.State.errorText ? Shell.Theme.colors.errorText : Shell.Theme.colors.text
    }
    Settings.Field {
      visible: Bluetooth.State.enabled
      title: "Pair new device"; navigation: true
      iconSource: Qt.resolvedUrl("../../assets/bluetooth/search.svg")
      onClicked: Settings.State.openPage("nearbyBluetooth")
    }
    Settings.Note {
      visible: Bluetooth.State.enabled
      topPadding: 10; font.weight: Font.Medium
      text: Bluetooth.State.pairedDevices.length ? "Paired devices" : "No paired devices"
    }
    Repeater {
      model: ScriptModel { values: Bluetooth.State.enabled ? Bluetooth.State.pairedDevices : []; objectProp: "path" }
      delegate: Settings.Field {
        required property var modelData
        navigation: true
        title: modelData.name
        iconSource: Qt.resolvedUrl("../../assets/bluetooth/" + modelData.icon + ".svg")
        value: modelData.nativeBusy || Bluetooth.State.isBusy(modelData.path) ? "Working…"
            : !modelData.connected ? "Disconnected"
            : modelData.battery >= 0 ? "Connected · " + modelData.battery + "%" : "Connected"
        onClicked: {
          Bluetooth.State.errorText = "";
          Settings.State.openPage("bluetoothDevice", {devicePath: modelData.path});
        }
      }
    }
  }
}
