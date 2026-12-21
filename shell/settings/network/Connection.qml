pragma ComponentBehavior: Bound
import QtQuick
import "." as Network
import ".." as Settings
import "../.." as Shell

Settings.Page {
  id: root
  objectName: "connectionPanel"
  required property string uuid
  required property var details
  property string notice
  property bool confirmingRemoval: false
  readonly property var profile: Network.State.rows.find(r => r.uuid === uuid)
  readonly property bool wireless: profile?.kind === "Wi-Fi"
  readonly property bool canRemove: profile?.state === ""
  onCanRemoveChanged: if (!canRemove) confirmingRemoval = false
  readonly property var live: details?.live || ({})
  title: "Connection"
  bodyTop: 84
  contentHeight: fields.height + 30
  backAction: () => {
    if (confirmingRemoval) {
      confirmingRemoval = false;
      return;
    }
    if (nameField.editing) {
      if (!Network.State.busy) nameField.finish();
      return;
    }
    Network.State.error = "";
    Settings.State.back();
  }
  onNoticeChanged: if (notice) scrollItem.contentY = 0
  Connections {
    target: Network.State
    function onErrorChanged() {
      if (!root.enabled || !Network.State.error) return;
      root.confirmingRemoval = false;
      root.notice = "";
      root.scrollItem.contentY = 0;
    }
    function onCompleted(operation, uuid, result) {
      if (uuid !== root.uuid || operation === "forget" || operation === "remove") return;
      root.details = result.details;
      root.notice = result.message;
      if (operation === "rename") nameField.finish();
    }
  }
  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 8
    Settings.Note {
      visible: !!text
      text: root.notice || (root.enabled ? Network.State.error || (Network.State.busy ? "Working…" : "") : "")
      color: Network.State.error ? Shell.Theme.colors.errorText : Shell.Theme.colors.text
      opacity: 1
    }
    Column {
      enabled: !Network.State.busy && !root.confirmingRemoval
      width: parent.width; spacing: 8
      Network.ConnectionName {
        id: nameField
        width: parent.width
        name: root.profile?.name || ""
        onEditingChanged: root.notice = Network.State.error = ""
        onSave: name => Network.State.execute("rename", root.uuid, name)
      }
      Settings.Field {
        width: parent.width; title: "Connected"; toggle: true
        checked: !!root.profile?.active
        onToggled: checked => Network.State.execute(checked ? "up" : "down", root.uuid)
      }
      Settings.Field {
        visible: root.details?.auto !== undefined
        width: parent.width; title: "Connect automatically"; toggle: true
        checked: !!root.details?.auto
        onToggled: checked => Network.State.execute("auto", root.uuid, checked ? "yes" : "no")
      }
      Settings.Field {
        visible: !!root.details?.mode
        width: parent.width; title: "DNS"; navigation: true
        value: root.details?.mode === "auto" ? "Automatic" : root.details?.mode === "other" ? "Advanced"
            : (root.details?.provider || "") + (root.details?.mode === "tls" ? " · TLS" : root.details?.mode === "https" ? " · HTTPS" : "")
        onClicked: {
          root.notice = Network.State.error = "";
          Settings.State.openPage("dns", {uuid: root.uuid, details: root.details});
        }
      }
      Settings.Info { label: "Interface"; value: root.profile?.device || "" }
      Settings.Info { label: "IPv4 address"; value: root.live.ipv4 || "" }
      Settings.Info { label: "Gateway"; value: root.live.gateway || "" }
      Settings.Info { label: "IPv6 address"; value: root.live.ipv6 || "" }
      Settings.Info { label: "DNS servers"; value: [root.live.dns4, root.live.dns6].filter(Boolean).join(", ") }
      Settings.Field {
        visible: Network.State.editor
        width: parent.width; title: "Advanced settings"; navigation: true
        onClicked: Network.State.edit(["--edit=" + root.uuid])
      }
    }
    Column {
      visible: !!root.profile && !nameField.editing
      enabled: !Network.State.busy
      width: parent.width; spacing: 10; topPadding: 8
      Settings.Note {
        visible: !root.canRemove || root.confirmingRemoval
        text: !root.canRemove ? "Disconnect before removing this profile."
            : root.wireless ? "Forget “" + root.profile.name + "”? This removes the saved password and connection settings."
            : "Remove “" + root.profile.name + "”? This permanently deletes its saved connection settings."
      }
      Row {
        anchors.right: parent.right; spacing: 8
        Shell.ActionButton {
          objectName: "removeProfile"
          visible: !root.confirmingRemoval
          text: root.wireless ? "Forget network" : "Remove profile"
          interactive: root.canRemove
          activeFocusOnTab: interactive
          onClicked: {
            root.notice = Network.State.error = "";
            root.confirmingRemoval = true;
            cancelRemoval.forceActiveFocus();
          }
        }
        Shell.ActionButton {
          objectName: "confirmRemoval"
          visible: root.confirmingRemoval
          text: root.wireless ? "Forget" : "Remove"
          activeFocusOnTab: true
          onClicked: {
            if (root.canRemove && root.confirmingRemoval)
              Network.State.execute(root.wireless ? "forget" : "remove", root.uuid);
          }
        }
        Shell.ActionButton {
          id: cancelRemoval
          visible: root.confirmingRemoval
          text: "Cancel"; activeFocusOnTab: true
          onClicked: root.confirmingRemoval = false
        }
      }
    }
  }
}
