import QtQuick
import "." as System
import ".." as Settings
import "../.." as Shell
import "../../tray" as Tray
import "../../updates" as Updates

Settings.Page {
  id: root
  objectName: "systemPanel"
  title: "System"; bodyTop: 92
  contentHeight: fields.height + 30
  Component.onCompleted: Updates.State.refreshBackground()
  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 8
    Settings.Field {
      objectName: "systemNetwork"
      visible: !!Settings.State.networkExtension
      width: parent.width; navigation: true
      title: "Network"
      onClicked: Settings.State.openPage("network")
    }
    Settings.Field {
      objectName: "systemMouse"
      width: parent.width; navigation: true
      title: "Mouse sensitivity"; value: Math.round(System.State.pointers.mouse.speed * 100) + "%"
      onClicked: Settings.State.openPage("mouse")
    }
    Settings.Field {
      objectName: "systemZoom"
      visible: Settings.State.supportsZoom
      width: parent.width; navigation: true
      title: "Screen zoom"; value: System.State.zoom ? (System.State.zoom.enabled ? "On" : "Off") : ""
      onClicked: Settings.State.openPage("zoom")
    }
    Settings.Field {
      objectName: "systemKeybinds"
      width: parent.width; navigation: true
      title: "Keybinds"
      onClicked: Settings.State.openPage("keybinds")
    }
    Settings.Field {
      objectName: "systemLock"
      width: parent.width; navigation: true
      title: "Lock & sleep"; value: System.Idle.label(System.Idle.current.lock)
      onClicked: Settings.State.openPage("lock")
    }
    Settings.Field {
      objectName: "systemKeyboard"
      width: parent.width; navigation: true
      title: "Keyboard language"; value: System.State.languageNames.join(", ")
      onClicked: Settings.State.openPage("keyboard")
    }
    Settings.Field {
      objectName: "systemTime"
      width: parent.width; navigation: true
      title: "Time"
      value: [System.State.timezoneCity, System.DateTime.timeFormat + "-hour"].filter(Boolean).join(", ")
      onClicked: Settings.State.openPage("time")
    }
    Settings.Field {
      objectName: "systemPassword"
      width: parent.width; navigation: true
      title: System.Reader.present ? "Password & Fingerprints" : "Change password"
      onClicked: Settings.State.openPage(System.Reader.present ? "security" : "password")
    }
    Settings.Field {
      objectName: "updatesBackground"
      visible: Updates.State.backgroundAvailable
      width: parent.width; toggle: true
      title: "Download updates in the background"; checked: Updates.State.background
      onToggled: checked => Updates.State.setBackground(checked)
    }
    Settings.Field {
      objectName: "systemTray"
      width: parent.width; toggle: true
      title: "Show tray in sidebar"; checked: Tray.State.showInSidebar
      onToggled: checked => Tray.State.setShown(checked)
    }
    Settings.Field {
      objectName: "systemHiddenTray"
      visible: Tray.State.showInSidebar && Tray.State.hidden.length > 0
      width: parent.width; Accessible.role: Accessible.Button
      title: "Show hidden tray icons"; value: Tray.State.hidden.length
      onClicked: Tray.State.showAll()
    }
    Text {
      width: parent.width; visible: !!System.State.error
      text: System.State.error; color: "#ffb4ab"; wrapMode: Text.Wrap
      font.family: Shell.Theme.fontFamily; font.pixelSize: 13
    }
  }
}
