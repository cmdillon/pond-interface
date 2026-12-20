import QtQuick
import QtQuick.Effects
import QtQuick.Templates as T
import "." as Settings
import ".." as Shell

// Pages retain their own viewport and focus while deeper pages are open.
FocusScope {
  id: root
  default property alias content: body.contentItem.data
  property alias overlay: overlays.data
  property alias scrollItem: body
  property string title
  property real titleOpacity: 1
  property real bodyTop: 82
  property real contentHeight: 0
  property bool roundedContent: false
  property bool document: false
  property bool navigationEnabled: true
  property var backAction: () => Settings.State.back()
  readonly property real availableHeight: T.StackView.view?.maximumPageHeight ?? 900
  readonly property int radius: 32

  implicitWidth: 580
  implicitHeight: Math.min(contentHeight + bodyTop, availableHeight)
  enabled: T.StackView.status === T.StackView.Active || T.StackView.status === T.StackView.Activating

  Flickable {
    id: body
    objectName: "settingsModalScroll"
    x: 0; y: root.bodyTop
    width: parent.width
    height: Math.max(0, root.implicitHeight - y)
    contentHeight: root.contentHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height
    Shell.ScrollWheel { view: body }
    layer.enabled: root.roundedContent
    layer.smooth: true
    layer.effect: MultiEffect {
      autoPaddingEnabled: false
      maskEnabled: true
      maskThresholdMin: 0.5
      maskSpreadAtMin: 1.0
      maskSource: ShaderEffectSource {
        sourceItem: Rectangle {
          width: body.width; height: body.height
          radius: root.radius
          color: Shell.Theme.colors.text
          antialiasing: true
        }
      }
    }
  }
  Item { id: overlays; anchors.fill: parent; z: 6 }
}
