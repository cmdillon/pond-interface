import QtQuick
import ".." as Shell

Text {
  property bool numeric: false
  textFormat: Text.PlainText
  font.family: numeric ? "monospace" : Shell.Theme.fontFamily
  font.pixelSize: 12
  color: Shell.Theme.sidebarForeground
  verticalAlignment: Text.AlignVCenter
}
