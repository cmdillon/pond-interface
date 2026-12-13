pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import "." as Monitor
import ".." as Shell

Item {
  id: root
  required property bool opened
  property var rows: []
  property var iconCache: ({})
  property string sortKey: "cpu"
  property bool descending: true
  readonly property bool gpu: !!Monitor.State.metrics.perGpu
  readonly property bool held: hover.hovered || list.moving || !list.atYBeginning
  readonly property string vendor: Monitor.State.metrics.gpus?.[0]?.vendor ?? ""
  readonly property string gpuHeading: vendor && vendor !== "GPU" ? vendor + " GPU" : "GPU"
  readonly property int nameWidth: width - columnWidth("cpu") - columnWidth("mem") - (gpu ? columnWidth("gpu") : 0)
  function columnWidth(key) { return key === "cpu" ? 54 : key === "gpu" ? 88 : 82; }
  function iconFor(name) {
    if (!name) return "";
    const cached = iconCache[name];
    if (cached !== undefined) return cached;
    const app = DesktopEntries.heuristicLookup(name);
    const icon = app?.icon || (name === "qs" ? "org.quickshell" : name.toLowerCase());
    const resolved = icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true);
    iconCache[name] = resolved;
    return resolved;
  }
  readonly property int first: Math.max(0, Math.round((list.contentY - list.originY) / 30))
  implicitHeight: 206

  function refresh(force) {
    if (!opened) return;
    const next = (Monitor.State.metrics.rows || []).slice();
    if (held && !force) {
      const order = new Map(rows.map((row, i) => [row.pid, i]));
      next.sort((a, b) => (order.get(a.pid) ?? Infinity) - (order.get(b.pid) ?? Infinity));
    } else {
      next.sort((a, b) => {
        const x = a[sortKey], y = b[sortKey];
        if (x == null || y == null) return Number(x == null) - Number(y == null);
        return (descending ? y - x : x - y) || a.pid - b.pid;
      });
    }
    rows = next;
  }

  function sortBy(key) {
    descending = sortKey !== key || !descending;
    sortKey = key;
    refresh(true);
    list.contentY = 0;
  }
  onOpenedChanged: {
    if (opened) refresh(true);
    else {
      list.contentY = 0;
      rows = [];
    }
  }
  Connections {
    target: Monitor.State
    function onMetricsChanged() {
      if (!root.opened) return;
      if (!root.gpu && root.sortKey === "gpu") root.sortKey = "cpu";
      root.refresh(false);
    }
  }

  Label {
    height: 28
    text: "PROCESSES"
    font.pixelSize: 11
    font.weight: Font.DemiBold
    font.letterSpacing: 0.5
  }
  Row {
    x: root.nameWidth
    Repeater {
      model: ["cpu", "gpu", "mem"]
      delegate: Label {
        id: heading
        required property string modelData
        visible: modelData !== "gpu" || root.gpu
        width: root.columnWidth(modelData)
        height: 28
        horizontalAlignment: Text.AlignRight
        font.pixelSize: 11
        opacity: root.sortKey === modelData || hit.containsMouse ? 1 : 0.72
        text: (modelData === "mem" ? "Memory" : modelData === "gpu"
            ? root.gpuHeading : "CPU")
            + (root.sortKey !== modelData ? "" : root.descending ? " ↓" : " ↑")
        Accessible.role: Accessible.Button
        Accessible.onPressAction: root.sortBy(modelData)
        MouseArea {
          id: hit
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.sortBy(heading.modelData)
        }
      }
    }
  }

  Flickable {
    id: list
    y: 31
    width: parent.width
    height: 150
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentHeight: root.rows.length * 30
    flickableDirection: Flickable.VerticalFlick
    onContentHeightChanged: if (contentY > Math.max(0, contentHeight - height)) returnToBounds()
    HoverHandler { id: hover }
    Shell.ScrollWheel { view: list }
    Controls.ScrollBar.vertical: Controls.ScrollBar {
      parent: root
      anchors.left: list.right
      anchors.leftMargin: 3
      anchors.top: list.top
      height: list.height
      width: 8
      active: hover.hovered || hovered || pressed || list.moving
      policy: Controls.ScrollBar.AsNeeded
    }
    // Keep the viewport stable as processes start and exit. A sixth delegate
    // covers the partially visible row during a scroll.
    Repeater {
      model: 6
      delegate: Rectangle {
        id: line
        required property int index
        readonly property int rowIndex: Math.max(0, Math.floor(list.contentY / 30)) + index
        y: rowIndex * 30
        visible: rowIndex < root.rows.length
        readonly property var entry: root.rows[rowIndex] ?? ({})
        readonly property string processName: entry.name || ""
        width: list.width
        height: 30
        radius: 6
        color: highlight.hovered ? Shell.Theme.sidebarHoverFill : "transparent"
        HoverHandler { id: highlight }
        Image {
          id: appIcon
          width: 17
          height: 17
          anchors.verticalCenter: parent.verticalCenter
          sourceSize: Qt.size(34, 34)
          source: root.iconFor(line.processName)
        }
        Rectangle {
          visible: appIcon.status !== Image.Ready
          width: 17
          height: 17
          radius: 5
          anchors.verticalCenter: parent.verticalCenter
          color: Qt.alpha(Shell.Theme.sidebarForeground, 0.14)
          Label {
            anchors.centerIn: parent
            font.pixelSize: 10
            text: line.processName.slice(0, 1).toUpperCase()
          }
        }
        Label {
          x: 24
          width: root.nameWidth - x
          height: parent.height
          elide: Text.ElideRight
          text: line.processName
        }
        Row {
          x: root.nameWidth
          Repeater {
            model: ["cpu", "gpu", "mem"]
            delegate: Label {
              required property string modelData
              readonly property var value: line.entry[modelData]
              visible: modelData !== "gpu" || root.gpu
              width: root.columnWidth(modelData)
              height: 30
              numeric: true
              horizontalAlignment: Text.AlignRight
              text: value == null ? "—" : modelData !== "mem" ? value.toFixed(1) + "%"
                  : value >= 1048576 ? (value / 1048576).toFixed(1) + " GB"
                  : Math.round(value / 1024) + " MB"
            }
          }
        }
      }
    }
  }
  Shell.ScrollShade { view: list; width: list.width; y: list.y }
  Shell.ScrollShade {
    view: list
    visible: !list.atYEnd
    rotation: 180
    width: list.width
    y: list.y + list.height - height
  }
  Label {
    anchors.bottom: parent.bottom
    font.pixelSize: 10
    opacity: 0.75
    text: root.rows.length ? (root.first + 1) + "–" + Math.min(root.first + 5, root.rows.length)
        + " of " + root.rows.length + " processes" : "Sampling…"
  }
  Label {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    font.pixelSize: 10
    opacity: 0.75
    text: root.held ? "Order held · Live values" : "Live · 2s"
  }
}
