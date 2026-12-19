import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// NAS bar widget: polls the NFS port on the configured host, mounts or
// unmounts each configured export on /mnt/nas/<name> through the root-owned
// nas-nfs helper (see bin/install), opens the mounts in Files, wakes the NAS with
// Wake-on-LAN and shuts it down over SSH. Every setting lives in this
// widget's shell.json entry and is editable from the cog sub-menu.
Panel {
  id: root
  moduleName: "alex.nas"
  ipcTarget: "alex.nas"

  readonly property string mountBase: "/mnt/nas"
  readonly property string host: String(setting("host", "192.168.1.10"))
  // Export paths. Older settings had a single "exportPath": it becomes the
  // first share until the list is saved from the settings.
  readonly property var shares: root.normalizeShares(setting("shares", null), String(setting("exportPath", "/srv/nfs/share")))
  // [{ path, name, mountPoint }]: each share mounts on /mnt/nas/<name>, the
  // name being the export's last folder, made unique in list order.
  readonly property var shareEntries: root.entriesFor(root.shares)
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
  // Mount point -> source, for everything mounted under mountBase.
  property var mounts: ({})
  readonly property int mountedCount: Object.keys(mounts).length
  readonly property bool mounted: mountedCount > 0
  property var detectedExports: []
  property bool busy: false
  property string error: ""
  property bool showSettings: false
  property bool confirmShutdown: false
  property string info: ""
  // Share being mounted or unmounted, so only its row shows it.
  property string busyName: ""

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  readonly property string statusText: {
    if (busy) return "En cours…"
    if (!checked) return "Vérification…"
    var state = reachable ? "En ligne" : "Hors ligne"
    if (mountedCount === 1) return state + " · 1 partage monté"
    if (mountedCount > 1) return state + " · " + mountedCount + " partages montés"
    return state
  }

  function validExportPath(value) {
    return /^\/[A-Za-z0-9._\/ -]*$/.test(value) && value.indexOf("..") < 0
  }

  function normalizeShares(list, legacy) {
    var out = []
    if (Array.isArray(list)) {
      for (var i = 0; i < list.length && out.length < 32; i++) {
        var path = String(list[i] || "").trim()
        if (validExportPath(path) && out.indexOf(path) < 0) out.push(path)
      }
      return out
    }
    return validExportPath(legacy) ? [legacy] : []
  }

  function entriesFor(paths) {
    var used = {}
    var out = []
    for (var i = 0; i < paths.length; i++) {
      var base = paths[i].replace(/\/+$/, "").split("/").pop().replace(/[^A-Za-z0-9._-]/g, "_")
      if (base === "" || base === "." || base === "..") base = "partage"
      var name = base
      for (var n = 2; used[name]; n++) name = base + "-" + n
      used[name] = true
      out.push({ path: paths[i], name: name, mountPoint: mountBase + "/" + name })
    }
    return out
  }

  function isMounted(entry) {
    return entry && mounts[entry.mountPoint] !== undefined
  }

  function isPathMounted(path) {
    for (var i = 0; i < shareEntries.length; i++)
      if (shareEntries[i].path === path) return isMounted(shareEntries[i])
    return false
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
    var nextMounts = {}
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      if (line === "reachable") nextReachable = true
      else if (line.indexOf("mounted ") === 0) {
        var rest = line.substring(8)
        var space = rest.indexOf(" ")
        if (space > 0) nextMounts[rest.substring(0, space)] = rest.substring(space + 1)
      }
    }
    reachable = nextReachable
    mounts = nextMounts
    checked = true
  }

  function runCommand(cmd, env, successInfo, name) {
    if (actionProc.running) return
    error = ""
    info = ""
    busy = true
    busyName = name || ""
    actionProc.successInfo = successInfo || ""
    actionProc.environment = env || ({})
    actionProc.command = cmd
    actionProc.running = true
  }

  function runAction(args, name) {
    runCommand(["sudo", "-n", "/usr/local/bin/nas-nfs"].concat(args), null, "", name)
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

  function mountShare(entry) { runAction(["mount", root.host, entry.path, entry.name], entry.name) }
  function unmountShare(entry) { runAction(["umount", entry.name], entry.name) }

  // A single mounted share opens directly, several open their parent folder.
  function openFiles(path) {
    var target = path || ""
    if (target === "") {
      var points = Object.keys(root.mounts)
      target = points.length === 1 ? points[0] : root.mountBase
    }
    Quickshell.execDetached(["xdg-open", target])
    close()
  }

  function detectExports() {
    var host = hostField.text.trim()
    if (!validHost(host)) { error = "Adresse invalide : " + host; return }
    if (detectProc.running) return
    error = ""
    info = ""
    detectedExports = []
    detectProc.command = ["showmount", "-e", "--no-headers", host]
    detectProc.running = true
  }

  // showmount prints "<path>   <clients>" per export; paths may hold spaces.
  function parseExports(raw) {
    var lines = String(raw || "").split("\n")
    var current = draftPaths()
    var found = []
    for (var i = 0; i < lines.length && found.length < 64; i++) {
      var path = lines[i].replace(/\s+\S+\s*$/, "").trim()
      if (validExportPath(path) && current.indexOf(path) < 0 && found.indexOf(path) < 0) found.push(path)
    }
    found.sort()
    detectedExports = found
    if (found.length === 0 && root.error === "") info = "Aucun autre export trouvé"
  }

  function addDraftShare(path) {
    draftModel.append({ path: path })
    var rest = detectedExports.slice()
    var at = rest.indexOf(path)
    if (at >= 0) { rest.splice(at, 1); detectedExports = rest }
  }

  function draftPaths() {
    var out = []
    for (var i = 0; i < draftModel.count; i++) out.push(String(draftModel.get(i).path || "").trim())
    return out
  }

  function openSettings() {
    hostField.text = root.host
    draftModel.clear()
    for (var i = 0; i < root.shares.length; i++) draftModel.append({ path: root.shares[i] })
    if (draftModel.count === 0) draftModel.append({ path: "" })
    detectedExports = []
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
    var paths = draftPaths()
    var shares = []
    var mac = macField.text.trim().toUpperCase().replace(/-/g, ":")
    var user = sshUserField.text.trim()
    if (!validHost(host)) { error = "Adresse invalide : " + host; return }
    for (var i = 0; i < paths.length; i++) {
      if (paths[i] === "") continue
      if (!validExportPath(paths[i])) { error = "Chemin d'export invalide : " + paths[i]; return }
      if (shares.indexOf(paths[i]) < 0) shares.push(paths[i])
    }
    for (var j = 0; j < shareEntries.length; j++) {
      if (isMounted(shareEntries[j]) && shares.indexOf(shareEntries[j].path) < 0) {
        error = "Démontez " + shareEntries[j].name + " avant de le retirer"
        return
      }
    }
    if (isNewHost(host) && mounted) { error = "Démontez les partages avant de changer d'adresse"; return }
    if (!validMac(mac)) { error = "Adresse MAC invalide : " + mac; return }
    if (user !== "" && !/^[A-Za-z0-9._-]+$/.test(user)) { error = "Utilisateur SSH invalide : " + user; return }

    var changedHost = isNewHost(host)
    var next = Object.assign({}, root.settings, {
      host: host,
      shares: shares,
      macAddress: mac,
      wolPort: wolPortField.value,
      sshUser: user,
      sshPort: sshPortField.value,
      sshKey: sshKeyField.text.trim(),
      sshPassword: sshPassField.text,
      refreshIntervalSec: refreshField.value
    })
    delete next.exportPath
    root.settings = next
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
    error = ""
    showSettings = false
    keyCatcher.forceActiveFocus()
    detectedExports = []
    if (changedHost) {
      checked = false
      Qt.callLater(root.refresh)
    }
  }

  function isNewHost(host) { return host !== root.host }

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
  // "mounted <mount point> <source>" for each mount under mountBase.
  Process {
    id: statusProc
    command: ["bash", "-c",
      "timeout 1 bash -c '</dev/tcp/\"$0\"/2049' \"$1\" 2>/dev/null && echo reachable; " +
      "findmnt -rn -o TARGET,SOURCE 2>/dev/null | while read -r t s; do " +
      "case $t in \"$2\"/*) echo \"mounted $t $s\";; esac; done; true",
      "_", root.host, root.mountBase]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.parseStatus(text) }
  }

  Process {
    id: detectProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.parseExports(text) }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim()
        if (msg !== "") root.error = "Détection impossible : " + msg.split("\n")[0]
      }
    }
  }

  ListModel { id: draftModel }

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
      root.busyName = ""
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
      if (b === Qt.RightButton && root.mounted) root.openFiles("")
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
            text: root.shareEntries.length > 1 ? "PARTAGES NFS" : "PARTAGE NFS"
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Text {
            textFormat: Text.PlainText
            visible: root.shareEntries.length === 0
            width: parent.width
            text: "Aucun partage : ajoutez-en dans les réglages"
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
          }

          Repeater {
            model: root.shareEntries

            delegate: Item {
              id: shareRow
              required property var modelData
              readonly property bool isMounted: root.isMounted(modelData)
              readonly property bool working: root.busy && root.busyName === modelData.name

              width: parent.width
              height: Math.max(shareText.implicitHeight, shareButtons.implicitHeight)

              Column {
                id: shareText
                anchors.left: parent.left
                anchors.right: shareButtons.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: shareRow.modelData.name
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: shareRow.isMounted
                  elide: Text.ElideRight
                }
                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: shareRow.modelData.path
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideMiddle
                }
              }

              Row {
                id: shareButtons
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)

                Button {
                  width: Style.space(104)
                  // nf-md-eject when mounted, nf-md-folder_network otherwise.
                  iconText: shareRow.isMounted ? "\u{f01ea}" : "\u{f0318}"
                  iconSpinning: shareRow.working
                  text: shareRow.working ? "…" : (shareRow.isMounted ? "Démonter" : "Monter")
                  tooltipText: shareRow.modelData.path + "  →  " + shareRow.modelData.mountPoint
                  fontSize: Style.font.bodySmall
                  foreground: root.fg
                  fontFamily: root.fontFamily
                  bordered: true
                  enabled: !root.busy && (shareRow.isMounted || root.reachable)
                  opacity: enabled || shareRow.working ? 1 : 0.4
                  onClicked: shareRow.isMounted ? root.unmountShare(shareRow.modelData) : root.mountShare(shareRow.modelData)
                }

                Button {
                  iconText: "\u{f0770}"
                  tooltipText: "Ouvrir " + shareRow.modelData.mountPoint
                  fontSize: Style.font.bodySmall
                  foreground: root.fg
                  fontFamily: root.fontFamily
                  bordered: true
                  enabled: shareRow.isMounted && !root.busy
                  opacity: enabled ? 1 : 0.4
                  onClicked: root.openFiles(shareRow.modelData.mountPoint)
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

          PanelSeparator { foreground: root.fg }

          PanelSectionHeader {
            text: "PARTAGES NFS"
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Repeater {
            model: draftModel

            delegate: Item {
              id: draftRow
              required property int index
              required property string path
              readonly property bool locked: root.isPathMounted(draftRow.path)

              width: parent.width
              height: draftField.implicitHeight

              TextField {
                id: draftField
                anchors.left: parent.left
                anchors.right: removeShare.left
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                text: draftRow.path
                readOnly: draftRow.locked
                opacity: draftRow.locked ? 0.6 : 1
                foreground: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                onTextEdited: draftModel.setProperty(draftRow.index, "path", text)
                onAccepted: root.saveSettings()
                Keys.onEscapePressed: { root.showSettings = false; keyCatcher.forceActiveFocus() }
                placeholderText: "/mnt/Pool/Share"
              }

              PanelActionButton {
                id: removeShare
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                // nf-md-close
                iconText: "\u{f0156}"
                tooltipText: draftRow.locked ? "Monté : démontez-le pour le retirer" : "Retirer"
                foreground: root.fg
                fontFamily: root.fontFamily
                enabled: !draftRow.locked
                opacity: enabled ? 1 : 0.4
                onClicked: draftModel.remove(draftRow.index)
              }
            }
          }

          Row {
            id: shareEditActions
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing) / 2

            Button {
              width: shareEditActions.cellWidth
              // nf-md-plus
              iconText: "\u{f0415}"
              text: "Ajouter"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              enabled: draftModel.count < 32
              opacity: enabled ? 1 : 0.4
              onClicked: root.addDraftShare("")
            }

            Button {
              width: shareEditActions.cellWidth
              // nf-md-magnify
              iconText: "\u{f0349}"
              iconSpinning: detectProc.running
              text: "Détecter"
              tooltipText: "Lister les exports du NAS (showmount -e)"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              enabled: !detectProc.running
              opacity: enabled ? 1 : 0.4
              onClicked: root.detectExports()
            }
          }

          Column {
            visible: root.detectedExports.length > 0
            width: parent.width

            Repeater {
              model: root.detectedExports

              delegate: Button {
                required property string modelData
                width: parent.width
                leftAlign: true
                // nf-md-plus
                iconText: "\u{f0415}"
                text: modelData
                tooltipText: "Ajouter ce partage"
                fontSize: Style.font.bodySmall
                foreground: root.dim
                fontFamily: root.fontFamily
                onClicked: root.addDraftShare(modelData)
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          PanelSectionHeader {
            text: "RÉVEIL"
            foreground: root.fg
            fontFamily: root.fontFamily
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
