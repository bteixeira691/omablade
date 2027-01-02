import QtQuick
import QtQuick.Effects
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
  readonly property bool showLabel: root.setting("showLabel", false) === true
  readonly property string label: String(root.setting("label", "Omablade"))
  readonly property string tooltip: String(root.setting("tooltip", "Open Omablade"))
  readonly property color markColor: button.active && button.useActiveColor ? button.activeColor : button.foreground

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
    iconComponent: Component {
      Item {
        Image {
          id: markSource
          anchors.fill: parent
          source: Qt.resolvedUrl("assets/switchblade-mark.svg")
          sourceSize.width: Math.max(1, Math.round(Math.min(width, height) * Screen.devicePixelRatio))
          sourceSize.height: Math.max(1, Math.round(Math.min(width, height) * Screen.devicePixelRatio))
          fillMode: Image.PreserveAspectFit
          visible: false
          layer.enabled: true
        }
        Rectangle {
          anchors.fill: parent
          color: root.markColor
          layer.enabled: true
          layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: markSource
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
          }
        }
      }
    }
    labelText: root.showLabel && !root.vertical ? root.label : ""
    tooltipText: root.tooltip
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
      else if (buttonCode === Qt.RightButton) root.openSettings()
    }
  }
}
