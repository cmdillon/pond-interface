pragma ComponentBehavior: Bound
import QtQuick
import "." as Monitor
import ".." as Shell

Shell.Card {
  id: root
  property bool opened: false
  readonly property var stats: Monitor.State.metrics
  property real progress: opened ? 1 : 0
  property double clock: Date.now()
  function open() { opened = true; }
  function closeAll() { opened = false; }
  function number(value, suffix) { return value == null ? "" : Math.round(value) + suffix; }

  width: 378
  height: body.height + 16
  visible: opened || progress > 0
  opacity: progress
  Behavior on progress { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
  onYChanged: if (visible) blurRegion.changed()
  onVisibleChanged: {
    blurRegion.changed();
    if (visible) {
      clock = Date.now();
      forceActiveFocus();
    }
  }
  Keys.onEscapePressed: closeAll()

  // One shared scroll clock drives all visible history traces in lockstep.
  Timer {
    running: root.visible
    interval: 50
    repeat: true
    onTriggered: root.clock = Date.now()
  }

  Column {
    id: body
    x: 17
    width: root.width - 34
    History {
      width: parent.width
      metric: "cpu"
      clock: root.clock
      panelVisible: root.visible
      graphColor: Shell.Theme.colors.cpuGraph
      readings: [root.number(root.stats.cpuTemp, "°C"),
          root.stats.ghz == null ? "" : root.stats.ghz.toFixed(2) + " GHz",
          root.number(root.stats.cpuPower, " W")]
    }
    Repeater {
      model: root.stats.gpus?.length ?? 0
      delegate: History {
        required property int index
        readonly property var card: root.stats.gpus?.[index] ?? ({})
        readonly property string memory: {
          if (card.vramTotal > 0 && card.vram != null)
            return "VRAM " + (card.vram / 1024).toFixed(1) + "/" + Math.round(card.vramTotal / 1024) + " GB";
          if (card.ramMin != null) return "Shared RAM ≥ " + card.ramMin + " MiB";
          return "";
        }
        width: body.width
        metric: card.slot ?? ""
        clock: root.clock
        panelVisible: root.visible
        graphColor: card.vendor === "NVIDIA" ? Shell.Theme.colors.nvidiaGraph : Shell.Theme.colors.gpuGraph
        title: card.name ?? "GPU"
        usage: card.gpu
        display: !!card.display
        asleep: !!card.asleep
        readings: [root.number(card.gpuTemp, "°C"),
            card.gpuMHz > 0 ? root.number(card.gpuMHz, " MHz") : "",
            root.number(card.gpuPower, " W"), memory]
      }
    }
    Item {
      width: parent.width
      height: 90
      readonly property real fraction: root.stats.total ? root.stats.used / root.stats.total : 0
      HardwareIcon { kind: 2; y: 13 }
      Label { x: 26; y: 13; height: 18; font.pixelSize: 11; font.weight: Font.DemiBold; text: "MEMORY" }
      Label {
        y: 13
        anchors.right: parent.right
        numeric: true
        font.pixelSize: 14
        text: Monitor.State.percent(root.stats.total ? parent.fraction * 100 : null)
      }
      Rectangle {
        y: 40
        width: parent.width
        height: 5
        radius: 3
        color: Qt.alpha(Shell.Theme.sidebarForeground, 0.18)
        Rectangle {
          width: parent.width * parent.parent.fraction
          height: parent.height
          radius: 3
          color: Shell.Theme.colors.memoryBar
        }
      }
      Label {
        y: 56
        numeric: true
        text: root.stats.total ? (root.stats.used / 1048576).toFixed(1) + " GB used" : ""
      }
      Label {
        y: 56
        anchors.right: parent.right
        numeric: true
        text: root.stats.total ? ((root.stats.total - root.stats.used) / 1048576).toFixed(1) + " GB available" : ""
      }
      Rectangle { width: parent.width; height: 1; y: parent.height - 1; color: Shell.Theme.sidebarDivider }
    }
    Item { width: 1; height: 7 }
    Processes { width: parent.width; opened: root.opened }
  }
}
