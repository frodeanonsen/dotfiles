import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland

// Suspends the machine after 15 minutes of idle, but only while on battery.
// omarchy's own idle service only starts the screensaver and locks; nothing
// suspends on idle, so on battery the laptop otherwise stays up until the lid
// is closed. Below 10% charge the wait is 3 minutes instead, since a nearly
// empty battery can run out before the 15 are up.
//
// The condition is a binding rather than a one-shot timeout, so pulling the
// power cord while already idle suspends too. After a resume the monitor stays
// idle until there is input, so the binding does not flip and there is no
// suspend loop. omarchy's sleep inhibitor locks the screen before suspend.
//
// bodbook never suspends: it runs with the lid closed as an always-on box
// reached over gliff and ssh, and a sleep on battery would leave it unreachable
// until someone opens the lid. Its logind drop-in
// (config/omarchy/hosts/bodbook/system) covers the lid switch; this covers
// the shell side. shell.json is shared between the hosts, so the exception
// lives here rather than in the plugins list. The hostname is read from
// /etc/hostname; until it is loaded the plugin behaves as on any other host.
Item {
  id: root

  // Fixed at load: changing an IdleMonitor's timeout on a running shell left
  // omarchy's own monitor dead until the shell was restarted.
  readonly property int timeoutSeconds: 900
  readonly property int lowTimeoutSeconds: 180
  // UPower.displayDevice.percentage is a fraction, 0 to 1.
  readonly property real lowBatteryLevel: 0.10
  readonly property var alwaysOnHosts: ["bodbook"]
  property string host: ""
  readonly property bool alwaysOn: alwaysOnHosts.indexOf(host) >= 0
  readonly property bool lowBattery: UPower.displayDevice.ready && UPower.displayDevice.percentage < lowBatteryLevel
  readonly property bool idleLongEnough: idleMonitor.isIdle || (lowIdleMonitor.isIdle && lowBattery)
  readonly property bool shouldSuspend: idleLongEnough && UPower.onBattery && !alwaysOn

  function log(message) {
    console.log("battery-suspend " + new Date().toISOString() + " " + message)
  }

  onShouldSuspendChanged: {
    if (!shouldSuspend) return
    if (suspendProcess.running) return
    log("idle on battery, suspending" + (lowBattery ? " (low battery)" : ""))
    suspendProcess.running = true
  }

  FileView {
    path: "/etc/hostname"
    onLoaded: {
      root.host = text().trim()
      root.log("host=" + root.host + (root.alwaysOn ? ", never suspends" : ""))
    }
  }

  IdleMonitor {
    id: idleMonitor
    timeout: root.timeoutSeconds
    respectInhibitors: true
    onIsIdleChanged: root.log(isIdle ? "idle" : "active")
  }

  // A second monitor, because the timeout of a running one cannot be changed.
  IdleMonitor {
    id: lowIdleMonitor
    timeout: root.lowTimeoutSeconds
    respectInhibitors: true
  }

  // The stay-awake file is omarchy's "Stay awake" toggle; it turns off the
  // screensaver and lock, so it should hold off suspend as well.
  Process {
    id: suspendProcess
    command: ["bash", "-c", "if [[ -f $HOME/.local/state/omarchy/indicators/stay-awake ]]; then echo stay-awake; else systemctl suspend; fi"]
    stdout: SplitParser {
      onRead: function(line) { root.log("skipped: " + line) }
    }
    onExited: function(exitCode) { root.log("suspend exitCode=" + exitCode) }
  }

  Component.onCompleted: log("ready timeout=" + timeoutSeconds + " lowTimeout=" + lowTimeoutSeconds + " onBattery=" + UPower.onBattery)
}
