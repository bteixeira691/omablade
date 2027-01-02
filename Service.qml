import QtQuick
import Quickshell

// Bootstraps Omablade whenever the plugin is enabled, with no manual terminal setup:
// ensures the native binary, installs the Omarchy extension pack and a managed desktop
// entry, keeps the daemon and menu watcher running, and adds the Omablade Hyprland
// keymaps and Omarchy menu entry when safe. Existing custom files and conflicting
// chords are left untouched. Repeated shell starts are idempotent; uninstall removes
// the managed pieces. While the shell is running, it also checks GitHub releases for a
// newer Omablade build and installs it only when the user explicitly opts in through
// Automatic Updates (off by default).
QtObject {
  id: root

  function localPath(url) {
    var p = String(url).replace(/^file:\/\//, "")
    try { return decodeURIComponent(p) } catch (e) { return p }
  }

  readonly property string helper: localPath(Qt.resolvedUrl("bin/omablade-ctl"))

  property Timer initialUpdateTimer: Timer {
    interval: 2 * 60 * 1000
    repeat: false
    onTriggered: {
      if (root.helper !== "") Quickshell.execDetached([root.helper, "update", "--auto"])
      root.autoUpdateTimer.start()
    }
  }

  property Timer autoUpdateTimer: Timer {
    interval: 6 * 60 * 60 * 1000
    repeat: true
    onTriggered: {
      if (root.helper !== "") Quickshell.execDetached([root.helper, "update", "--auto"])
    }
  }

  Component.onCompleted: {
    if (root.helper === "") return
    Quickshell.execDetached([root.helper, "--bootstrap"])
    initialUpdateTimer.start()
  }
}
