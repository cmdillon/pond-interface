pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.UPower

Singleton {
  id: root
  readonly property UPowerDevice device: UPower.displayDevice
  readonly property bool present: device.ready && device.isPresent
      && device.type === UPowerDeviceType.Battery
  readonly property real percentage: present ? Math.max(0, Math.min(100, device.percentage * 100)) : 0
  readonly property bool charging: present && (device.state === UPowerDeviceState.Charging || !UPower.onBattery)
  readonly property string description: present
      ? "Battery " + Math.round(percentage) + "%, " + UPowerDeviceState.toString(device.state) : ""
  readonly property int level: Math.round(percentage)
  readonly property bool low: present && !charging && level <= 20
  readonly property bool critical: present && !charging && level <= 5
  readonly property color lowColor: level <= 5 ? "#FD6164" : level <= 10 ? "#FF9F67" : "#FFDC67"
  readonly property color lowSurface: level <= 5 ? "#3E2222" : level <= 10 ? "#342A24" : "#343024"
  readonly property int alertLevel: !low ? 0 : level <= 3 ? 3 : level <= 5 ? 5 : level <= 10 ? 10 : 20
  readonly property string alertText: level <= 5
      ? "Battery at " + level + "% · Shutting down soon"
      : level <= 10 ? "Battery at " + level + "% · Plug in soon"
      : "Battery at " + level + "%"
  property int alert: 0
  property int alerted: 0
  property bool _readySeen: false
  property bool _wasCharging: false
  readonly property var profiles: [
    { profile: PowerProfile.PowerSaver, name: "Eco", icon: "eco", accent: "#CBE25B" },
    { profile: PowerProfile.Balanced, name: "Balanced", icon: "balanced", accent: "#E99FFF" },
    { profile: PowerProfile.Performance, name: "Performance", icon: "performance", accent: "#FFE51D" }
  ]

  function playSound(name, volume) {
    Quickshell.execDetached([
      "pw-play",
      "--media-role", "Notification",
      "--volume", String(volume),
      Quickshell.shellDir + "/assets/battery/" + name
    ]);
  }

  function syncChargingState() {
    if (!present) {
      _readySeen = false;
      _wasCharging = false;
      return;
    }
    if (!_readySeen) {
      _readySeen = true;
      _wasCharging = charging;
      return;
    }
    if (charging && !_wasCharging) {
      playSound("charge-start.oga", 0.82);
    }
    _wasCharging = charging;
  }

  function triggerAlert() {
    if (alertLevel === 0 || (alerted && alertLevel >= alerted)) return;
    alerted = alertLevel;
    alert = alertLevel;
    if (alertLevel <= 5) {
      alertTimer.stop();
      playSound("alert-critical.oga", 1.0);
    } else {
      alertTimer.interval = alertLevel <= 10 ? 10000 : 8000;
      alertTimer.restart();
      if (alertLevel <= 10) playSound("alert-low.oga", 0.95);
    }
  }

  function dismissAlert() {
    alert = 0;
    alertTimer.stop();
  }

  Component.onCompleted: {
    syncChargingState();
    triggerAlert();
  }
  onPresentChanged: syncChargingState()
  onChargingChanged: {
    if (charging) { alerted = 0; alert = 0; alertTimer.stop(); }
    syncChargingState();
  }
  onAlertLevelChanged: triggerAlert()

  Timer {
    id: alertTimer
    interval: 8000
    onTriggered: root.alert = 0
  }
}
