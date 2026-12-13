pragma ComponentBehavior: Bound
import QtQuick
import "." as Monitor
import ".." as Shell

Item {
  id: root
  required property string metric
  required property color graphColor
  required property var readings
  property double clock: Date.now()
  property bool panelVisible: true
  property string title: "CPU"
  property bool display: false
  property bool asleep: false
  property var usage: Monitor.State.metrics.cpu
  readonly property bool active: panelVisible && !asleep
  readonly property var history: Monitor.State.history
  readonly property real peak: {
    if (!active) return -1;
    const cutoff = Date.now() - Monitor.State.historyWindow;
    let best = -1;
    for (let i = 0; i < history.length; ++i) {
      const point = history[i];
      if (point.time < cutoff) continue;
      const val = point[metric];
      if (val != null && val > best) best = val;
    }
    return best;
  }
  readonly property var details: {
    if (!active) return [];
    const items = [];
    for (let i = 0; i < readings.length; ++i) {
      if (readings[i] !== "") items.push(readings[i]);
    }
    if (peak >= 0) items.push("Peak " + Monitor.State.percent(peak));
    return items;
  }
  readonly property real plotWidth: Math.max(1, width - 2)
  readonly property real pxPerMs: plotWidth / Monitor.State.historyWindow
  readonly property real extraPx: Math.ceil(pxPerMs * Monitor.State.sampleInterval * 3) + 4
  property double paintedEnd: 0
  readonly property double viewEnd: clock - Monitor.State.sampleInterval
  readonly property real scrollX: paintedEnd > 0 ? -(viewEnd - paintedEnd) * pxPerMs : 0
  readonly property var tip: {
    if (!active) return null;
    const points = history;
    if (!points.length) return null;
    const interval = Monitor.State.sampleInterval;
    const end = viewEnd;
    const r = plotWidth;
    const h = viewport.height;
    const win = Monitor.State.historyWindow;
    let last = null;
    for (let i = 0; i < points.length; ++i) {
      const point = points[i];
      const value = point[metric];
      if (last && point.time - last.time > 2.5 * interval) last = null;
      if (value == null) { last = null; continue; }
      let x = r * (1 + (point.time - end) / win);
      let y = 2 + (h - 4) * (1 - value / 100);
      if (x > r) {
        if (!last) return null;
        y = last.y + (y - last.y) * (r - last.x) / (x - last.x);
        x = r;
        return {x, y};
      }
      last = {time: point.time, x, y};
      if (x >= r) return {x, y};
    }
    return last ? {x: last.x, y: last.y} : null;
  }

  function repaintGraph() {
    if (!active || graph.width <= 0) return;
    graph.requestPaint();
  }

  onHistoryChanged: repaintGraph()
  onActiveChanged: if (active) repaintGraph()
  onWidthChanged: repaintGraph()
  onGraphColorChanged: repaintGraph()
  onScrollXChanged: if (active && (scrollX < -(extraPx - 4) || scrollX > 4)) repaintGraph()

  height: asleep ? 44 : 106
  HardwareIcon { kind: root.metric === "cpu" ? 0 : 1; y: 12 }
  Label {
    id: caption
    x: 26
    width: Math.min(implicitWidth, root.width - 140)
    elide: Text.ElideRight
    y: 12
    height: 18
    font.pixelSize: 11
    font.weight: Font.DemiBold
    text: root.title
  }
  Label {
    x: caption.x + caption.width + 10
    y: 12
    height: 18
    text: root.asleep ? "" : root.display ? "Display · 60s" : "60s"
    opacity: 0.75
    font.pixelSize: 11
  }
  Label {
    anchors.right: parent.right
    y: 12
    height: 18
    numeric: !root.asleep
    font.pixelSize: root.asleep ? 12 : 14
    opacity: root.asleep ? 0.75 : 1
    text: root.asleep ? "Sleeping" : Monitor.State.percent(root.usage)
  }
  Item {
    id: viewport
    visible: !root.asleep
    y: 34
    width: parent.width
    height: 38
    Item {
      id: clipBox
      width: root.plotWidth
      height: parent.height
      clip: true
      // Paint once per sample; scroll smoothly via GPU translation between samples.
      Canvas {
        id: graph
        x: root.scrollX
        width: clipBox.width + root.extraPx
        height: clipBox.height
        readonly property color ink: root.graphColor
        onAvailableChanged: if (available) root.repaintGraph()
        onPaint: {
          const ctx = getContext("2d");
          ctx.clearRect(0, 0, width, height);
          const points = root.history;
          const end = root.viewEnd;
          root.paintedEnd = end;
          if (!points.length) return;
          const interval = Monitor.State.sampleInterval;
          const right = root.plotWidth;
          const win = Monitor.State.historyWindow;
          const fill = ctx.createLinearGradient(0, 0, 0, height);
          fill.addColorStop(0, Qt.alpha(ink, 0.32));
          fill.addColorStop(1, Qt.alpha(ink, 0));
          ctx.strokeStyle = ink;
          ctx.lineWidth = 1.4;
          ctx.lineJoin = "round";
          ctx.fillStyle = fill;

          let start = 0, last = null;
          function finish() {
            if (!last) return;
            ctx.stroke();
            ctx.lineTo(last.x, height);
            ctx.lineTo(start, height);
            ctx.closePath();
            ctx.fill();
            last = null;
          }

          for (let i = 0; i < points.length; ++i) {
            const point = points[i];
            const value = point[root.metric];
            // Preserve real gaps such as a suspended GPU or a sleeping laptop.
            if (last && point.time - last.time > 2.5 * interval) finish();
            if (value == null) { finish(); continue; }
            let x = right * (1 + (point.time - end) / win);
            let y = 2 + (height - 4) * (1 - value / 100);
            if (x > width) {
              if (!last) break;
              y = last.y + (y - last.y) * (width - last.x) / (x - last.x);
              x = width;
            }
            if (!last) {
              ctx.beginPath();
              ctx.moveTo(x, y);
              start = x;
            } else {
              ctx.lineTo(x, y);
            }
            last = {time: point.time, x, y};
            if (x >= width) break;
          }
          finish();
        }
      }
    }
    Rectangle {
      visible: root.tip !== null && root.tip.x >= 0
      x: (root.tip?.x ?? 0) - 2
      y: (root.tip?.y ?? 0) - 2
      width: 4
      height: 4
      radius: 2
      color: root.graphColor
    }
  }
  Row {
    visible: !root.asleep
    y: 76
    width: parent.width
    spacing: root.details.length < 2 ? 0 : (width - labels.widthSum) / (root.details.length - 1)
    Repeater {
      id: labels
      model: 5
      readonly property real widthSum: {
        let sum = 0;
        const n = Math.min(count, root.details.length);
        for (let i = 0; i < n; ++i) sum += itemAt(i)?.implicitWidth ?? 0;
        return sum;
      }
      delegate: Label {
        required property int index
        visible: index < root.details.length
        numeric: true
        text: root.details[index] ?? ""
        font.pixelSize: 11
      }
    }
  }
  Rectangle { width: parent.width; height: 1; y: parent.height - 1; color: Shell.Theme.sidebarDivider }
}
