pragma ComponentBehavior: Bound

import QtQuick
import ".." as Shell
import "../WorkspaceGrid.js" as Grid

// Fit nearby workspaces while keeping the four neighbors in view. The full
// window list below stays available for jumps beyond the viewport.
Shell.Card {
  id: root
  required property real collapseProgress
  required property string outputName
  signal selected(int workspaceId)

  readonly property var spaces: Shell.NiriMsg.workspaces
  readonly property var active: spaces.find(w => w.output === outputName && w.isActive)
  readonly property int cx: active ? Grid.column(active.id) : 0
  readonly property int cy: active ? Grid.row(active.id) : 0
  readonly property var occupiedSpaces: spaces.filter(w => w.output === outputName
      && (w.hasWindows || w.isActive))
  readonly property bool compact: Shell.Theme.collapseWidth(collapseProgress) >= 1
  readonly property int columns: compact ? 3 : 9
  readonly property int rows: !compact && occupiedSpaces.some(w => Math.abs(Grid.row(w.id) - cy) >= 2) ? 5 : 3
  readonly property int centerX: compact ? cx : center(cx, 4, Grid.column)
  readonly property int centerY: compact ? cy : center(cy, Math.floor(rows / 2), Grid.row)

  function center(current, radius, coordinate) {
    let first = current - 1, last = current + 1;
    for (const ws of occupiedSpaces) {
      first = Math.min(first, coordinate(ws.id));
      last = Math.max(last, coordinate(ws.id));
    }
    if (last - first > radius * 2) return current;
    return Math.round((first + last) / 2);
  }

  readonly property int pitch: compact ? 14 : 16
  height: !active ? 0 : compact ? width : rows * pitch + 8
  visible: height > 0

  Repeater {
    model: root.columns * root.rows

    delegate: MouseArea {
      id: tile
      required property int index
      readonly property int dx: index % root.columns - Math.floor(root.columns / 2)
      readonly property int dy: Math.floor(index / root.columns) - Math.floor(root.rows / 2)
      readonly property int wsId: Grid.cell(root.centerX + dx, root.centerY + dy)
      readonly property var ws: root.spaces.find(w => w.id === wsId)
      readonly property bool current: wsId === root.active?.id
      readonly property bool occupied: !!ws?.hasWindows || current

      x: (root.width - width) / 2 + dx * width
      y: (root.height - height) / 2 + dy * height
      width: root.pitch
      height: root.pitch
      visible: wsId > 0 && (!ws || ws.output === root.outputName)
          && (root.compact || occupied
              || Math.abs(root.centerX + dx - root.cx) + Math.abs(root.centerY + dy - root.cy) === 1)
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.selected(wsId)

      Rectangle {
        anchors.centerIn: parent
        width: !tile.occupied ? Shell.Theme.workspacePlaceholderDotSize
            : tile.current || tile.containsMouse ? 10 : 7
        height: width
        radius: width / 2
        color: !tile.occupied ? Shell.Theme.workspacePlaceholderColor
            : tile.current || tile.containsMouse ? Shell.Theme.sidebarForeground : "transparent"
        border.width: tile.occupied ? 1 : 0
        border.color: Shell.Theme.sidebarForeground
        visible: tile.occupied || !tile.containsMouse
      }

      Text {
        anchors.centerIn: parent
        visible: !tile.occupied && tile.containsMouse
        text: "+"
        font.pixelSize: 14
        color: Shell.Theme.sidebarForeground
      }
    }
  }
}
