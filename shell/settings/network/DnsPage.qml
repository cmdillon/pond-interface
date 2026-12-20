pragma ComponentBehavior: Bound
import QtQuick
import "." as Network
import ".." as Settings
import "../.." as Shell

Settings.Page {
  id: root
  objectName: "dnsPanel"
  required property string uuid
  required property var details
  readonly property var profile: Network.State.rows.find(r => r.uuid === uuid)
  property var selector: null
  property real menuCenter
  title: "DNS"
  bodyTop: 84
  contentHeight: fields.height + 30
  backAction: () => {
    if (selector) { closeMenu(); return; }
    Network.State.error = "";
    Settings.State.back();
  }
  function closeMenu() {
    if (selector) selector.forceActiveFocus();
    selector = null;
  }
  Connections {
    target: Network.State
    function onErrorChanged() { if (Network.State.error) root.scrollItem.contentY = 0; }
    function onCompleted(operation, uuid, result) {
      if (root.enabled && operation === "dns" && uuid === root.uuid) Settings.State.back();
    }
  }
  overlay: [
    MouseArea {
      anchors.fill: parent
      visible: !!root.selector
      onClicked: root.closeMenu()
      onWheel: event => { event.accepted = true; }
    },
    Loader {
      active: !!root.selector
      x: root.width - width - 38
      y: Math.max(48, Math.min(root.menuCenter - height / 2, root.height - height - 18))
      onLoaded: item.forceActiveFocus()
      sourceComponent: Component {
        Settings.Dropdown {
          objectName: "networkDropdown"
          width: 232
          maximumHeight: Math.max(56, root.height - 66)
          options: root.selector?.options || []
          currentValue: root.selector?.current || ""
          onDismissed: root.closeMenu()
          onSelected: value => {
            const field = root.selector;
            root.closeMenu();
            Network.State.error = "";
            field.selected(value);
          }
        }
      }
    }
  ]
  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 8
    Settings.Note {
      visible: !!text
      text: Network.State.error || (Network.State.busy ? "Working…" : "")
      color: Network.State.error ? Shell.Theme.colors.errorText : Shell.Theme.colors.text
      opacity: 1
    }
    Network.Dns {
      width: parent.width
      uuid: root.uuid
      profileName: root.profile?.name || ""
      initial: root.details
      onChoose: field => {
        root.menuCenter = field.mapToItem(root, 0, field.height / 2).y;
        root.selector = field;
      }
      onApply: request => Network.State.execute("dns", root.uuid, "", request)
      onCancel: root.backAction()
    }
  }
}
