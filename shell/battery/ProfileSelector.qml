pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "." as Battery
import ".." as Shell
import "../settings" as Settings

Item {
  id: root

  implicitWidth: 56
  implicitHeight: 143

  readonly property Region blurRegion: Region {
    item: root.enabled && root.opacity > Shell.PanelStyle.blurRevealOpacity ? body : null
    radius: body.radius
  }

  Rectangle {
    anchors.horizontalCenter: parent.horizontalCenter
    width: 16
    height: 5
    topLeftRadius: 2
    topRightRadius: 2
    color: Settings.Style.menuControl
  }

  Rectangle {
    id: body
    y: 7
    width: root.width
    height: 136
    radius: Settings.Style.radius
    color: Settings.Style.menuControl

    MouseArea { anchors.fill: parent }

    Column {
      anchors.centerIn: parent

      Repeater {
        model: Battery.State.profiles

        delegate: Battery.ProfileIcon {
          id: button
          Text {
            id: label
            x: -16 - width
            y: (button.height + metrics.capitalHeight) / 2 - baselineOffset
            text: button.modelData.name
            color: button.accent
            opacity: button.highlighted ? 0.7 : 0
            font.family: Shell.Theme.titleFontFamily
            font.styleName: "Book"
            font.pixelSize: 20
            FontMetrics { id: metrics; font: label.font }
          }
        }
      }
    }
  }
}
