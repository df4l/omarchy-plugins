import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Print queue bar widget, the printer icon of the Windows taskbar. It appears
// only while documents are queued, turns urgent when the printer needs
// attention, and opens the queue: pause, resume or cancel each document, or
// pause the whole printer. Service.qml holds the queue and runs the actions.
Panel {
  id: root
  moduleName: "alex.print"
  ipcTarget: "alex.print"

  readonly property var service: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor("alex.print") : null
  // Not readonly, so `omarchy agent look plugin --set` can show a queue.
  property var queue: service ? service.queue : ({ jobs: [], printers: [] })
  readonly property var jobs: queue.jobs
  readonly property string busyKey: service ? service.busyKey : ""
  readonly property bool busy: busyKey !== ""
  readonly property bool hasProblem: !!service && queue.printers.some(function(p) { return service.problemOf(p) !== "" })
  readonly property int ownJobs: jobs.filter(function(j) { return j.mine }).length

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  visible: jobs.length > 0
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onJobsChanged: if (jobs.length === 0 && opened) close()
  onOpenedChanged: if (opened && service) service.error = ""

  function openSettings() {
    Quickshell.execDetached(["system-config-printer"])
    close()
  }

  function formatSize(kbytes) {
    if (kbytes >= 1000) return strings.t("size.mb").arg(Commons.I18n.formatNumber(kbytes / 1000, 1))
    return strings.t("size.kb").arg(Commons.I18n.formatNumber(Math.max(1, kbytes), 0))
  }

  function jobState(job) {
    if (job.state === 4) return strings.t("state.held")
    if (job.state === 5) return strings.t("state.printing")
    if (job.state === 6) return strings.t("state.stopped")
    return strings.t("state.waiting")
  }

  function jobDetail(job) {
    var parts = [jobState(job)]
    if (job.pages > 0) parts.push(strings.tn("pages", job.pages).arg(Commons.I18n.formatNumber(job.pages)))
    if (job.kbytes > 0) parts.push(formatSize(job.kbytes))
    if (job.created > 0)
      parts.push(new Date(job.created * 1000).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat))
    return parts.join(" · ")
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // nf-md-printer_alert, nf-md-printer
    text: root.hasProblem ? "\u{f042c}" : "\u{f042a}"
    labelText: root.jobs.length > 1 ? Commons.I18n.formatNumber(root.jobs.length) : ""
    active: root.hasProblem
    tooltipText: strings.tn("tooltip", root.jobs.length).arg(Commons.I18n.formatNumber(root.jobs.length))
    onPressed: function(b) {
      if (b === Qt.RightButton) root.openSettings()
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
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(600))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        anchors.fill: parent
        clip: contentHeight > height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: column.implicitHeight

        Column {
          id: column
          width: parent.width
          spacing: Style.space(14)

          PanelSectionHeader {
            text: strings.t("title").toUpperCase()
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Text {
            textFormat: Text.PlainText
            visible: root.jobs.length === 0
            text: strings.t("empty")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Repeater {
            model: root.queue.printers

            delegate: Column {
              id: printerBlock
              required property var modelData
              required property int index
              readonly property bool paused: modelData.state === 5
              readonly property string problem: root.service ? root.service.problemOf(modelData) : ""
              readonly property bool lowInk: !!root.service && root.service.lowInk(modelData)

              width: column.width
              spacing: Style.space(10)

              PanelSeparator { foreground: root.fg; visible: printerBlock.index > 0 }

              Item {
                width: parent.width
                height: Math.max(printerText.implicitHeight, pauseButton.implicitHeight)

                Text {
                  id: printerIcon
                  textFormat: Text.PlainText
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  text: "\u{f042a}"
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.title
                }

                Column {
                  id: printerText
                  anchors.left: printerIcon.right
                  anchors.leftMargin: Style.space(10)
                  anchors.right: pauseButton.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: printerBlock.modelData.label
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    visible: text !== ""
                    text: printerBlock.problem !== "" ? strings.t(printerBlock.problem)
                      : printerBlock.lowInk ? strings.t("ink.low") : ""
                    color: printerBlock.problem !== "" ? root.urgent : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.Wrap
                  }
                }

                Button {
                  id: pauseButton
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  // nf-md-play, nf-md-pause
                  iconText: printerBlock.paused ? "\u{f040a}" : "\u{f03e4}"
                  text: printerBlock.paused ? strings.t("resume") : strings.t("pause")
                  tooltipText: printerBlock.paused ? strings.t("resume.tooltip") : strings.t("pause.tooltip")
                  fontSize: Style.font.bodySmall
                  foreground: root.fg
                  fontFamily: root.fontFamily
                  bordered: true
                  enabled: !root.busy
                  opacity: enabled ? 1 : 0.4
                  onClicked: root.service.togglePrinter(printerBlock.modelData)
                }
              }

              Repeater {
                model: root.jobs.filter(function(j) { return j.printer === printerBlock.modelData.name })

                delegate: Item {
                  id: jobRow
                  required property var modelData
                  readonly property bool canHold: modelData.state === 3 || modelData.state === 4

                  width: printerBlock.width
                  height: Math.max(jobText.implicitHeight, jobButtons.implicitHeight)
                  opacity: root.busyKey === "job:" + modelData.id || root.busyKey === "all" ? 0.4 : 1

                  Column {
                    id: jobText
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(28)
                    anchors.right: jobButtons.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(2)

                    Text {
                      textFormat: Text.PlainText
                      width: parent.width
                      text: jobRow.modelData.name !== "" ? jobRow.modelData.name : strings.t("job.unnamed").arg(jobRow.modelData.id)
                      color: root.fg
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.bold: jobRow.modelData.state === 5
                      elide: Text.ElideMiddle
                    }
                    Text {
                      textFormat: Text.PlainText
                      width: parent.width
                      text: root.jobDetail(jobRow.modelData)
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }

                  Row {
                    id: jobButtons
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(6)
                    // CUPS only lets people change their own documents.
                    visible: jobRow.modelData.mine

                    PanelActionButton {
                      visible: jobRow.canHold
                      iconText: jobRow.modelData.state === 4 ? "\u{f040a}" : "\u{f03e4}"
                      tooltipText: jobRow.modelData.state === 4 ? strings.t("job.release") : strings.t("job.hold")
                      foreground: root.fg
                      fontFamily: root.fontFamily
                      enabled: !root.busy
                      onClicked: root.service.toggleHold(jobRow.modelData)
                    }
                    PanelActionButton {
                      // nf-md-close
                      iconText: "\u{f0156}"
                      tooltipText: strings.t("job.cancel")
                      foreground: root.fg
                      hoverColor: root.urgent
                      fontFamily: root.fontFamily
                      enabled: !root.busy
                      onClicked: root.service.cancel(jobRow.modelData)
                    }
                  }
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: text !== ""
            width: parent.width
            text: root.service ? root.service.error : ""
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
          }

          Row {
            spacing: Style.space(8)

            Button {
              visible: root.ownJobs > 1
              iconText: "\u{f0156}"
              text: strings.t("cancel.all")
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              enabled: !root.busy
              opacity: enabled ? 1 : 0.4
              onClicked: root.service.cancelAll()
            }
            Button {
              // nf-md-cog
              iconText: "\u{f0493}"
              text: strings.t("settings")
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.fontFamily
              bordered: true
              onClicked: root.openSettings()
            }
          }
        }
      }
    }
  }
}
