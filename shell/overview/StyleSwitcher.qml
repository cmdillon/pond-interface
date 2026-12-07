import QtQuick
import "." as Overview
import ".." as Shell

// Compact theme-reactive segmented switcher for Overview's 3 Pond styles.
Rectangle {
  id: root

  readonly property color accentColor: Shell.Theme.colors.accent
  readonly property color textColor: Shell.Theme.colors.text
  readonly property color accentInk: Shell.Theme.colors.dismissGlyph

  implicitWidth: row.implicitWidth + 10
  implicitHeight: 36
  width: implicitWidth
  height: implicitHeight
  radius: 11
  color: Shell.Theme.colors.drawerFill
  border.width: 1
  border.color: Shell.Theme.colors.panelBorder

  Row {
    id: row
    anchors.centerIn: parent
    spacing: 4

    Repeater {
      model: [
        { id: "gallery", label: "Gallery" },
        { id: "stage",   label: "Stage"   },
        { id: "split",   label: "Split"   }
      ]
      delegate: Rectangle {
        required property var modelData
        readonly property bool active: Overview.State.overviewStyle === modelData.id
        height: 28
        width: pillLabel.implicitWidth + 18
        radius: 8
        color: active ? root.accentColor
            : pillMouse.containsMouse ? Shell.Theme.colors.drawerHover : "transparent"

        Behavior on color { ColorAnimation { duration: 120 } }

        Text {
          id: pillLabel
          anchors.centerIn: parent
          text: modelData.label
          font.family: Shell.Theme.fontFamily
          font.pixelSize: 12
          font.weight: active ? Font.DemiBold : Font.Medium
          color: active ? root.accentInk : root.textColor
          opacity: active ? 1.0 : 0.84
        }

        MouseArea {
          id: pillMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: Overview.State.setStyle(modelData.id)
        }
      }
    }
  }
}
