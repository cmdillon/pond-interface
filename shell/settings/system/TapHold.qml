import QtQuick
import "../.." as Shell

// A two-step gesture uses the same key twice, in sequence.
Row {
  id: root
  property string keyName: "Ctrl"
  spacing: 6

  component Hint: Text {
    anchors.verticalCenter: parent.verticalCenter
    font.family: Shell.Theme.fontFamily
    font.pixelSize: 13
    color: Shell.Theme.colors.text
    opacity: 0.72
  }

  Hint { text: "Tap" }
  Key { name: root.keyName }
  Hint { text: "then hold" }
  Key { name: root.keyName }
}
