pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Quickshell.Widgets
import Pond.Screenshot.Native
import "." as Screenshot

Item {
  id: root
  required property string filePath
  property bool collapsed: false
  property bool dragging: false
  readonly property bool missing: thumbnail.status === Image.Error
  opacity: dragging ? 0 : 1

  ScreenshotDrag { id: nativeDrag }
  FileView { id: dragFile; blockLoading: true; preload: false }

  ClippingRectangle {
    anchors.fill: parent
    radius: 12
    color: "#333333"
    border { width: 1; color: "#24ffffff" }
    Image {
      id: thumbnail
      objectName: "screenshotThumbnail"
      anchors.fill: parent
      source: root.filePath ? "file://" + root.filePath.split("/").map(encodeURIComponent).join("/") : ""
      sourceSize: Qt.size(312, 224)
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: false
    }
    Rectangle {
      anchors.fill: parent
      color: "black"
      opacity: hover.hovered ? 0.5 : 0.1
      Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }
    Text {
      anchors.centerIn: parent
      visible: root.missing
      color: "white"
      text: root.collapsed ? "?" : "File unavailable"
      font { family: "Onest"; pixelSize: 12 }
    }
  }
  HoverHandler { id: hover }
  MouseArea {
    id: dragArea
    anchors.fill: parent
    property point pressPosition
    property bool started: false
    preventStealing: true
    enabled: !root.missing
    cursorShape: Screenshot.State.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
    onPressed: mouse => { pressPosition = Qt.point(mouse.x, mouse.y); started = false; }
    onClicked: if (root.collapsed && !started) Screenshot.State.copy(root.filePath)
    onPositionChanged: mouse => {
      if (!pressed || started || Math.hypot(mouse.x - pressPosition.x, mouse.y - pressPosition.y)
          < Qt.styleHints.startDragDistance || Screenshot.State.dragging) return;
      started = true;
      dragFile.path = root.filePath;
      const payload = Qt.btoa(dragFile.data());
      dragFile.path = "";
      if (!payload) return;
      Screenshot.State.dragging = root.dragging = true;
      nativeDrag.start(root, "data:image/png;base64," + payload, pressPosition);
      Screenshot.State.dragging = root.dragging = false;
    }
  }

  component ActionButton: Rectangle {
    id: button
    required property string label
    required property url iconSource
    signal activated
    width: 30
    height: 30
    radius: 15
    color: "white"
    opacity: hover.hovered && !root.collapsed ? 1 : 0
    enabled: opacity > 0 && !Screenshot.State.dragging
    scale: pointer.pressed ? 0.94 : pointer.containsMouse ? 34 / 30 : 1
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: activated()
    Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
    Image {
      anchors.centerIn: parent
      width: 14
      height: 14
      source: button.iconSource
      sourceSize: Qt.size(32, 32)
    }
    MouseArea {
      id: pointer
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: button.activated()
    }
  }
  ActionButton {
    objectName: "dismissScreenshot"
    x: 8
    y: 8
    label: "Remove from sidebar"
    iconSource: Qt.resolvedUrl("assets/close.svg")
    onActivated: Screenshot.State.dismiss(root.filePath)
  }
  ActionButton {
    objectName: "editScreenshot"
    anchors.horizontalCenter: parent.horizontalCenter
    y: 8
    visible: !root.missing
    label: "Edit screenshot"
    iconSource: Qt.resolvedUrl("assets/edit.svg")
    onActivated: Screenshot.State.edit(root.filePath)
  }
  ActionButton {
    objectName: "copyScreenshot"
    x: parent.width - width - 8
    y: 8
    visible: !root.missing
    label: "Copy screenshot"
    iconSource: Qt.resolvedUrl("assets/copy.svg")
    onActivated: Screenshot.State.copy(root.filePath)
  }
  Rectangle {
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.margins: 8
    width: 60
    height: 23
    radius: 12
    color: "#CBA6F7"
    visible: root.filePath !== "" && Screenshot.State.copiedPath === root.filePath && !root.collapsed
    Text {
      anchors.centerIn: parent
      text: "Copied"
      color: "#3D2C52"
      font { family: "Onest"; pixelSize: 12; weight: Font.Medium }
    }
  }
}
