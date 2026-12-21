pragma ComponentBehavior: Bound
import QtQuick
import ".." as Settings
import "../.." as Shell

Item {
  id: root
  required property string name
  property bool adding: false
  property bool editing: false
  readonly property string draft: input.text.trim()
  signal save(string name)
  implicitHeight: field.height

  function begin() {
    editing = true;
    input.text = name;
    input.forceActiveFocus();
    input.selectAll();
  }
  function finish() {
    editing = false;
    if (!adding) field.forceActiveFocus();
  }
  function submit() {
    if (!enabled || !draft) return;
    if (draft === name) finish();
    else save(draft);
  }

  Settings.Field {
    id: field
    objectName: "connectionName"
    width: parent.width
    title: "Connection name"
    value: root.name
    editable: true
    visible: !root.adding && !root.editing
    onClicked: root.begin()
  }
  Rectangle {
    anchors.fill: parent
    visible: root.editing
    radius: field.radius
    color: Shell.PanelStyle.controlHover
    TextInput {
      id: input
      objectName: "connectionNameInput"
      x: 20; height: parent.height; width: actions.x - x - 8
      verticalAlignment: TextInput.AlignVCenter
      clip: true; selectByMouse: true
      color: Shell.Theme.colors.text
      selectionColor: Shell.PanelStyle.accent
      selectedTextColor: Shell.PanelStyle.accentText
      font.family: Shell.Theme.fontFamily; font.pixelSize: 15
      Accessible.name: root.adding ? "New profile name" : field.title
      onAccepted: root.submit()
      HoverHandler { cursorShape: Qt.IBeamCursor }
      Text {
        visible: !input.text
        anchors.verticalCenter: parent.verticalCenter
        text: root.adding ? "Enter a profile name" : "Enter a connection name"
        font: input.font; color: input.color; opacity: 0.5
      }
    }
    Row {
      id: actions
      anchors.right: parent.right; anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      Action {
        objectName: "saveConnectionName"
        accessibleName: root.adding ? "Create profile" : "Save connection name"
        iconSource: Qt.resolvedUrl("../../assets/installs/check.svg")
        enabled: !!root.draft
        onClicked: root.submit()
      }
      Action {
        objectName: "cancelConnectionName"
        accessibleName: root.adding ? "Cancel adding profile" : "Cancel rename"
        iconSource: Qt.resolvedUrl("../../assets/wifi/close.svg")
        onClicked: root.finish()
      }
    }
  }
  component Action: Shell.IconButton {
    width: 40; height: 40
    iconWidth: 20; iconHeight: 20
    activeFocusOnTab: enabled
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: clicked()
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    opacity: enabled ? 1 : 0.35
    Rectangle {
      anchors.fill: parent; z: -1; radius: 8
      color: parent.hovered || parent.activeFocus ? Shell.PanelStyle.controlHover : "transparent"
    }
  }
}
