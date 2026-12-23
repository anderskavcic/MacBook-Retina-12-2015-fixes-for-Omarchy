import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "__USER__.facetime-camera"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool cameraOn: false
  property bool toggling: false

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function refresh() {
    if (statusProc.running) return
    statusProc.command = ["/usr/bin/test", "-d", "/sys/module/facetimehd"]
    statusProc.running = true
  }

  function toggleCamera() {
    if (root.toggling || toggleProc.running) return
    root.toggling = true
    var unit = root.cameraOn ? "facetimehd-camera-off.service" : "facetimehd-camera-on.service"
    toggleProc.command = ["/usr/bin/systemctl", "start", unit]
    toggleProc.running = true
  }

  Component.onCompleted: refresh()

  Process {
    id: statusProc
    onExited: function(exitCode) {
      root.cameraOn = (exitCode === 0)
    }
  }

  Process {
    id: toggleProc
    onExited: function() {
      root.toggling = false
      root.refresh()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Material Design video / video_off glyphs (U+F0567 / U+F0568)
    text: root.cameraOn ? "󰕧" : "󰕨"
    active: root.cameraOn
    useActiveColor: false
    dimmed: !root.cameraOn
    tooltipText: root.toggling
      ? strings.t("tooltip.toggling")
      : (root.cameraOn ? strings.t("tooltip.on") : strings.t("tooltip.off"))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.refresh()
      } else if (mouseButton === Qt.LeftButton) {
        root.toggleCamera()
      }
    }
  }
}
