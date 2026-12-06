import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// NAS bar widget: polls the NFS port on the configured host, mounts or
// unmounts the export on /mnt/nas through the root-owned nas-nfs helper
// (see bin/install), opens the mount in Files, wakes the NAS with
// Wake-on-LAN and shuts it down over SSH. Every setting lives in this
// widget's shell.json entry and is editable from the cog sub-menu.
Panel {
  id: root
  moduleName: "alex.nas"
  ipcTarget: "alex.nas"

  readonly property string mountPoint: "/mnt/nas"
  readonly property string host: String(setting("host", "192.168.1.10"))
  readonly property string exportPath: String(setting("exportPath", "/srv/nfs/share"))
  readonly property int refreshIntervalSec: Math.max(5, Number(setting("refreshIntervalSec", 15)) || 15)
  readonly property string macAddress: String(setting("macAddress", "00:11:22:33:44:55"))
  readonly property int wolPort: Number(setting("wolPort", 9)) || 9
  readonly property string sshUser: String(setting("sshUser", ""))
  readonly property int sshPort: Number(setting("sshPort", 22)) || 22
  readonly property string sshKey: String(setting("sshKey", ""))
  readonly property string sshPassword: String(setting("sshPassword", ""))

  readonly property string binDir: decodeURIComponent(Qt.resolvedUrl("bin").toString().replace(/^[a-z]+:\/\//, ""))

  property bool checked: false
  property bool reachable: false
  property bool mounted: false
  property string mountSource: ""
  property bool busy: false
  property string error: ""
  property bool showSettings: false
  property bool confirmShutdown: false
  property string info: ""

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  readonly property string statusText: {
    if (busy) return "En cours…"
    if (!checked) return "Vérification…"
    if (!reachable) return mounted ? "Hors ligne · monté" : "Hors ligne"
    return mounted ? "En ligne · monté" : "En ligne"
  }

  function validHost(value) {
    return /^[A-Za-z0-9][A-Za-z0-9.-]*$/.test(value)
  }

  function validMac(value) {
    return /^[0-9A-Fa-f]{2}([:-][0-9A-Fa-f]{2}){5}$/.test(value)
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  function parseStatus(raw) {
    var lines = String(raw || "").split("\n")
    var nextReachable = false
    var nextSource = ""
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      if (line === "reachable") nextReachable = true
      else if (line.indexOf("mounted ") === 0) nextSource = line.substring(8)
    }
    reachable = nextReachable
    mountSource = nextSource
    mounted = nextSource !== ""
    checked = true
  }

  function runCommand(cmd, env, successInfo) {
    if (actionProc.running) return
    error = ""
    info = ""
    busy = true
    actionProc.successInfo = successInfo || ""
    actionProc.environment = env || ({})
    actionProc.command = cmd
    actionProc.running = true
  }

  function runAction(args) {
    runCommand(["sudo", "-n", "/usr/local/bin/nas-nfs"].concat(args))
  }

  function wakeNas() {
    if (!validMac(root.macAddress)) {
      error = "Adresse MAC invalide : " + root.macAddress
      return
    }
    runCommand([root.binDir + "/nas-wol", root.macAddress, String(root.wolPort)], null,
      "Wake-on-LAN envoyé, démarrage en cours…")
  }

  function shutdownNas() {
    if (root.sshUser === "") {
      error = "Renseignez l'utilisateur SSH dans les réglages"
      showSettings = true
      return
    }
    if (!confirmShutdown) {
      confirmShutdown = true
      confirmTimer.restart()
      return
    }
    confirmShutdown = false
    runCommand([root.binDir + "/nas-shutdown", root.sshUser, root.host, String(root.sshPort), root.sshKey],
      root.sshPassword !== "" ? { NAS_SSH_PASS: root.sshPassword } : null,
      "Extinction demandée")
  }

  function mountShare() { runAction(["mount", root.host, root.exportPath]) }
  function unmountShare() { runAction(["umount"]) }

  function openFiles() {
    Quickshell.execDetached(["nautilus", "--new-window", root.mountPoint])
    close()
  }

  function openSettings() {
    hostField.text = root.host
    exportField.text = root.exportPath
    macField.text = root.macAddress
    wolPortField.value = root.wolPort
    sshUserField.text = root.sshUser
    sshPortField.value = root.sshPort
    sshKeyField.text = root.sshKey
    sshPassField.text = root.sshPassword
    refreshField.value = root.refreshIntervalSec
    error = ""
    info = ""
    showSettings = true
  }

  function saveSettings() {
    var host = hostField.text.trim()
    var exportPath = exportField.text.trim()
    var mac = macField.text.trim().toUpperCase().replace(/-/g, ":")
    var user = sshUserField.text.trim()
    if (!validHost(host)) { error = "Adresse invalide : " + host; return }
    if (!/^\/[A-Za-z0-9._\/ -]*$/.test(exportPath) || exportPath.indexOf("..") >= 0) { error = "Chemin d'export invalide : " + exportPath; return }
    if (!validMac(mac)) { error = "Adresse MAC invalide : " + mac; return }
    if (user !== "" && !/^[A-Za-z0-9._-]+$/.test(user)) { error = "Utilisateur SSH invalide : " + user; return }

    var hostChanged = host !== root.host
    root.settings = Object.assign({}, root.settings, {
      host: host,
      exportPath: exportPath,
      macAddress: mac,
      wolPort: wolPortField.value,
      sshUser: user,
      sshPort: sshPortField.value,
      sshKey: sshKeyField.text.trim(),
      sshPassword: sshPassField.text,
      refreshIntervalSec: refreshField.value
    })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
    error = ""
    showSettings = false
    keyCatcher.forceActiveFocus()
    if (hostChanged) {
      checked = false
      Qt.callLater(root.refresh)
    }
  }

  onOpenedChanged: {
    if (opened) {
      error = ""
      info = ""
      showSettings = false
      confirmShutdown = false
      refresh()
    }
  }

  Component.onCompleted: refresh()

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Prints "reachable" when the NFS port answers within a second, then
  // "mounted <source>" when something is mounted on the mount point.
  Process {
    id: statusProc
    command: ["bash", "-c",
      "timeout 1 bash -c '</dev/tcp/\"$0\"/2049' \"$1\" 2>/dev/null && echo reachable; " +
      "src=$(findmnt -n -o SOURCE --mountpoint \"$2\" 2>/dev/null) && echo \"mounted $src\"; true",
      "_", root.host, root.mountPoint]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.parseStatus(text) }
  }

  Timer {
    id: confirmTimer
    interval: 4000
    onTriggered: root.confirmShutdown = false
  }

  Process {
    id: actionProc
    property string successInfo: ""
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim()
        if (msg.indexOf("sudo:") === 0) msg = "Helper non installé : lancez ~/.config/omarchy/plugins/alex.nas/bin/install"
        if (msg !== "") root.error = msg
      }
    }
    onExited: function(exitCode) {
      root.busy = false
      if (exitCode !== 0 && root.error === "") root.error = "Échec (code " + exitCode + ")"
      if (exitCode === 0) root.info = successInfo
      root.refresh()
    }
  }

  Timer {
    interval: root.opened ? 3000 : root.refreshIntervalSec * 1000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // nf-md-nas when up, nf-md-server_off when down.
    text: root.reachable || !root.checked ? "\u{f08f3}" : "\u{f048f}"
    dimmed: root.checked && !root.reachable
    active: root.mounted
    tooltipText: "NAS " + root.host + " · " + root.statusText
    onPressed: function(b) {
      if (b === Qt.RightButton && root.mounted) root.openFiles()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(360))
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
              opacity: root.checked && !root.reachable ? 0.5 : 1
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
          title: "NAS"
          meta: root.statusText
          detail: root.host
          foreground: root.fg
          fontFamily: root.fontFamily
          trailingControl: Component {
            PanelActionButton {
              // nf-md-arrow_left when in settings, nf-md-cog otherwise.
              iconText: root.showSettings ? "\u{f004d}" : "\u{f0493}"
              tooltipText: root.showSettings ? "Retour" : "Réglages"
              foreground: root.fg
              fontFamily: root.fontFamily
              onClicked: {
                if (root.showSettings) {
                  root.showSettings = false
                  root.error = ""
                  keyCatcher.forceActiveFocus()
                } else {
                  root.openSettings()
                }
              }
            }
          }
        }

        PanelSeparator { foreground: root.fg; visible: !root.showSettings }

        Column {
          visible: !root.showSettings
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: "PARTAGE NFS"
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: root.exportPath + "  →  " + root.mountPoint
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideMiddle
          }

          Row {
            id: actions
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing) / 2

            Button {
              width: actions.cellWidth
              iconText: root.mounted ? "\u{f01ea}" : "\u{f0318}"
              text: root.mounted ? "Démonter" : "Monter"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              enabled: !root.busy && (root.mounted || root.reachable)
              opacity: enabled ? 1 : 0.4
              onClicked: root.mounted ? root.unmountShare() : root.mountShare()
            }

            Button {
              width: actions.cellWidth
              iconText: "\u{f0770}"
              text: "Ouvrir"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              enabled: root.mounted && !root.busy
              opacity: enabled ? 1 : 0.4
              onClicked: root.openFiles()
            }
          }
        }

        PanelSeparator { foreground: root.fg; visible: !root.showSettings }

        Column {
          visible: !root.showSettings
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: "ALIMENTATION"
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Row {
            id: powerRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing) / 2

            Button {
              width: powerRow.cellWidth
              iconText: "\u{f0425}"
              text: "Allumer"
              tooltipText: "Wake-on-LAN → " + root.macAddress + " (port " + root.wolPort + ")"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              enabled: !root.busy
              opacity: enabled ? 1 : 0.4
              onClicked: root.wakeNas()
            }

            Button {
              width: powerRow.cellWidth
              iconText: "\u{f0901}"
              text: root.confirmShutdown ? "Confirmer ?" : "Éteindre"
              tooltipText: root.sshUser === "" ? "Utilisateur SSH non configuré" : "ssh " + root.sshUser + "@" + root.host + " sudo /sbin/shutdown now"
              fontSize: Style.font.bodySmall
              foreground: root.confirmShutdown ? root.urgent : root.fg
              fontFamily: root.fontFamily
              bordered: true
              enabled: !root.busy && root.reachable
              opacity: enabled ? 1 : 0.4
              onClicked: root.shutdownNas()
            }
          }
        }

        Column {
          visible: root.showSettings
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: "ADRESSE DU NAS"
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Column {
            width: parent.width
            spacing: Style.space(4)
            Text {
              textFormat: Text.PlainText
              text: "Adresse IP / nom d'hôte"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            TextField {
              id: hostField
              width: parent.width
              foreground: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              onAccepted: root.saveSettings()
              Keys.onEscapePressed: { root.showSettings = false; keyCatcher.forceActiveFocus() }
              placeholderText: "192.168.1.10"
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(4)
            Text {
              textFormat: Text.PlainText
              text: "Chemin d'export NFS"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            TextField {
              id: exportField
              width: parent.width
              foreground: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              onAccepted: root.saveSettings()
              Keys.onEscapePressed: { root.showSettings = false; keyCatcher.forceActiveFocus() }
              placeholderText: "/mnt/Pool/Share"
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(4)
            Text {
              textFormat: Text.PlainText
              text: "Adresse MAC (Wake-on-LAN)"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            TextField {
              id: macField
              width: parent.width
              foreground: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              onAccepted: root.saveSettings()
              Keys.onEscapePressed: { root.showSettings = false; keyCatcher.forceActiveFocus() }
              placeholderText: "00:11:22:33:44:55"
            }
          }

          Row {
            spacing: Style.space(12)
            NumberField {
              id: wolPortField
              label: "Port WoL"
              from: 1
              to: 65535
              stepSize: 1
              foreground: root.fg
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onModified: function(v) { value = v }
            }
            NumberField {
              id: refreshField
              label: "Rafraîchissement (s)"
              from: 5
              to: 3600
              stepSize: 5
              foreground: root.fg
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onModified: function(v) { value = v }
            }
          }

          PanelSeparator { foreground: root.fg }

          PanelSectionHeader {
            text: "IDENTIFIANTS SSH"
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Column {
            width: parent.width
            spacing: Style.space(4)
            Text {
              textFormat: Text.PlainText
              text: "Utilisateur"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            TextField {
              id: sshUserField
              width: parent.width
              foreground: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              onAccepted: root.saveSettings()
              Keys.onEscapePressed: { root.showSettings = false; keyCatcher.forceActiveFocus() }
              placeholderText: "admin"
            }
          }

          Row {
            spacing: Style.space(12)
            NumberField {
              id: sshPortField
              label: "Port SSH"
              from: 1
              to: 65535
              stepSize: 1
              foreground: root.fg
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onModified: function(v) { value = v }
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(4)
            Text {
              textFormat: Text.PlainText
              text: "Clé privée (optionnel)"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            TextField {
              id: sshKeyField
              width: parent.width
              foreground: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              onAccepted: root.saveSettings()
              Keys.onEscapePressed: { root.showSettings = false; keyCatcher.forceActiveFocus() }
              placeholderText: "~/.ssh/id_ed25519"
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(4)
            Text {
              textFormat: Text.PlainText
              text: "Mot de passe (optionnel, si pas de clé)"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            TextField {
              id: sshPassField
              width: parent.width
              foreground: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              onAccepted: root.saveSettings()
              Keys.onEscapePressed: { root.showSettings = false; keyCatcher.forceActiveFocus() }
              password: true
            }
          }

          Row {
            id: settingsActions
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing) / 2

            Button {
              width: settingsActions.cellWidth
              iconText: "\u{f0156}"
              text: "Annuler"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              onClicked: { root.showSettings = false; root.error = ""; keyCatcher.forceActiveFocus() }
            }

            Button {
              width: settingsActions.cellWidth
              iconText: "\u{f012c}"
              text: "Enregistrer"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              onClicked: root.saveSettings()
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.error !== "" || root.info !== ""
          width: parent.width
          text: root.error !== "" ? root.error : root.info
          color: root.error !== "" ? root.urgent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
        }
      }
    }
  }
}
