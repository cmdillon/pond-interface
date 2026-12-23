import QtQuick
import ".."

Item {
  id: root
  property int bars: 3
  implicitWidth: 20
  implicitHeight: 20

  Image {
    // Same height as the lock glyph, and whole pixels at 125% scaling.
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    width: 18.4
    height: 13.6
    source: root.bars >= 3
        ? Qt.resolvedUrl("../assets/wifi/signal-3.svg")
        : root.bars === 2
          ? Qt.resolvedUrl("../assets/wifi/signal-2.svg")
          : Qt.resolvedUrl("../assets/wifi/signal-1.svg")
    sourceSize: Qt.size(46, 34)
    fillMode: Image.Stretch
    smooth: true
    antialiasing: true
  }
}
