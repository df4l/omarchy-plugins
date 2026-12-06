import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Menu VR : visible seulement tant que des processus SteamVR existent.
// Popup avec deux actions : SIGKILL de SteamVR, enregistrement de la vue VR.
Panel {
  id: root
  moduleName: "alex.vr-menu"
  ipcTarget: "alex.vr-menu"

  // Tout ce qui tourne depuis l'install SteamVR, plus le wrapper Steam
  // d'AppId 250820. Les crochets évitent que le motif matche le shell qui le porte.
  readonly property string pattern: "[S]teamVR/(bin|drivers)|[A]ppId=250820( |$)"
  readonly property string recordScript: Quickshell.env("HOME") + "/.config/omarchy/plugins/alex.vr-menu/bin/vr-record"

  property bool running: false
  property bool recording: false

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  function refresh() {
    if (!checkProc.running) checkProc.running = true
    if (!recProc.running) recProc.running = true
  }

  function killAll() {
    Quickshell.execDetached(["pkill", "-9", "-f", pattern])
    running = false
    close()
    Qt.callLater(refresh)
  }

  function toggleRecording() {
    Quickshell.execDetached([recordScript])
    close()
    recheck.restart()
  }

  visible: running
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()

  Process {
    id: checkProc
    command: ["pgrep", "-f", root.pattern]
    onExited: function(exitCode) { root.running = exitCode === 0 }
  }

  Process {
    id: recProc
    command: ["pgrep", "-f", "^gpu-screen-recorder"]
    onExited: function(exitCode) { root.recording = exitCode === 0 }
  }

  Timer {
    interval: 2000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Timer { id: recheck; interval: 1500; onTriggered: root.refresh() }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // nf-md-virtual_reality
    text: "\u{f0d52}"
    active: root.recording
    tooltipText: root.recording ? "VR · enregistrement en cours" : "VR"
    onPressed: root.toggle()
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(300))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        PanelHero {
          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: button.text
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
          title: "SteamVR"
          meta: root.recording ? "Enregistrement en cours" : "En cours"
          foreground: root.fg
          fontFamily: root.fontFamily
        }

        PanelSeparator { foreground: root.fg }

        Column {
          width: parent.width
          spacing: Style.space(6)

          Button {
            width: parent.width
            iconText: root.recording ? "\u{f04db}" : "\u{f044a}"
            text: root.recording ? "Arrêter l'enregistrement" : "Enregistrer la vue VR"
            fontSize: Style.font.bodySmall
            foreground: root.recording ? root.urgent : root.fg
            fontFamily: root.fontFamily
            bordered: true
            onClicked: root.toggleRecording()
          }

          Button {
            width: parent.width
            iconText: "\u{f0159}"
            text: "Tuer SteamVR (SIGKILL)"
            fontSize: Style.font.bodySmall
            foreground: root.urgent
            fontFamily: root.fontFamily
            bordered: true
            onClicked: root.killAll()
          }
        }
      }
    }
  }
}
