import QtQuick
import Quickshell
import ".."
import "../settings" as Settings

Item {
  id: heading
  required property string label
  required property string page
  required property string icon
  property bool busy: false
  readonly property bool hasSettings: !!Settings.State.networkExtension
  // Multiples of 4 land on whole pixels at 125% scaling, so the text and
  // icons round the same way in every heading.
  width: PanelStyle.fieldWidth; height: 48
  Image {
    readonly property bool isEthernet: heading.icon === "ethernet"
    x: (20 - width) / 2
    anchors.verticalCenter: parent.verticalCenter
    anchors.alignWhenCentered: false
    width: isEthernet ? 18 : 20
    height: isEthernet ? 18 : 14.4
    fillMode: Image.Stretch
    source: Qt.resolvedUrl("../assets/wifi/" + heading.icon + ".svg")
    sourceSize: isEthernet ? Qt.size(36, 36) : Qt.size(50, 36)
    smooth: true
    antialiasing: true
  }
  Text {
    id: title
    x: 28
    anchors.baseline: parent.verticalCenter
    anchors.baselineOffset: font.pixelSize * Theme.fontCapCenter
    text: heading.label
    font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.DemiBold
    color: Theme.colors.text
  }
  Settings.ScanSpinner {
    x: title.x + title.implicitWidth + 8
    visible: heading.busy
    Accessible.name: "Scanning for " + heading.label + " networks"
  }
  IconButton {
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    // Center the gear on the same line as the lock icons below.
    anchors.rightMargin: -8
    width: 32; height: 32
    iconSource: Qt.resolvedUrl("../assets/settings.svg")
    accessibleName: heading.label + " settings"
    visible: heading.hasSettings
    activeFocusOnTab: true
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    onClicked: Settings.State.open(heading.QsWindow.window?.screen?.name ?? "", heading.page)
  }
}
