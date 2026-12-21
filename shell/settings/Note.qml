import QtQuick
import ".." as Shell

Text {
  width: parent.width
  textFormat: Text.PlainText
  wrapMode: Text.Wrap
  font.family: Shell.Theme.fontFamily; font.pixelSize: 13
  color: Shell.Theme.colors.text; opacity: 0.65
}
