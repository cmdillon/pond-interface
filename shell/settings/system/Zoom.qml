pragma ComponentBehavior: Bound
import QtQuick
import "." as System
import ".." as Settings

Settings.Modal {
  id: root
  objectName: "zoomPanel"
  title: "Screen zoom"; closeLabel: "Back to System"; bodyTop: 92
  contentHeight: fields.height + 30
  readonly property var zoom: System.State.zoom
  readonly property var rows: [
    {key: "sensitivity", title: "Zoom sensitivity", options: [25, 50, 75, 100, 150, 200].map(n => ({label: n + "%", value: n}))},
    {key: "maximum", title: "Maximum zoom", options: [2, 4, 8, 16, 40].map(n => ({label: n + "×", value: n}))},
    {key: "tracking", title: "Pointer tracking", options: [
      {label: "Follow pointer", value: "follow"},
      {label: "Move at screen edges", value: "edge"},
      {label: "Keep pointer centered", value: "center"}
    ]}
  ]
  property var dropdown: null
  property real dropdownCenter: 0
  onBackRequested: { if (dropdown) closeDropdown(); else Settings.State.back(); }
  Keys.onEscapePressed: backRequested()
  function closeDropdown() { dropdown = null; forceActiveFocus(); }
  function openDropdown(row, field) {
    dropdownCenter = field.mapToItem(root, 0, field.height / 2).y;
    dropdown = row;
    Qt.callLater(() => menu.item?.forceActiveFocus());
  }
  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 6
    enabled: !System.State.busy && !!root.zoom && !root.dropdown
    Settings.Field {
      objectName: "zoomEnabled"
      width: parent.width; toggle: true
      title: "Zoom with Super + Alt + Scroll"
      checked: !!root.zoom?.enabled
      opacity: root.dropdown ? 0.3 : 1
      onToggled: checked => System.State.setZoom("enabled", checked)
    }
    Repeater {
      model: root.rows
      delegate: Settings.Field {
        id: field
        required property var modelData
        objectName: "zoomField" + modelData.key
        width: fields.width
        title: modelData.title
        value: modelData.options.find(o => o.value === root.zoom?.[modelData.key])?.label ?? ""
        highlighted: root.dropdown?.key === modelData.key
        enabled: !!root.zoom?.enabled
        opacity: !root.zoom?.enabled || (root.dropdown && !highlighted) ? 0.3 : 1
        onClicked: root.openDropdown(modelData, field)
      }
    }
    Settings.Note {
      topPadding: 8
      text: !root.zoom?.enabled ? "Turn on screen zoom to magnify the area around the pointer."
          : System.State.continuousZoom
          ? "Scroll to zoom the display under the pointer. Press Super + Alt + 0 to reset it."
          : "The mouse wheel zooms in steps. Press Super + Alt + 0 to reset. Install or rebuild macos-zoom for smooth zoom and trackpad support."
    }
    Settings.Note { visible: !!System.State.error; text: System.State.error; color: "#ffb4ab" }
  }
  overlay: [
    MouseArea {
      anchors.fill: parent; visible: !!root.dropdown
      onClicked: root.closeDropdown()
      onWheel: event => { event.accepted = true; }
    },
    Loader {
      id: menu
      active: !!root.dropdown
      x: root.width - width - 38
      y: Math.max(8, Math.min(root.height - height - 8, root.dropdownCenter - height / 2))
      sourceComponent: Settings.Dropdown {
        objectName: "zoomDropdown"
        width: 224
        options: root.dropdown?.options ?? []
        currentValue: String(root.zoom?.[root.dropdown?.key])
        onDismissed: root.closeDropdown()
        onSelected: value => {
          const key = root.dropdown.key;
          root.closeDropdown();
          System.State.setZoom(key, key === "tracking" ? value : Number(value));
        }
      }
    }
  ]
}
