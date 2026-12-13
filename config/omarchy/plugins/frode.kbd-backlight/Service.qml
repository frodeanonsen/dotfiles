import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Turns the keyboard backlight off after 30 seconds of idle and back on at the
// next key press or pointer move. The level itself comes from the theme: the
// kbd-backlight theme-set hook sets 80% on a light theme and 20% on a dark one,
// and this runs that hook once when the shell starts, so a login gets it too.
//
// Off and on go through `omarchy-brightness-keyboard off` and `restore`, the
// same pair the lock screen uses, so the two share one saved level and a lock
// while blanked cannot save 0 over it.
//
// The idle monitor is input-only (respectInhibitors false): a playing video
// holds the screen on but has no use for a lit keyboard.
Item {
  id: root

  // Fixed at load: changing an IdleMonitor's timeout on a running shell left
  // omarchy's own monitor dead until the shell was restarted.
  readonly property int timeoutSeconds: 30

  IdleMonitor {
    id: idleMonitor
    timeout: root.timeoutSeconds
    respectInhibitors: false
    onIsIdleChanged: {
      console.log("kbd-backlight " + (isIdle ? "idle, off" : "active, restore"))
      if (isIdle) offProcess.running = true
      else onProcess.running = true
    }
  }

  Process {
    id: offProcess
    command: ["omarchy-brightness-keyboard", "off"]
  }

  Process {
    id: onProcess
    command: ["omarchy-brightness-keyboard", "restore"]
  }

  Process {
    id: themeProcess
    command: ["bash", "-c", "exec \"$HOME/.config/omarchy/hooks/theme-set.d/kbd-backlight\""]
  }

  Component.onCompleted: {
    console.log("kbd-backlight ready timeout=" + timeoutSeconds)
    themeProcess.running = true
  }
}
