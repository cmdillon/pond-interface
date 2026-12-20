pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "." as Bluetooth
import ".." as Shell
import "../settings" as Settings
Shell.DeviceList {
  id: root
  property var service: stackController ? stackController.service : Bluetooth.State
  title: "Bluetooth"
  titleIcon: Qt.resolvedUrl("../assets/bluetooth/bluetooth.svg")
  listBottomPadding: 8
  viewportHeight: 292
  devices: service.enabled ? service.pairedDevices : []
  deviceKey: "path"
  emptyText: !service.available ? "No Bluetooth adapter found."
      : !service.enabled ? "Bluetooth is off."
      : "No paired devices. Search nearby to pair a device."
  message: service.errorText
  headerControl: Component { Item {
    Shell.IconButton {
      x: -39; y: -2; width: 32; height: 32
      iconSource: Qt.resolvedUrl("../assets/settings.svg")
      accessibleName: "Bluetooth settings"
      Accessible.name: accessibleName
      Accessible.role: Accessible.Button
      Accessible.onPressAction: clicked()
      activeFocusOnTab: true
      Keys.onReturnPressed: clicked()
      Keys.onSpacePressed: clicked()
      enabled: root.interactive
      onClicked: Settings.State.open(root.QsWindow.window.screen.name, "bluetooth")
    }
    Shell.Toggle {
      trackAlpha: Shell.PanelStyle.drawerToggleAlpha
      checked: root.service.enabled
      enabled: root.interactive && root.service.available
      busy: root.service.powerBusy
      onToggled: checked => root.service.setEnabled(checked)
    }
  } }
  deviceDelegate: Component { DeviceRow {
    required property var modelData
    device: modelData; service: root.service
    interactive: root.interactive
    onClicked: root.service.activate(modelData)
    onInfoClicked: root.stackController.openDetails(modelData)
  } }
  footer: Component { Bluetooth.Row {
    label: "Search nearby devices"
    labelGap: 12; labelSize: 15; labelRight: 290; contentOpacity: 0.5
    interactive: root.interactive && root.service.enabled
    leading: Component { Image { source: Qt.resolvedUrl("../assets/bluetooth/search.svg") } }
    onClicked: root.stackController.openNearby()
  } }
}
