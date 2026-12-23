pragma ComponentBehavior: Bound
import QtQuick
import "." as Monitor
import ".." as Shell

Shell.Card {
  id: root
  required property bool opened
  required property bool compact
  signal clicked()
  readonly property var stats: Monitor.State.metrics
  readonly property bool narrow: width < 125
  readonly property var cards: stats.gpus ?? []
  readonly property var dedicated: cards.find(gpu => gpu.vramTotal > 0 && gpu.vram != null)
  readonly property bool hasVram: !!dedicated
  readonly property int count: compact ? 1 : cards.length + 2
  readonly property bool footer: !narrow && (stats.ssd != null || hasVram)
  readonly property int fullHeight: narrow ? (cards.length + 2) * 48
      : 48 + (cards.length + 2) * 32 + (footer ? 30 : 0)
  implicitHeight: compact ? 48 : fullHeight
  onYChanged: if (visible) blurRegion.changed()
  Component.onCompleted: Monitor.State.cards = Monitor.State.cards.concat([root])
  Component.onDestruction: Monitor.State.cards = Monitor.State.cards.filter(card => card !== root)
  Accessible.role: Accessible.Button
  Accessible.name: "System monitor"
  Accessible.onPressAction: clicked()
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
  Label {
    x: 12
    y: 13
    visible: !root.narrow && !root.compact
    font.pixelSize: 10
    font.weight: Font.DemiBold
    font.letterSpacing: 0.6
    opacity: 0.8
    text: "SYSTEM MONITOR"
  }
  Repeater {
    model: root.count
    delegate: Item {
      id: row
      required property int index
      readonly property var card: root.cards[index - 1]
      readonly property int kind: index === 0 ? 0 : card ? 1 : 2
      readonly property var value: index === 0 ? root.stats.cpu : card ? card.gpu
          : root.stats.total ? root.stats.used * 100 / root.stats.total : null
      readonly property string detail: {
        if (card) return card.vendor;
        if (index === 0) return root.compact || root.stats.cpuTemp == null ? "CPU"
            : Math.round(root.stats.cpuTemp) + "°C";
        return root.stats.total ? (root.stats.used / 1048576).toFixed(1)
            + "/" + Math.round(root.stats.total / 1048576) + "G" : "RAM";
      }
      opacity: card?.asleep ? 0.65 : 1
      width: root.width
      height: root.narrow || root.compact ? 48 : 32
      y: root.narrow || root.compact ? 48 * index : 35 + 32 * index
      HardwareIcon {
        kind: row.kind
        visible: !root.narrow || !row.card
        x: root.narrow ? (parent.width - width) / 2 : 12
        y: root.narrow ? 6 : (parent.height - height) / 2
      }
      Label {
        visible: root.narrow && !!row.card
        width: parent.width
        y: 7
        font.pixelSize: 10
        horizontalAlignment: Text.AlignHCenter
        text: row.card?.vendor ?? ""
      }
      Label {
        visible: !root.narrow
        x: 32
        width: parent.width - 88
        height: parent.height
        numeric: true
        horizontalAlignment: Text.AlignRight
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 9
        text: row.detail
      }
      Label {
        visible: !root.narrow
        x: parent.width - 50
        height: parent.height
        text: "·"
        opacity: 0.6
      }
      Label {
        x: root.narrow ? 0 : parent.width - 44
        y: root.narrow ? 24 : 0
        height: root.narrow ? 18 : parent.height
        width: root.narrow ? parent.width : 32
        horizontalAlignment: root.narrow ? Text.AlignHCenter : Text.AlignRight
        numeric: true
        font.pixelSize: row.card?.asleep ? 10 : 12
        text: row.card?.asleep ? "Sleep" : Monitor.State.percent(row.value)
      }
    }
  }
  Row {
    x: 11
    y: 41 + root.count * 32
    visible: !root.compact && !root.narrow && root.stats.ssd != null
    spacing: 3
    HardwareIcon { kind: 3; scale: 0.82 }
    Label {
      height: 18
      text: Math.round(root.stats.ssd ?? 0) + "°C"
      numeric: true
      opacity: 0.8
      font.pixelSize: 10
    }
  }
  Row {
    anchors.right: parent.right
    anchors.rightMargin: 12
    y: 41 + root.count * 32
    visible: !root.compact && !root.narrow && root.hasVram
    spacing: 3
    HardwareIcon { kind: 1; scale: 0.82 }
    Label {
      height: 18
      text: ((root.dedicated?.vram ?? 0) / 1024).toFixed(1) + "/" + Math.round((root.dedicated?.vramTotal ?? 0) / 1024) + "G"
      numeric: true
      opacity: 0.8
      font.pixelSize: 10
    }
  }
}
