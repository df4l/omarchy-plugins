import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// The print queue, once per session: a bar exists on every monitor, but one
// watcher feeds them all and each notification is sent once. bin/cups-queue
// listens to CUPS events and prints the queue as a JSON line when it changes.
Item {
  id: root

  readonly property string helper: decodeURIComponent(Qt.resolvedUrl("bin/cups-queue").toString().replace(/^[a-z]+:\/\//, ""))

  // { jobs: [{ id, name, mine, printer, state, kbytes, pages, created }],
  //   printers: [{ name, label, state, reasons }] }
  property var queue: ({ jobs: [], printers: [] })
  // "job:7" or "printer:NAME" while an action on it runs, "all" for cancel all.
  property string busyKey: ""
  property string error: ""
  // Printer name -> the problem last notified, so each is told once.
  property var notified: ({})

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // What keeps a printer from printing, as a string key, or "" when nothing does.
  function problemOf(printer) {
    var blocking = ["media-empty", "media-needed", "media-jam", "toner-empty", "marker-supply-empty", "cover-open",
                    "door-open", "offline", "output-area-full", "marker-waste-full", "input-tray-missing"]
    var list = printer ? printer.reasons : []
    for (var i = 0; i < list.length; i++) {
      var severity = /-(error|warning|report)$/.exec(list[i])
      var reason = list[i].replace(/-(error|warning|report)$/, "")
      if (blocking.indexOf(reason) < 0) continue
      // CUPS reports an unreachable printer as "offline-report"; any other
      // report or warning (one empty tray of two) doesn't stop the job.
      if (reason === "offline" || !severity || severity[1] === "error") return "problem." + reason
    }
    return printer && printer.state === 5 ? "problem.stopped" : ""
  }

  function lowInk(printer) {
    return !!printer && printer.reasons.some(function(r) { return /^(marker-supply|toner)-low(-|$)/.test(r) })
  }

  // Notification bodies are markup, and Omarchy decodes escapes before it reads
  // the tags, so "&lt;b&gt;" would still turn bold: swap the brackets instead.
  function plainText(value) {
    return String(value).replace(/&/g, "&amp;").replace(/</g, "\u2039").replace(/>/g, "\u203a")
  }

  function notify(title, body, urgency) {
    Quickshell.execDetached(["omarchy-notification-send", "-g", "\u{f042a}", "-u", urgency, plainText(title), plainText(body)])
  }

  function jobName(job) { return job.name !== "" ? job.name : strings.t("job.unnamed").arg(job.id) }

  function receive(line) {
    var data
    try { data = JSON.parse(line) } catch (e) { return }
    if (!data || !Array.isArray(data.jobs) || !Array.isArray(data.printers)) return
    queue = { jobs: data.jobs, printers: data.printers }

    var finished = Array.isArray(data.finished) ? data.finished : []
    for (var i = 0; i < finished.length; i++) {
      if (finished[i].state === 9) notify(strings.t("done.title"), strings.t("done.body").arg(jobName(finished[i])), "low")
      else notify(strings.t("aborted.title"), strings.t("aborted.body").arg(jobName(finished[i])), "normal")
    }

    var told = ({})
    for (var j = 0; j < data.printers.length; j++) {
      var printer = data.printers[j]
      var problem = problemOf(printer)
      // Pausing it from the panel is no news.
      if (problem !== "" && problem !== "problem.stopped" && notified[printer.name] !== problem)
        notify(printer.label, strings.t(problem), "normal")
      told[printer.name] = problem
    }
    notified = told
  }

  function run(action, target, key) {
    if (actionProc.running) return
    error = ""
    busyKey = key
    actionProc.command = target === "" ? [helper, action] : [helper, action, target]
    actionProc.running = true
  }

  function cancel(job) { run("cancel", String(job.id), "job:" + job.id) }
  function toggleHold(job) { run(job.state === 4 ? "release" : "hold", String(job.id), "job:" + job.id) }
  function togglePrinter(printer) { run(printer.state === 5 ? "resume" : "pause", printer.name, "printer:" + printer.name) }
  function cancelAll() { run("cancel-all", "", "all") }

  Process {
    id: watcher
    running: true
    command: [root.helper, "watch"]
    stdout: SplitParser { onRead: function(line) { root.receive(line) } }
    stderr: SplitParser { onRead: function(line) { console.warn("alex.print: " + line) } }
    onExited: function(code) {
      root.queue = { jobs: [], printers: [] }
      // 3: a Python module is missing, which a restart won't fix.
      if (code !== 3) restart.start()
    }
  }

  Timer { id: restart; interval: 10000; onTriggered: watcher.running = true }

  Process {
    id: actionProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = text.trim().split("\n").pop().substring(0, 200)
        if (message !== "") root.error = strings.t("failed").arg(message)
      }
    }
    onExited: root.busyKey = ""
  }
}
