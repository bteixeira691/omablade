import QtQuick
import Quickshell
import qs.Ui

// Omablade bar button: left click toggles the shell panel when available (falling back to the
// native launcher), right click opens Settings. The launcher runs as its own process and follows
// the active Omarchy theme; this widget only forwards these actions.
BarWidget {
  id: root
  moduleName: "io.github.bteixeira691.omablade"

  function localPath(url) {
    var p = String(url).replace(/^file:\/\//, "")
    try { return decodeURIComponent(p) } catch (e) { return p }
  }

  readonly property string helper: localPath(Qt.resolvedUrl("bin/omablade-ctl"))
  readonly property string icon: String(root.setting("icon", "\uF002"))
  readonly property bool showLabel: root.setting("showLabel", false) === true
  readonly property string label: String(root.setting("label", "Omablade"))
  readonly property string tooltip: String(root.setting("tooltip", "Open Omablade"))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function toggle() {
    if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function"
        && root.bar.shell.toggle(root.moduleName, "{}")) return
    if (root.helper !== "") Quickshell.execDetached([root.helper, "--toggle"])
  }

  function openSettings() {
    if (root.helper !== "") Quickshell.execDetached([root.helper, "ctl", "mode", "settings", "--reveal"])
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon
    fontFamily: "omarchy"
    labelText: root.showLabel && !root.vertical ? root.label : ""
    tooltipText: root.tooltip
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
      else if (buttonCode === Qt.RightButton) root.openSettings()
    }
  }
}
