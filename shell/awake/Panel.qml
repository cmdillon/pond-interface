pragma ComponentBehavior: Bound
import QtQuick
import ".."
import "../settings/system" as System

CardStack {
  pageComponents: ({drawer: durations, custom: customDuration})

  Component {
    id: durations
    DeviceList {
      id: drawer
      title: "Keep Awake"
      // Zero is the status row, -1 is indefinite, -2 opens the custom card.
      devices: [0, 15, 30, 60, 120, 240, -1, -2]
      viewportHeight: listTop + devices.length * PanelStyle.rowHeight + 8
      headerControl: Component {
        Toggle {
          trackAlpha: PanelStyle.drawerToggleAlpha
          checked: System.Idle.keepAwake
          enabled: drawer.interactive
          onToggled: System.Idle.toggleKeepAwake()
        }
      }
      deviceDelegate: Component {
        Rectangle {
          id: row
          required property int modelData
          readonly property bool status: modelData === 0
          readonly property bool custom: modelData === -2
          readonly property bool selected: !status && modelData === System.Idle.durationMinutes
          width: PanelStyle.rowWidth
          height: PanelStyle.rowHeight
          radius: PanelStyle.rowRadius
          color: pointer.containsMouse ? PanelStyle.drawerRowHover : "transparent"
          Behavior on color { ColorAnimation { duration: PanelStyle.controlDuration } }

          Image {
            visible: row.status
            x: 12; y: 12; width: 20; height: 20
            source: "../assets/keep-awake.svg"
          }
          Text {
            id: label
            x: row.status ? 40 : 12
            anchors.verticalCenter: parent.verticalCenter
            text: row.status ? System.Idle.statusText
                : row.custom ? "Custom duration"
                : row.modelData === -1 ? "Until turned off"
                : row.modelData < 60 ? row.modelData + " minutes"
                : System.Idle.label(row.modelData * 60)
            color: Theme.colors.text
            font.family: Theme.fontFamily
            font.weight: Font.Medium
            font.pixelSize: 13
          }
          Text {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: row.status ? (System.Idle.timed ? "+15 min" : "")
                : row.custom ? "›" : row.selected ? "✓" : ""
            color: Theme.colors.text
            opacity: 0.85
            font.family: Theme.fontFamily
            font.pixelSize: row.status ? 13 : 19
          }
          Rectangle {
            visible: row.status
            x: 12; y: parent.height - 1
            width: PanelStyle.fieldWidth; height: 1
            color: PanelStyle.outline
          }
          MouseArea {
            id: pointer
            anchors.fill: parent
            enabled: drawer.interactive && (!row.status || System.Idle.timed)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.activate()
          }
          function activate() {
            if (!pointer.enabled) return;
            if (status) System.Idle.extendKeepAwake();
            else if (custom) drawer.stackController.push("custom", null);
            else System.Idle.setKeepAwake(modelData);
          }
          Accessible.role: pointer.enabled ? Accessible.Button : Accessible.StaticText
          Accessible.name: status && System.Idle.timed ? "Extend by 15 minutes" : label.text
          Accessible.onPressAction: row.activate()
        }
      }
    }
  }

  Component { id: customDuration; CustomDuration {} }
}
