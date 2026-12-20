pragma ComponentBehavior: Bound

import QtQuick
import ".." as Shell
import "../WorkspaceGrid.js" as Grid

// Keep the active workspace at the center of both map sizes.
Shell.Card {
  id: root
  required property real collapseProgress
  required property string outputName
  signal selected(int workspaceId)

  readonly property var spaces: Shell.NiriMsg.workspaces
  readonly property var spaceState: {
    const byId = {};
    let active = null;
    for (let i = 0; i < spaces.length; i++) {
      const w = spaces[i];
      byId[w.id] = w;
      if (w.output === outputName && w.isActive) active = w;
    }
    const centerY = active ? Grid.row(active.id) : 0;
    let distant = false;
    if (active) {
      for (let i = 0; i < spaces.length; i++) {
        const w = spaces[i];
        if (w.output === outputName && (w.hasWindows || w.isActive)
            && Math.abs(Grid.row(w.id) - centerY) >= 2) {
          distant = true;
          break;
        }
      }
    }
    return { byId: byId, active: active, centerX: active ? Grid.column(active.id) : 0, centerY: centerY, distant: distant };
  }
  readonly property var spaceById: spaceState.byId
  readonly property var active: spaceState.active
  readonly property int centerX: spaceState.centerX
  readonly property int centerY: spaceState.centerY
  readonly property bool compact: Shell.Theme.collapseWidth(collapseProgress) >= 1
  readonly property int columns: compact ? 3 : 9
  readonly property int rows: !compact && spaceState.distant ? 5 : 3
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
      readonly property var ws: root.spaceById[wsId] ?? null
      readonly property bool current: wsId === root.active?.id
      readonly property bool occupied: !!ws?.hasWindows || current

      x: (root.width - width) / 2 + dx * width
      y: (root.height - height) / 2 + dy * height
      width: root.pitch
      height: root.pitch
      visible: wsId > 0 && (!ws || ws.output === root.outputName)
          && (root.compact || occupied || Math.abs(dx) + Math.abs(dy) === 1)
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
