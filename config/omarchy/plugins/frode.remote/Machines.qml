pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The machines from shell.json and the screens each one has on, shared by the
// widget on every monitor.
//
// Screens are asked for over ssh when a panel opens, and the answer is kept for
// a minute: outside the home LAN the machines' firewall takes six new ssh
// connections per 30 seconds, and gliff needs one of them.
Singleton {
  id: root

  property bool installed: false
  property var hosts: []
  // Per host: { status, screens, at }. status is "ok", "noGliff", "noSession",
  // "denied" or "unreachable".
  property var results: ({})
  readonly property string self: hostname.text().trim()

  // A host is an ssh destination, "name" or "user@name". This machine is left
  // out, so every machine can share one list.
  readonly property var machines: hosts.map(host => {
    var result = results[host]
    var screens = result ? result.screens : []
    return {
      host: host,
      name: host.slice(host.indexOf("@") + 1),
      status: result ? result.status : "",
      screens: screens,
      screen: defaultScreen(screens)
    }
  })

  function setHosts(list) {
    var valid = Array.from(list || []).map(String)
      .filter(h => /^([A-Za-z0-9_][A-Za-z0-9_.-]*@)?[A-Za-z0-9][A-Za-z0-9.-]*$/.test(h))
      .filter(h => h.slice(h.indexOf("@") + 1) !== self)
    if (valid.join(" ") !== hosts.join(" ")) hosts = valid
  }

  // The laptop's own screen when it is on, and otherwise the focused one, as
  // when the lid is closed.
  function defaultScreen(screens) {
    return screens.find(s => s.laptop) || screens.find(s => s.focused) || screens[0] || null
  }

  function refresh() {
    hosts.forEach(host => {
      var result = results[host]
      if (!result || result.status !== "ok" || Date.now() - result.at > 60000) probe(host)
    })
  }

  function probe(host) {
    for (var i = 0; i < probes.count; i++) {
      var p = probes.objectAt(i)
      if (p && p.modelData === host && !p.running) p.running = true
    }
  }

  function store(host, status, screens) {
    var next = Object.assign({}, results)
    next[host] = { status: status, screens: screens, at: Date.now() }
    results = next
  }

  function text(value, max) {
    return String(value === undefined || value === null ? "" : value).slice(0, max)
  }

  // What comes back is another machine's word, so names are checked and cut.
  function parse(output) {
    var list = JSON.parse(output)
    if (!Array.isArray(list)) throw new Error("not a list")
    return list.slice(0, 8).filter(m => /^[A-Za-z0-9_-]{1,32}$/.test(m.name)).map(m => ({
      name: m.name,
      model: text(m.model, 48),
      size: Math.round(Number(m.width) || 0) + "×" + Math.round(Number(m.height) || 0),
      focused: m.focused === true,
      laptop: /^(eDP|LVDS|DSI)/.test(m.name)
    }))
  }

  function finished(host, exitCode, output, errors) {
    if (exitCode === 3) return store(host, "noGliff", [])
    if (exitCode === 255 || exitCode === 124)
      return store(host, /permission denied/i.test(errors) ? "denied" : "unreachable", [])
    var screens = []
    try { screens = parse(output) } catch (e) {}
    store(host, screens.length > 0 ? "ok" : "noSession", screens)
  }

  // A screen that is asleep stays black in gliff until it gets input, so it is
  // woken first. This runs in place of the remote gliff-server, whose stdout
  // carries the video, so nothing else may print there.
  function serverCommand(screen) {
    return "export XDG_RUNTIME_DIR=/run/user/$(id -u); "
      + "if hyprctl -i 0 monitors | grep -q 'dpmsStatus: 0'; then "
      + "hyprctl -i 0 dispatch 'hl.dsp.dpms({ action = \"on\", monitor = \"" + screen + "\" })' >/dev/null; sleep 1; fi; "
      + "exec gliff-server"
  }

  // gliff also reopens the machines its last window had connected, and asks
  // each of them for this window's screen, so that list is emptied first. The
  // host and screen are arguments, never part of the script.
  function connectTo(host, screen) {
    Quickshell.execDetached(["sh", "-c",
      "f=\"${XDG_CONFIG_HOME:-$HOME/.config}/gliff/config.toml\"; "
      + "[ ! -f \"$f\" ] || sed -i 's/^open = .*/open = []/' \"$f\"; "
      + "exec uwsm-app -- gliff \"$@\"",
      "gliff", "--server-bin", serverCommand(screen), "--output", screen, host])
  }

  FileView {
    id: hostname
    path: "/etc/hostname"
    blockLoading: true
  }

  Process {
    running: true
    command: ["sh", "-c", "command -v gliff"]
    onExited: function(exitCode) { root.installed = exitCode === 0 }
  }

  Instantiator {
    id: probes
    model: root.hosts
    Process {
      required property string modelData
      // accept-new is what gliff itself connects with.
      command: ["timeout", "10", "ssh", "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
        "-o", "StrictHostKeyChecking=accept-new", "--", modelData,
        "command -v gliff-server >/dev/null || exit 3; "
        + "XDG_RUNTIME_DIR=/run/user/$(id -u) hyprctl -i 0 -j monitors"]
      stdout: StdioCollector { id: out }
      stderr: StdioCollector { id: err }
      onExited: function(exitCode) { root.finished(modelData, exitCode, out.text, err.text) }
    }
  }
}
