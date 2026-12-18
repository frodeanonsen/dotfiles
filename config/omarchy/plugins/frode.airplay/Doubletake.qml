pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// The state of the doubletake daemon, shared by the widget on every monitor.
//
// The daemon browses mDNS for as long as it runs, so it only runs when it is
// of use: opening a panel starts doubletake.service, and it is stopped again
// once no panel is open and nothing is being mirrored. Polling follows the
// same rule, so an idle bar starts no processes.
Singleton {
  id: root

  property bool installed: false
  property bool daemonUp: false
  property var devices: []
  property var streams: []
  // The daemon's last failure, or the answer to a command it refused.
  property string daemonError: ""
  property string commandError: ""
  readonly property string error: commandError || daemonError
  property bool notResponding: false

  property int openPanels: 0
  property int failedPolls: 0
  property var queue: []

  readonly property bool streaming: streams.some(s => s.state === "streaming")
  readonly property var waiting: streams.find(s => s.state === "pin_required") || null
  readonly property bool connecting: !waiting && streams.some(s => s.state === "connecting")

  // Discovered receivers by name, and any stream whose receiver has since
  // dropped out of discovery, so it can still be stopped.
  readonly property var receivers: {
    var list = devices.map(d => ({
      ip: d.ip, name: d.name, model: d.model, audioOnly: d.audio_only, stream: streamFor(d.ip)
    }))
    streams.forEach(s => {
      if (!list.some(r => r.ip === s.device_ip))
        list.push({ ip: s.device_ip, name: s.device || s.device_ip, model: "", audioOnly: s.audio_only, stream: s })
    })
    return list.sort((a, b) => a.name.localeCompare(b.name) || a.ip.localeCompare(b.ip))
  }

  function streamFor(ip) {
    return streams.find(s => s.device_ip === ip) || null
  }

  function nameFor(stream) {
    if (!stream) return ""
    var found = devices.find(d => d.ip === stream.device_ip)
    return found ? found.name : (stream.device || stream.device_ip)
  }

  function panelOpened() {
    openPanels++
    commandError = ""
    failedPolls = 0
    notResponding = false
    if (installed) startService.running = true
    poll()
  }

  function panelClosed() {
    openPanels = Math.max(0, openPanels - 1)
  }

  // With "-audio-source output" the daemon adds an output of its own while it
  // streams. Making that the default moves the sound to the receiver, so it is
  // not also heard here, out of step. WirePlumber goes back to the previous
  // output by itself when this one disappears.
  readonly property var airplaySink: Pipewire.nodes.values.find(n => n.isSink && !n.isStream && n.name === "doubletake") || null
  onAirplaySinkChanged: if (airplaySink) Pipewire.preferredDefaultAudioSink = airplaySink

  // doubletake saves a portal token per receiver that repeats the last choice
  // of screen or window without asking, and has no option to turn that off.
  // Dropping the tokens from the portal's store brings the picker back.
  readonly property var forgetScreenChoice: ["sh", "-c",
    "jq -r '.[].restore_token // empty' \"${XDG_CONFIG_HOME:-$HOME/.config}/doubletake/credentials.json\" 2>/dev/null"
    + " | while read -r token; do busctl --user call org.freedesktop.impl.portal.PermissionStore"
    + " /org/freedesktop/impl/portal/PermissionStore org.freedesktop.impl.portal.PermissionStore"
    + " Delete ss screencast \"$token\" >/dev/null 2>&1; done; exit 0"]

  function connectTo(ip) {
    queue = queue.concat([forgetScreenChoice])
    send(["connect", ip])
  }
  function submitCode(ip, code) { send(["connect", ip, code]) }
  function disconnectFrom(ip) { send(["disconnect", ip]) }
  function stopAll() { send(["disconnect"]) }
  function setMuted(ip, muted) { send([muted ? "mute" : "unmute", ip]) }

  // Arguments go to doubletake as they are, without a shell in between.
  function send(args) {
    commandError = ""
    queue = queue.concat([["doubletake", "ctl"].concat(args)])
    runNext()
  }

  function runNext() {
    if (command.running || queue.length === 0) return
    command.command = queue[0]
    queue = queue.slice(1)
    command.running = true
  }

  function poll() {
    if (installed && !status.running) status.running = true
  }

  function text(value, max) {
    return String(value === undefined || value === null ? "" : value).slice(0, max)
  }

  function applyStatus(output) {
    var replies
    try {
      replies = JSON.parse(output)
    } catch (e) {
      replies = null
    }
    if (!Array.isArray(replies) || replies.length !== 2) {
      daemonUp = false
      streams = []
      failedPolls++
      if (openPanels > 0 && failedPolls >= 5) notResponding = true
      return
    }
    daemonUp = true
    failedPolls = 0
    notResponding = false
    daemonError = text(replies[0].error, 300)
    streams = (replies[0].streams || []).slice(0, 16)
    // Names come from the network.
    devices = (replies[1].devices || []).slice(0, 32).map(d => ({
      ip: text(d.ip, 64), name: text(d.name || d.ip, 64), model: text(d.model, 32), audio_only: !!d.audio_only
    }))
  }

  Process {
    id: which
    running: true
    command: ["sh", "-c", "command -v doubletake"]
    onExited: function(exitCode) {
      root.installed = exitCode === 0
      // A mirror outlives a reload of the shell.
      root.poll()
      if (root.installed && root.openPanels > 0) startService.running = true
    }
  }

  Process {
    id: startService
    command: ["systemctl", "--user", "start", "doubletake.service"]
    onExited: root.poll()
  }

  Process {
    id: stopService
    command: ["systemctl", "--user", "stop", "doubletake.service"]
    onExited: {
      // A panel opened while the service was going down needs it back.
      if (root.openPanels > 0) startService.running = true
      else {
        root.daemonUp = false
        root.daemonError = ""
        root.devices = []
      }
    }
  }

  Process {
    id: status
    command: ["sh", "-c", "a=$(doubletake ctl status) && b=$(doubletake ctl devices) && printf '[%s,%s]' \"$a\" \"$b\""]
    stdout: StdioCollector { id: statusOut }
    onExited: root.applyStatus(statusOut.text)
  }

  Process {
    id: command
    stdout: StdioCollector { id: commandOut }
    stderr: StdioCollector { id: commandErr }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var message = commandErr.text.trim()
        try { message = JSON.parse(commandOut.text).error || message } catch (e) {}
        root.commandError = root.text(message, 300)
      }
      root.poll()
      root.runNext()
    }
  }

  Timer {
    interval: root.openPanels > 0 || root.connecting ? 1000 : 5000
    running: root.installed && (root.openPanels > 0 || root.daemonUp)
    repeat: true
    onTriggered: root.poll()
  }

  // Long enough that closing and reopening the panel keeps the found
  // receivers on show.
  Timer {
    interval: 20000
    running: root.daemonUp && root.openPanels === 0 && root.streams.length === 0
    onTriggered: stopService.running = true
  }
}
