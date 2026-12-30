import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui

// Omablade bar button: click opens the native launcher. The launcher itself runs as its own
// process and follows the active Omarchy theme; this widget only forwards the toggle.
BarWidget {
  id: root
  moduleName: "io.github.bteixeira691.omablade"

  function localPath(url) {
    var p = String(url).replace(/^file:\/\//, "")
    try { return decodeURIComponent(p) } catch (e) { return p }
  }

  readonly property string helper: localPath(Qt.resolvedUrl("bin/omablade-ctl"))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function toggle() {
    if (root.helper !== "") Quickshell.execDetached([root.helper, "--toggle"])
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uF002"
    tooltipText: "Omablade — Alt+Space"
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
    }
  }
}
