pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import ".." as Shell
import "../screenshot" as Screenshot

Shell.CardStack {
  id: root
  required property int maximumHeight
  readonly property int count: Screenshot.State.count
  pageComponents: ({drawer: gallery})
  onCountChanged: if (!count && opened) closeAll()
  onPanelOpened: forceActiveFocus()
  Keys.onEscapePressed: closeAll()

  Component {
    id: gallery

    Item {
      property var stackController
      property bool interactive: true
      implicitHeight: Math.min(root.maximumHeight - 22,
          grid.y + Math.min(4, Math.max(1, Math.ceil(root.count / 2))) * grid.cellHeight)

      Text {
        x: 20
        y: 19
        text: "Screenshots"
        color: Shell.Theme.colors.text
        font.family: Shell.Theme.titleFontFamily
        font.pixelSize: 20
      }

      Text {
        anchors.right: parent.right
        anchors.rightMargin: 22
        y: 21
        text: "Clear all"
        color: Shell.Theme.colors.text
        opacity: clearHover.hovered ? 1 : 0.6
        font.family: Shell.Theme.fontFamily
        font.weight: Font.Medium
        font.pixelSize: 13
        Accessible.role: Accessible.Button
        Accessible.name: "Clear all screenshots from the sidebar"
        Accessible.onPressAction: Screenshot.State.clear()
        Behavior on opacity { Shell.HoverAnimation {} }
        HoverHandler { id: clearHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { margin: 8; onTapped: Screenshot.State.clear() }
      }

      GridView {
        id: grid
        x: 8
        y: 68
        width: Shell.PanelStyle.width - x
        height: parent.height - y - 8
        cellWidth: width / 2
        cellHeight: 106
        currentIndex: -1
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: ScriptModel { values: Screenshot.State.paths }
        delegate: Screenshot.Preview {
          required property string modelData
          filePath: modelData
          width: grid.cellWidth - 8
          height: grid.cellHeight - 8
        }
        Shell.ScrollWheel { view: grid }
        Controls.ScrollBar.vertical: Controls.ScrollBar {
          anchors.right: parent.right
          anchors.rightMargin: 3
          width: 2
          padding: 0
          policy: size < 1 ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
          contentItem: Rectangle { radius: 2; color: Qt.alpha(Shell.Theme.colors.text, 0.32) }
          background: null
        }
      }

      Shell.ScrollShade { view: grid; x: 0; y: grid.y; width: parent.width }
    }
  }
}
