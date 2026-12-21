import QtQuick
import "." as Settings
import ".." as Shell

Rectangle {
  required property string label
  required property string value
  visible: value !== ""
  width: parent.width; height: Math.max(51, info.height + 24); radius: 12
  color: Shell.Theme.colors.settingsRow
  Settings.Note {
    x: 20; width: 134; anchors.verticalCenter: parent.verticalCenter
    text: parent.label; font.pixelSize: 15
  }
  Settings.Note {
    id: info
    anchors.right: parent.right; anchors.rightMargin: 20
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width - 178; horizontalAlignment: Text.AlignRight
    text: parent.value; font.pixelSize: 15; opacity: 0.9
  }
}
