import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// External drives bar widget, the "Safely remove hardware" of Windows. It
// appears only while a hot-plugged drive is connected and lists each drive
// with its filesystems: mount, unmount, open in Files, and eject (unmount
// everything, then power the drive off through udisks, see bin/eject).
// Drives are re-read when udev reports a block device change or the mount
// table changes; nothing polls.
Panel {
  id: root
  moduleName: "alex.eject"
  ipcTarget: "alex.eject"

  readonly property string binDir: decodeURIComponent(Qt.resolvedUrl("bin").toString().replace(/^[a-z]+:\/\//, ""))

  // [{ path, name, detail, parts: [{ path, name, fstype, size, mountpoint, encrypted }] }]
  property var drives: []
  // Device path being acted on, so only its row spins.
  property string busyPath: ""
  readonly property bool busy: busyPath !== ""
  property string error: ""
  property string info: ""

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  visible: drives.length > 0
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onDrivesChanged: if (drives.length === 0 && opened) close()
  onOpenedChanged: if (opened) { error = ""; info = ""; refresh() }
  Component.onCompleted: refresh()

  function validDevice(path) { return /^\/dev\/[A-Za-z0-9_\/-]+$/.test(path) && path.indexOf("..") < 0 }

  function clean(value, max) {
    return String(value === null || value === undefined ? "" : value).replace(/[\x00-\x1f]/g, "").trim().substring(0, max || 64)
  }

  // For notification bodies, which may render markup.
  function escapeMarkup(value) {
    return String(value).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  }

  function formatSize(bytes) {
    var n = Number(bytes) || 0
    if (n >= 1e12) return strings.t("size.tb").arg(Commons.I18n.formatNumber(n / 1e12, 1))
    if (n >= 1e9) return strings.t("size.gb").arg(Commons.I18n.formatNumber(n / 1e9, n >= 1e11 ? 0 : 1))
    return strings.t("size.mb").arg(Commons.I18n.formatNumber(Math.round(n / 1e6), 0))
  }

  function refresh() {
    if (listProc.running) refreshTimer.restart()
    else listProc.running = true
  }

  function partFrom(node) {
    var mps = Array.isArray(node.mountpoints) ? node.mountpoints.filter(function(m) { return m }) : []
    var fstype = clean(node.fstype, 24)
    var mountpoint = mps.length > 0 ? clean(mps[0], 512) : ""
    // An unlocked LUKS volume carries the filesystem one level down.
    if (fstype === "crypto_LUKS" && Array.isArray(node.children) && node.children.length > 0) {
      var inner = node.children[0]
      var innerMps = Array.isArray(inner.mountpoints) ? inner.mountpoints.filter(function(m) { return m }) : []
      return { path: clean(inner.path, 128), name: clean(node.label, 64) || clean(node.name, 32), fstype: clean(inner.fstype, 24),
               size: node.size, mountpoint: innerMps.length > 0 ? clean(innerMps[0], 512) : "", encrypted: false }
    }
    return { path: clean(node.path, 128), name: clean(node.label, 64) || clean(node.name, 32), fstype: fstype,
             size: node.size, mountpoint: mountpoint, encrypted: fstype === "crypto_LUKS" }
  }

  function parseDrives(raw) {
    var data
    try { data = JSON.parse(String(raw || "")) } catch (e) { return }
    var list = data && Array.isArray(data.blockdevices) ? data.blockdevices : []
    var out = []
    for (var i = 0; i < list.length && out.length < 16; i++) {
      var d = list[i]
      if (!d || d.type !== "disk" || !validDevice(String(d.path))) continue
      if (!(d.hotplug === true || d.rm === true || d.tran === "usb")) continue
      if (!(Number(d.size) > 0)) continue
      var parts = []
      var children = Array.isArray(d.children) ? d.children : []
      for (var j = 0; j < children.length && parts.length < 16; j++) {
        if (children[j] && children[j].fstype && validDevice(String(children[j].path))) parts.push(partFrom(children[j]))
      }
      if (parts.length === 0 && d.fstype) parts.push(partFrom(d))
      parts = parts.filter(function(p) { return validDevice(p.path) && p.fstype !== "swap" })
      var model = (clean(d.vendor, 32) + " " + clean(d.model, 64)).trim()
      var labelled = parts.filter(function(p) { return p.name !== "" && p.name !== String(d.name) && !/^[a-z]+[0-9]+$/.test(p.name) })
      out.push({
        path: String(d.path),
        name: labelled.length > 0 ? labelled[0].name : (model || clean(d.name, 32)),
        detail: [model, formatSize(d.size)].filter(function(s) { return s !== "" }).join(" · "),
        parts: parts
      })
    }
    drives = out
  }

  function run(cmd, path, kind, payload) {
    if (actionProc.running) return
    error = ""
    info = ""
    busyPath = path
    actionProc.kind = kind
    actionProc.payload = payload || ({})
    actionProc.command = cmd
    actionProc.running = true
  }

  function mountPart(part, readOnly) {
    var cmd = ["udisksctl", "mount", "-b", part.path, "--no-user-interaction"]
    if (readOnly) cmd = cmd.concat(["-o", "ro"])
    run(cmd, part.path, readOnly ? "mount-ro" : "mount", part)
  }
  function unmountPart(part) { run(["udisksctl", "unmount", "-b", part.path, "--no-user-interaction"], part.path, "unmount", part) }
  function unlockPart(part) { Quickshell.execDetached(["udisksctl", "unlock", "-b", part.path]) }
  function ejectDrive(drive) { run([root.binDir + "/eject", drive.path], drive.path, "eject", drive) }

  function openPath(path) {
    Quickshell.execDetached(["xdg-open", path])
    close()
  }

  function notify(title, body) {
    Quickshell.execDetached(["omarchy-notification-send", "-g", "\u{f01ea}", escapeMarkup(title), escapeMarkup(body)])
  }

  function lastLine(text) {
    var lines = String(text || "").trim().split("\n")
    var line = lines[lines.length - 1] || ""
    var at = line.lastIndexOf(": ")
    return clean(at >= 0 ? line.substring(at + 2) : line, 200)
  }

  function finished(exitCode, stdout, stderr) {
    var kind = actionProc.kind
    var payload = actionProc.payload
    busyPath = ""
    if (kind === "eject") {
      if (exitCode === 0) {
        var unmountedOnly = String(stdout).indexOf("UNMOUNTED_ONLY") === 0
        var body = strings.t(unmountedOnly ? "safe.unmounted" : "safe.body").arg(payload.name)
        info = body
        notify(strings.t("safe.title"), body)
      } else if (String(stderr).indexOf("BUSY ") === 0) {
        var who = clean(String(stderr).substring(5).split("\n")[0], 200)
        error = who !== "" ? strings.t("busy").arg(payload.name).arg(who) : strings.t("busy.unknown").arg(payload.name)
      } else {
        error = String(stderr).trim() !== "" ? strings.t("failed").arg(lastLine(stderr)) : strings.t("failed.code").arg(exitCode)
      }
    } else if (exitCode !== 0) {
      var msg = lastLine(stderr)
      if (kind === "mount" && payload.fstype === "ntfs") {
        // ntfs3 refuses to mount a dirty volume read-write; read-only still works.
        Qt.callLater(function() { root.mountPart(payload, true) })
        return
      }
      if (kind === "unmount" && /busy/i.test(msg)) error = strings.t("busy.unknown").arg(payload.name)
      else error = msg !== "" ? strings.t("failed").arg(msg) : strings.t("failed.code").arg(exitCode)
    } else if (kind === "mount-ro") {
      error = strings.t("dirty").arg(payload.name)
    }
    refresh()
  }

  Process {
    id: listProc
    command: ["lsblk", "-J", "-b", "-o", "NAME,PATH,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINTS,HOTPLUG,RM,TRAN,MODEL,VENDOR"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.parseDrives(text) }
  }

  Process {
    id: actionProc
    property string kind: ""
    property var payload: ({})
    property string output: ""
    property string errors: ""
    property int pending: 0
    property int exitCode: 0
    // Exit and both streams can arrive in any order: act once all three have.
    function settle() {
      if (--pending === 0) root.finished(exitCode, output, errors)
    }
    onStarted: { pending = 3; output = ""; errors = "" }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: { actionProc.output = text; actionProc.settle() } }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: { actionProc.errors = text; actionProc.settle() } }
    onExited: function(code) { exitCode = code; settle() }
  }

  // Coalesces bursts of udev and mount events into one lsblk.
  Timer { id: refreshTimer; interval: 250; onTriggered: root.refresh() }

  Process {
    id: udevWatch
    running: true
    command: ["udevadm", "monitor", "--udev", "--subsystem-match=block"]
    stdout: SplitParser { onRead: refreshTimer.restart() }
    onExited: restartWatch.start()
  }

  Process {
    id: mountWatch
    running: true
    command: ["findmnt", "--poll", "-n", "-o", "TARGET"]
    stdout: SplitParser { onRead: refreshTimer.restart() }
    onExited: restartWatch.start()
  }

  Timer {
    id: restartWatch
    interval: 5000
    onTriggered: {
      if (!udevWatch.running) udevWatch.running = true
      if (!mountWatch.running) mountWatch.running = true
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // nf-md-usb_flash_drive
    text: "\u{f129e}"
    active: root.busy
    tooltipText: strings.tn("tooltip", root.drives.length).arg(Commons.I18n.formatNumber(root.drives.length))
    onPressed: function(b) {
      if (b === Qt.RightButton && root.drives.length === 1) root.ejectDrive(root.drives[0])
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
    contentWidth: panel.fittedContentWidth(Style.space(440))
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

        PanelSectionHeader {
          text: strings.t("title").toUpperCase()
          foreground: root.fg
          fontFamily: root.fontFamily
        }

        Text {
          textFormat: Text.PlainText
          visible: root.drives.length === 0
          text: strings.t("empty")
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        Repeater {
          model: root.drives

          delegate: Column {
            id: driveBlock
            required property var modelData
            required property int index
            readonly property bool ejecting: root.busyPath === modelData.path

            width: column.width
            spacing: Style.space(8)

            PanelSeparator { foreground: root.fg; visible: driveBlock.index > 0 }

            Item {
              width: parent.width
              height: Math.max(driveText.implicitHeight, ejectButton.implicitHeight)

              Text {
                id: driveIcon
                textFormat: Text.PlainText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                // nf-md-harddisk
                text: "\u{f02ca}"
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
              }

              Column {
                id: driveText
                anchors.left: driveIcon.right
                anchors.leftMargin: Style.space(10)
                anchors.right: ejectButton.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: driveBlock.modelData.name
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                }
                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: driveBlock.modelData.detail
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              Button {
                id: ejectButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                // nf-md-eject
                iconText: "\u{f01ea}"
                iconSpinning: driveBlock.ejecting
                text: driveBlock.ejecting ? strings.t("working") : strings.t("eject")
                tooltipText: strings.t("eject.tooltip").arg(driveBlock.modelData.name)
                fontSize: Style.font.bodySmall
                foreground: root.fg
                fontFamily: root.fontFamily
                bordered: true
                enabled: !root.busy
                opacity: enabled || driveBlock.ejecting ? 1 : 0.4
                onClicked: root.ejectDrive(driveBlock.modelData)
              }
            }

            Repeater {
              model: driveBlock.modelData.parts

              delegate: Item {
                id: partRow
                required property var modelData
                readonly property bool isMounted: modelData.mountpoint !== ""
                readonly property bool working: root.busyPath === modelData.path

                width: driveBlock.width
                height: Math.max(partText.implicitHeight, partButtons.implicitHeight)

                Column {
                  id: partText
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(28)
                  anchors.right: partButtons.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: partRow.modelData.name
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: partRow.isMounted
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: (partRow.modelData.encrypted ? strings.t("encrypted") : partRow.modelData.fstype) + " · " + root.formatSize(partRow.modelData.size)
                      + " · " + (partRow.isMounted ? partRow.modelData.mountpoint : strings.t("not.mounted"))
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideMiddle
                  }
                }

                Row {
                  id: partButtons
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)

                  Button {
                    // nf-md-eject_outline when mounted, nf-md-folder_open otherwise.
                    iconText: partRow.isMounted ? "\u{f0b91}" : "\u{f0770}"
                    iconSpinning: partRow.working
                    text: partRow.working ? strings.t("working") : (partRow.isMounted ? strings.t("unmount") : strings.t("mount"))
                    fontSize: Style.font.bodySmall
                    foreground: root.fg
                    fontFamily: root.fontFamily
                    bordered: true
                    enabled: !root.busy
                    opacity: enabled || partRow.working ? 1 : 0.4
                    onClicked: {
                      if (partRow.isMounted) root.unmountPart(partRow.modelData)
                      else if (partRow.modelData.encrypted) root.unlockPart(partRow.modelData)
                      else root.mountPart(partRow.modelData, false)
                    }
                  }

                  Button {
                    // nf-md-folder_open
                    iconText: "\u{f0770}"
                    tooltipText: strings.t("open").arg(partRow.modelData.mountpoint)
                    fontSize: Style.font.bodySmall
                    foreground: root.fg
                    fontFamily: root.fontFamily
                    bordered: true
                    enabled: partRow.isMounted && !root.busy
                    opacity: enabled ? 1 : 0.4
                    onClicked: root.openPath(partRow.modelData.mountpoint)
                  }
                }
              }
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
