import QtQuick
import "../WorkspaceGrid.js" as Grid
import Quickshell
import Quickshell.Wayland
import "." as Overview
import ".." as Shell

// Theme-reactive Pond live window preview card using ScreencopyView.
Rectangle {
  id: card

  property var windowData: ({})
  property bool selected: false
  property bool showWorkspaceBadge: true
  property bool compact: false
  property bool hero: false
  signal activated()
  signal closeRequested()

  readonly property var waylandToplevel: Overview.State.waylandToplevelFor(windowData ? windowData.address : "")
  readonly property var appInfo: Shell.NiriMsg._appInfo(windowData ? (windowData.appId || "") : "")
  readonly property bool hovered: cardMouse.containsMouse
  readonly property color accentColor: Shell.Theme.colors.accent
  readonly property color textColor: Shell.Theme.colors.text
  readonly property color accentInk: Shell.Theme.colors.dismissGlyph
  readonly property color surfaceColor: Shell.Theme.colors.menuSurface
  readonly property color borderColor: Shell.Theme.colors.panelBorder

  width: compact ? 236 : (hero ? 360 : 292)
  height: compact ? 174 : (hero ? 248 : 206)
  radius: hero ? 18 : 14
  scale: selected ? 1.025 : (hovered ? 1.015 : 1.0)
  color: selected
      ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.22)
      : hovered
        ? Qt.rgba(surfaceColor.r, surfaceColor.g, surfaceColor.b, 0.92)
        : Qt.rgba(surfaceColor.r, surfaceColor.g, surfaceColor.b, 0.78)
  border.width: selected ? 2 : 1
  border.color: selected
      ? accentColor
      : hovered
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.72)
        : borderColor

  Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
  Behavior on color { ColorAnimation { duration: 120 } }
  Behavior on border.color { ColorAnimation { duration: 120 } }

  // Subtle top glass edge highlight
  Rectangle {
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, parent.radius - 1)
    color: "transparent"
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, card.selected || card.hovered ? 0.14 : 0.06)
  }

  // Live window screencopy preview frame
  Rectangle {
    id: previewFrame
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.margins: card.hero ? 10 : 8
    height: card.height - (card.hero ? 58 : 52)
    radius: card.hero ? 11 : 9
    color: Shell.Theme.colors.backSurface
    clip: true
    border.width: 1
    border.color: Shell.Theme.colors.outline

    ScreencopyView {
      id: liveView
      anchors.centerIn: parent
      constraintSize: Qt.size(previewFrame.width, previewFrame.height)
      captureSource: card.waylandToplevel
      // Keep idle capture off once a frame is cached; briefly stay live only while
      // visible and waiting for a brand-new window's very first frame.
      live: Overview.State.visible && card.waylandToplevel !== null && !hasContent
      visible: hasContent
    }

    Timer {
      id: captureSettle
      interval: 120
      onTriggered: if (Overview.State.visible && card.waylandToplevel) liveView.captureFrame()
    }

    Connections {
      target: card
      function onWaylandToplevelChanged() {
        if (Overview.State.visible && card.waylandToplevel) {
          liveView.captureFrame();
          captureSettle.restart();
        }
      }
      function onWindowDataChanged() {
        if (Overview.State.visible && card.waylandToplevel && card.windowData && card.windowData.isFocused)
          captureSettle.restart();
      }
    }

    Connections {
      target: Overview.State
      function onVisibleChanged() {
        if (Overview.State.visible && card.waylandToplevel) {
          liveView.captureFrame();
          captureSettle.restart();
        } else {
          captureSettle.stop();
        }
      }
    }

    Component.onCompleted: {
      if (Overview.State.visible && card.waylandToplevel) {
        liveView.captureFrame();
        captureSettle.restart();
      }
    }

    // Fallback when window hasn't painted a frame yet
    Column {
      anchors.centerIn: parent
      spacing: 8
      visible: !liveView.hasContent

      Image {
        anchors.horizontalCenter: parent.horizontalCenter
        width: card.hero ? 48 : 38
        height: card.hero ? 48 : 38
        source: card.appInfo ? card.appInfo.iconSource : ""
        sourceSize: Qt.size(48, 48)
        smooth: true
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: card.windowData ? (card.windowData.appId || "Window") : ""
        font.family: Shell.Theme.fontFamily
        font.pixelSize: 12
        color: card.textColor
        opacity: 0.65
      }
    }

    // Workspace pill (top-left of thumbnail)
    Rectangle {
      visible: card.showWorkspaceBadge && card.windowData && card.windowData.workspaceId > 0
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.margins: 7
      height: 21
      width: wsBadgeText.implicitWidth + 12
      radius: 7
      color: Qt.rgba(card.surfaceColor.r, card.surfaceColor.g, card.surfaceColor.b, 0.86)
      border.width: 1
      border.color: card.borderColor

      Text {
        id: wsBadgeText
        anchors.centerIn: parent
        text: "WS " + Grid.label(card.windowData?.workspaceId)
        font.family: Shell.Theme.plexFontFamily
        font.pixelSize: 10
        font.weight: Font.DemiBold
        color: card.textColor
      }
    }

    // Focused pill (bottom-left if active window)
    Rectangle {
      visible: card.windowData && card.windowData.isFocused
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.margins: 7
      height: 19
      width: activeBadgeText.implicitWidth + 10
      radius: 6
      color: card.accentColor

      Text {
        id: activeBadgeText
        anchors.centerIn: parent
        text: "Active"
        font.family: Shell.Theme.fontFamily
        font.pixelSize: 10
        font.weight: Font.Bold
        color: card.accentInk
      }
    }

    // Hover close button (top-right)
    Rectangle {
      id: closeBtn
      visible: card.hovered || closeMouse.containsMouse
      z: 5
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: 7
      width: 24
      height: 24
      radius: 7
      color: closeMouse.containsMouse ? Shell.Theme.colors.closeHover : Shell.Theme.colors.closeFill
      border.width: 1
      border.color: closeMouse.containsMouse ? Shell.Theme.colors.closeHoverBorder : Shell.Theme.colors.closeBorder

      Text {
        anchors.centerIn: parent
        text: "×"
        font.family: Shell.Theme.fontFamily
        font.pixelSize: 15
        font.weight: Font.Bold
        color: closeMouse.containsMouse ? Shell.Theme.colors.closeHoverGlyph : Shell.Theme.colors.closeGlyph
      }

      MouseArea {
        id: closeMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
          mouse.accepted = true;
          card.closeRequested();
        }
      }
    }
  }

  // Footer: App icon + window title
  Row {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: card.hero ? 12 : 10
    anchors.rightMargin: card.hero ? 12 : 10
    anchors.bottomMargin: card.hero ? 11 : 9
    height: 26
    spacing: 8

    Image {
      anchors.verticalCenter: parent.verticalCenter
      width: 18
      height: 18
      source: card.appInfo ? card.appInfo.iconSource : ""
      sourceSize: Qt.size(18, 18)
      smooth: true
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - 26
      elide: Text.ElideRight
      text: card.windowData ? (card.windowData.title || card.windowData.appId || "Untitled") : ""
      font.family: Shell.Theme.fontFamily
      font.pixelSize: card.hero ? 13 : 12
      font.weight: card.selected ? Font.DemiBold : Font.Medium
      color: card.textColor
    }
  }

  MouseArea {
    id: cardMouse
    anchors.fill: parent
    z: 1
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    onClicked: mouse => {
      if (mouse.button === Qt.MiddleButton)
        card.closeRequested();
      else
        card.activated();
    }
  }
}
