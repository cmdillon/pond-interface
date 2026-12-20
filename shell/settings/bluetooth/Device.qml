pragma ComponentBehavior: Bound
import QtQuick
import ".." as Settings
import "../.." as Shell
import "../../bluetooth" as Bluetooth

Settings.Page {
  id: root
  required property string devicePath
  readonly property var device: Bluetooth.State.deviceFor(devicePath)
  readonly property bool busy: !!device?.nativeBusy || Bluetooth.State.isBusy(devicePath)
  property bool confirming: false
  title: "Device details"
  bodyTop: 84
  contentHeight: fields.height + 30
  overlay: Settings.ModalScrollBar { view: root.scrollItem }
  backAction: () => {
    if (confirming) confirming = false;
    else {
      Bluetooth.State.errorText = "";
      Settings.State.back();
    }
  }
  Connections {
    target: Bluetooth.State
    function onActionFinished(path, action, success) {
      if (root.enabled && action === "forget" && path === root.devicePath && success)
        Settings.State.back();
    }
  }

  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 8
    Settings.Note {
      text: root.device?.name || "Device unavailable"
      opacity: 1; font.pixelSize: 15
    }
    Settings.Note {
      visible: !!text
      text: Bluetooth.State.errorText || (!Bluetooth.State.enabled ? "Bluetooth is off." : "")
      color: Bluetooth.State.errorText ? Shell.Theme.colors.errorText : Shell.Theme.colors.text
    }
    Settings.Field {
      visible: !!root.device
      title: root.busy ? "Working…" : "Connected"
      toggle: true; checked: !!root.device?.connected
      enabled: Bluetooth.State.enabled && !root.busy && !root.confirming
          && !!(root.device?.connected || root.device?.paired || root.device?.bonded)
      onToggled: Bluetooth.State.activate(root.device)
    }
    Settings.Info { label: "Device type"; value: root.device?.type || "" }
    Settings.Info { label: "Bluetooth address"; value: root.device?.address || "" }
    Settings.Info {
      label: "Battery"
      value: root.device?.connected && root.device.battery >= 0 ? root.device.battery + "%" : ""
    }
    Settings.Info { label: "Model"; value: root.device?.model || "" }
    Settings.Info {
      label: "Device name"
      value: root.device && root.device.name !== root.device.deviceName ? root.device.deviceName || "" : ""
    }
    Settings.Note {
      visible: root.confirming
      topPadding: 8
      text: "Forget this device? You’ll need to pair it again to reconnect."
    }
    Row {
      visible: !!root.device?.paired || !!root.device?.bonded
      anchors.right: parent.right; topPadding: 8; spacing: 8
      Shell.ActionButton {
        text: root.confirming ? "Forget" : "Forget device"
        interactive: !root.busy
        activeFocusOnTab: interactive
        onClicked: {
          if (root.confirming) {
            root.confirming = false;
            Bluetooth.State.forget(root.device);
          } else {
            root.confirming = true;
            cancel.forceActiveFocus();
          }
        }
      }
      Shell.ActionButton {
        id: cancel
        visible: root.confirming
        text: "Cancel"; activeFocusOnTab: true
        onClicked: root.confirming = false
      }
    }
  }
}
