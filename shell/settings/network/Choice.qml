import QtQuick
import ".." as Settings

Settings.Field {
  required property string current
  required property var choices
  readonly property var options: choices.map(item => ({label: item.label, value: item.value, checked: item.value === current}))
  signal selected(string value)
  dropdown: true
}
