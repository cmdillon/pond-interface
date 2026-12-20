pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".." as Settings
import "../.." as Shell
import "../../bluetooth" as Bluetooth

Settings.Page {
  id: root
  readonly property bool active: enabled && Settings.State.opened && Settings.State.page === "nearbyBluetooth"
  readonly property bool scanning: active && Bluetooth.State.enabled
  readonly property var nearby: Bluetooth.State.nearbyDevices.filter(d => !d.connected && !d.paired && !d.bonded)
  property string pairingPath
  property string pairingName
  readonly property var prompt: pairingPath && Bluetooth.State.prompt.path === pairingPath
      ? Bluetooth.State.prompt : ({kind: ""})
  readonly property bool needsInput: prompt.kind === "pin" || prompt.kind === "passkey"
  readonly property bool canSubmit: prompt.kind === "pin" ? code.text.length > 0 && code.text.length <= 16
      : prompt.kind === "passkey" ? /^\d{1,6}$/.test(code.text)
      : prompt.kind === "confirm" || prompt.kind === "authorize"
  title: pairingPath ? "Pair device" : "Nearby devices"
  bodyTop: 84
  contentHeight: fields.height + 30
  implicitHeight: Math.min(availableHeight, 740, bodyTop + contentHeight)
  overlay: Settings.ModalScrollBar { view: root.scrollItem }
  backAction: () => {
    if (pairingPath) cancel();
    else {
      Bluetooth.State.errorText = "";
      Settings.State.back();
    }
  }
  function cancel() {
    if (!pairingPath) return;
    pairingPath = "";
    Bluetooth.State.cancelPairing();
  }
  onScanningChanged: {
    Bluetooth.State.setDiscoveryConsumer(root, scanning);
    if (!scanning) cancel();
  }
  Component.onDestruction: {
    cancel();
    Bluetooth.State.setDiscoveryConsumer(root, false);
  }
  onPromptChanged: {
    if (!code) return;
    code.text = "";
    if (prompt.kind === "pin" || prompt.kind === "passkey") code.focusEditor();
  }
  Connections {
    target: Bluetooth.State
    function onTransportReadyChanged() {
      if (!Bluetooth.State.transportReady) root.pairingPath = "";
    }
    function onActionFinished(path, action, success) {
      if (action !== "pair" || path !== root.pairingPath) return;
      root.pairingPath = "";
      if (success && root.active) Settings.State.back();
    }
  }

  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 10
    Settings.Note {
      visible: !!text
      text: Bluetooth.State.errorText
      color: Shell.Theme.colors.errorText; opacity: 1
    }
    Column {
      visible: !root.pairingPath
      width: parent.width; spacing: 8
      Row {
        spacing: 8
        Settings.Note {
          width: implicitWidth
          text: !Bluetooth.State.enabled ? "Bluetooth is off."
              : Bluetooth.State.discovering ? "Searching… Make sure your device is in pairing mode."
              : root.nearby.length ? "Choose a device to pair." : "No nearby devices found."
        }
        Settings.ScanSpinner {
          visible: root.scanning && Bluetooth.State.discovering
          Accessible.name: "Searching for Bluetooth devices"
        }
      }
      Repeater {
        model: ScriptModel { values: Bluetooth.State.enabled ? root.nearby : []; objectProp: "path" }
        delegate: Settings.Field {
          required property var modelData
          navigation: true
          enabled: !modelData.nativeBusy && !Bluetooth.State.isBusy(modelData.path)
          title: modelData.name
          value: modelData.type
          iconSource: Qt.resolvedUrl("../../assets/bluetooth/" + modelData.icon + ".svg")
          onClicked: {
            if (root.pairingPath || !Bluetooth.State.activate(modelData)) return;
            root.pairingName = modelData.name;
            root.pairingPath = modelData.path;
            root.scrollItem.contentY = 0;
          }
        }
      }
    }
    Column {
      visible: !!root.pairingPath
      width: parent.width; spacing: 12
      Settings.Note { text: root.pairingName; opacity: 1; font.pixelSize: 15 }
      Settings.Note {
        text: root.prompt.kind === "display" ? "Type this code on your Bluetooth device, then press Enter."
            : root.prompt.kind === "confirm" ? "Confirm that this code matches the one shown on your device."
            : root.needsInput ? "Enter the pairing code shown on your device."
            : root.prompt.kind === "authorize" ? "Allow this device to pair?" : "Pairing…"
      }
      Settings.Note {
        visible: !!text
        text: root.prompt.code || ""
        horizontalAlignment: Text.AlignHCenter
        color: Shell.PanelStyle.accent; opacity: 1; font.pixelSize: 28
      }
      Shell.Field {
        id: code
        visible: root.needsInput; width: parent.width
        placeholderText: "Pairing code"
        onAccepted: if (root.canSubmit) Bluetooth.State.answer(true, text)
      }
      Row {
        anchors.right: parent.right; spacing: 8
        Shell.ActionButton {
          text: "Cancel"; activeFocusOnTab: true
          onClicked: root.cancel()
        }
        Shell.ActionButton {
          visible: root.needsInput || root.canSubmit
          text: "Pair"; interactive: root.canSubmit; activeFocusOnTab: interactive
          onClicked: Bluetooth.State.answer(true, code.text)
        }
      }
    }
  }
}
