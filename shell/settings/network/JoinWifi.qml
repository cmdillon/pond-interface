pragma ComponentBehavior: Bound
import QtQuick
import "." as Network
import ".." as Settings
import "../.." as Shell
import "../../wifi" as Wifi

Settings.Page {
  id: root
  required property var network
  readonly property bool hiddenNetwork: network === null
  readonly property string ssid: hiddenNetwork ? networkName.text : network.ssid
  property string securityMode: hiddenNetwork ? "wpa-psk" : network.enterprise ? "wpa-eap" : "auto"
  readonly property bool isEnterprise: securityMode === "wpa-eap"
  readonly property bool needsPassword: !isEnterprise && !["open", "owe"].includes(securityMode)
  property bool autoConnect: true
  property var menu: null
  property string error
  property bool joining: false
  readonly property bool available: Wifi.State.enabled && !!Wifi.State.device
  readonly property bool ready: available && !!ssid && !joining && !Wifi.State.busy
      && (isEnterprise ? enterprise.complete : !needsPassword || !!password.text)
  title: hiddenNetwork ? "Connect to hidden network" : "Join Wi-Fi"
  bodyTop: 84
  contentHeight: fields.height + 30
  backAction: () => {
    if (menu) closeMenu();
    else Settings.State.back();
  }
  Component.onCompleted: Qt.callLater(() => {
    if (root.enabled) (hiddenNetwork ? networkName : isEnterprise ? enterprise : password).focusEditor();
  })
  function closeMenu() {
    const anchor = menu?.anchor;
    menu = null;
    if (anchor) anchor.forceActiveFocus();
  }
  function join() {
    if (!ready || !enabled || menu) return;
    error = "";
    joining = true;
    Wifi.State.connectNetwork(ssid, isEnterprise ? enterprise.secret : needsPassword ? password.text : "",
        hiddenNetwork, securityMode, isEnterprise ? enterprise.settings : undefined,
        hiddenNetwork ? autoConnect : undefined);
  }
  Connections {
    target: Wifi.State
    function onActionFinished(kind, success, message) {
      if (kind !== "connect" || !root.joining || !root.enabled) return;
      root.joining = false;
      if (success) {
        Network.State.refresh();
        Settings.State.back();
      } else {
        root.error = message;
        if (root.needsPassword) password.focusEditor();
      }
    }
  }
  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 12
    Settings.Note { visible: !root.hiddenNetwork; text: root.ssid; font.pixelSize: 15; opacity: 1 }
    Column {
      visible: root.hiddenNetwork
      enabled: !root.joining
      width: parent.width; spacing: 8
      Settings.Note { text: "Network name (SSID)"; font.weight: Font.Medium }
      Shell.Field {
        id: networkName
        width: parent.width; placeholderText: "Enter network name"
        onAccepted: {
          if (root.needsPassword) password.focusEditor();
          else if (root.isEnterprise) enterprise.focusEditor();
          else root.join();
        }
      }
      Settings.Field {
        id: security
        width: parent.width; title: "Security"; dropdown: true
        value: Wifi.State.securityOptions.find(option => option.mode === root.securityMode)?.label || ""
        onClicked: root.menu = {setting: "security", anchor: security,
                                options: Wifi.State.securityOptions, mode: root.securityMode}
      }
    }
    Shell.Field {
      id: password
      visible: root.needsPassword
      enabled: !root.joining
      width: parent.width; password: true; placeholderText: "Enter password"
      onAccepted: root.join()
    }
    Wifi.EnterpriseFields {
      id: enterprise
      visible: root.isEnterprise
      enabled: !root.joining && !root.menu
      width: parent.width
      onMenuRequested: menu => root.menu = menu
      onAccepted: root.join()
    }
    Settings.Field {
      visible: root.hiddenNetwork
      enabled: !root.joining
      width: parent.width; title: "Connect automatically"; toggle: true
      checked: root.autoConnect
      onToggled: checked => root.autoConnect = checked
    }
    Settings.Note {
      visible: !!text
      text: root.joining ? "Connecting…" : !root.available ? "Wi-Fi is unavailable." : root.error
      color: root.error ? Shell.Theme.colors.errorText : Shell.Theme.colors.text
    }
    Row {
      anchors.right: parent.right; spacing: 8
      Shell.ActionButton {
        text: "Cancel"; activeFocusOnTab: true
        interactive: !root.joining
        onClicked: Settings.State.back()
      }
      Shell.ActionButton {
        text: "Connect"; activeFocusOnTab: true
        interactive: root.ready
        onClicked: root.join()
      }
    }
  }
  overlay: [
    Settings.ModalScrollBar { view: root.scrollItem },
    MouseArea {
      anchors.fill: parent; visible: !!root.menu
      onClicked: root.closeMenu()
      onWheel: event => { event.accepted = true; }
    },
    Loader {
      active: !!root.menu
      x: root.width - width - 38
      y: root.menu ? Math.max(64, Math.min(root.height - height - 12,
          root.menu.anchor.mapToItem(root, 0, 22).y - height / 2)) : 0
      onLoaded: item.forceActiveFocus()
      sourceComponent: Settings.Dropdown {
        maximumHeight: Math.max(56, root.height - 76)
        options: (root.menu?.options || []).map(item => ({
          label: item.label, value: item.mode, checked: item.mode === root.menu.mode
        }))
        currentValue: root.menu?.mode || ""
        onDismissed: root.closeMenu()
        onSelected: value => {
          const setting = root.menu.setting;
          root.closeMenu();
          root.error = "";
          if (setting === "security") root.securityMode = value;
          else enterprise.select(setting, value);
        }
      }
    }
  ]
}
