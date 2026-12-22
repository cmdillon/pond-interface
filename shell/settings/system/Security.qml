import QtQuick
import "." as System
import ".." as Settings

Settings.Page {
  id: root
  objectName: "securityPanel"
  title: "Password & Fingerprints"; bodyTop: 92
  contentHeight: fields.height + 30
  Column {
    id: fields
    x: 30; width: root.width - 60; spacing: 8
    Settings.Field {
      objectName: "securityPassword"
      width: parent.width; navigation: true
      title: "Change password"
      // The narrow page has no room for its full title beside the category button.
      onClicked: Settings.State.openPage("password", {title: "Password"})
    }
    Settings.Field {
      objectName: "securityFingerprints"
      width: parent.width; navigation: true
      title: "Fingerprints"; value: System.Reader.fingers.length
      onClicked: Settings.State.openPage("fingerprints")
    }
  }
}
