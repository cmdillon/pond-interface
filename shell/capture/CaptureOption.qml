import QtQuick
import ".." as Shell

Rectangle {
  id: option
  required property string label
  required property bool checked
  signal toggled()
  Accessible.role: Accessible.CheckBox
  Accessible.name: label
  Accessible.checked: option.checked
  Accessible.onPressAction: toggled()
  anchors.verticalCenter: parent.verticalCenter
  height: 26
  width: optionRow.implicitWidth + 18
  radius: 13
  color: option.checked
      ? Shell.Theme.colors.selectFill
      : (optionMouse.containsMouse ? Shell.Theme.colors.drawerHover : Shell.Theme.colors.drawerFill)
  border.width: 1
  border.color: option.checked
      ? Shell.Theme.colors.panelBorder
      : Qt.alpha(Shell.Theme.colors.text, 0.12)

  Behavior on color { ColorAnimation { duration: 120 } }

  Row {
    id: optionRow
    anchors.centerIn: parent
    spacing: 6

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: 7
      height: 7
      radius: 3.5
      color: option.checked
          ? Shell.Theme.colors.todayFill
          : Qt.alpha(Shell.Theme.colors.text, 0.32)
      Behavior on color { ColorAnimation { duration: 120 } }
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: option.label + (option.checked ? ": On" : ": Off")
      font.family: Shell.Theme.fontFamily
      font.pixelSize: 11
      font.weight: Font.Medium
      color: option.checked
          ? Shell.Theme.colors.text
          : Qt.alpha(Shell.Theme.colors.text, 0.65)
    }
  }

  MouseArea {
    id: optionMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: option.toggled()
  }
}
