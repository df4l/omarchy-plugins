import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Ui

// Workspace switcher that also shows an icon per open window, grouped by the
// monitor each workspace lives on. Settings (shell.json layout entry):
//   maxIcons        - icons shown per workspace before "+N" (default 4)
//   groupByMonitor  - group workspaces per monitor with a separator (default true)
//   showMonitorName - prefix each group with the monitor name (default false)
BarWidget {
  id: root
  moduleName: "alex.workspaces"

  readonly property int maxIcons: setting("maxIcons", 4)
  readonly property bool groupByMonitor: setting("groupByMonitor", true)
  readonly property bool showMonitorName: setting("showMonitorName", false)
  readonly property int iconSize: Math.round(Style.font.body * 1.15)

  property var iconCache: ({})

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }

    return null
  }

  // Omarchy numbers workspaces in a block of ten per monitor: 1-10, 11-20, ...
  // (see default/hypr/monitor-workspaces.lua). Each monitor's block is shown
  // as slots 1-10.
  readonly property int slots: 10

  // Connector -> block, from the file Hyprland keeps them in.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function blockOfMonitor(monitor) {
    if (!monitor) return 0
    var block = root.blocks[monitor.name]
    if (block !== undefined) return block
    var active = monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    return active > 0 ? root.blockOf(active) : 0
  }

  // The first five slots of the monitor's block, any other existing ones of
  // that block, then workspaces of other blocks currently on this monitor.
  function workspaceIdsFor(monitor) {
    var block = root.blockOfMonitor(monitor)
    var base = block * root.slots
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var values = Hyprland.workspaces.values

    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.blockOf(id) === block) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (monitor && values[i].monitor && values[i].monitor.name === monitor.name) {
        guests.push(id)
      }
    }

    ids.sort(function(left, right) { return left - right })
    guests.sort(function(left, right) { return left - right })
    return ids.concat(guests)
  }

  function sortedMonitors() {
    var list = Hyprland.monitors.values.slice()
    list.sort(function(a, b) { return a.x !== b.x ? a.x - b.x : a.y - b.y })
    return list
  }

  // Groups of { monitor, ids }, one per monitor, left to right.
  function groups() {
    var monitors = root.sortedMonitors()
    var result = []
    for (var m = 0; m < monitors.length; m++) {
      result.push({ monitor: monitors[m], ids: root.workspaceIdsFor(monitors[m]) })
    }
    if (result.length === 0) result.push({ monitor: null, ids: root.workspaceIdsFor(null) })
    if (root.groupByMonitor) return result

    var flat = []
    for (var g = 0; g < result.length; g++) flat = flat.concat(result[g].ids)
    return [{ monitor: null, ids: flat }]
  }

  function windowClass(toplevel) {
    if (toplevel.wayland && toplevel.wayland.appId) return toplevel.wayland.appId
    var ipc = toplevel.lastIpcObject
    return ipc && ipc.class ? ipc.class : ""
  }

  function iconFor(appClass) {
    if (root.iconCache[appClass] !== undefined) return root.iconCache[appClass]

    var entry = appClass ? DesktopEntries.heuristicLookup(appClass) : null
    var icon = entry && entry.icon ? entry.icon : appClass
    var library = root.bar && root.bar.shell ? root.bar.shell.appLibrary : null
    var source = library ? library.iconSource(icon) : Quickshell.iconPath(icon, "application-x-executable")
    root.iconCache[appClass] = source
    return source
  }

  function windowsOf(workspace) {
    if (!workspace) return []
    var values = workspace.toplevels.values
    var result = []
    for (var i = 0; i < values.length; i++) {
      var cls = root.windowClass(values[i])
      result.push({ cls: cls, title: values[i].title || cls, icon: root.iconFor(cls) })
    }
    return result
  }

  function focusWorkspace(id) {
    if (!root.bar) return
    var expression = "hl.dsp.focus({ workspace = \"" + id + "\" })"
    // A slot of a monitor's own block: focus it on that monitor, like Omarchy does.
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      if (root.blockOfMonitor(monitors[i]) === root.blockOf(id)) {
        expression = "o.workspaces.focus(" + root.slotOf(id) + ", \"" + monitors[i].name + "\")"
        break
      }
    }
    root.bar.run("hyprctl dispatch " + Util.shellQuote(expression))
  }

  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)

  implicitWidth: groupsLayout.implicitWidth + trailingGap
  implicitHeight: groupsLayout.implicitHeight

  GridLayout {
    id: groupsLayout
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: Style.space(4)
    rowSpacing: Style.space(4)

    Repeater {
      model: root.groups()

      GridLayout {
        id: group
        required property var modelData
        required property int index

        columns: root.vertical ? 1 : -1
        rows: root.vertical ? -1 : 1
        columnSpacing: Style.space(1)
        rowSpacing: Style.space(2)

        // Separator between monitor groups
        Rectangle {
          visible: group.index > 0
          Layout.preferredWidth: root.vertical ? root.barSize * 0.5 : 1
          Layout.preferredHeight: root.vertical ? 1 : root.barSize * 0.5
          Layout.alignment: Qt.AlignCenter
          Layout.rightMargin: root.vertical ? 0 : Style.space(3)
          Layout.bottomMargin: root.vertical ? Style.space(3) : 0
          color: root.bar ? root.bar.barForeground : "white"
          opacity: 0.3
        }

        Text {
          visible: root.showMonitorName && !root.vertical && group.modelData.monitor !== null
          text: group.modelData.monitor ? group.modelData.monitor.name : ""
          color: root.bar ? root.bar.barForeground : "white"
          opacity: 0.5
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Math.round(Style.font.body * 0.75)
          Layout.alignment: Qt.AlignVCenter
          Layout.rightMargin: Style.space(2)
        }

        Repeater {
          model: group.modelData.ids

          WidgetButton {
            id: button
            required property int modelData

            readonly property var workspace: root.workspaceById(modelData)
            readonly property var windows: root.windowsOf(workspace)
            readonly property bool occupied: windows.length > 0
            readonly property bool focused: Hyprland.focusedWorkspace !== null && Hyprland.focusedWorkspace.id === modelData
            // Shown on its monitor, even if that monitor isn't focused
            readonly property bool visibleOnMonitor: workspace !== null && workspace.monitor !== null
              && workspace.monitor.activeWorkspace !== null && workspace.monitor.activeWorkspace.id === modelData
            readonly property int shownIcons: Math.min(windows.length, root.maxIcons)
            readonly property int overflow: windows.length - shownIcons
            readonly property color fg: focused ? (root.bar ? root.bar.urgent : Color.urgent)
              : (root.bar ? root.bar.barForeground : Color.foreground)

            bar: root.bar
            hasVisualContent: true
            labelVisible: false
            opacity: occupied || focused ? 1 : 0.5
            fixedWidth: root.vertical ? root.barSize : content.implicitWidth + Style.space(10)
            fixedHeight: root.vertical ? content.implicitHeight + Style.space(10) : root.barSize
            tooltipText: {
              var lines = ["Workspace " + modelData + (workspace && workspace.monitor ? " · " + workspace.monitor.name : "")]
              for (var i = 0; i < windows.length; i++) lines.push("  " + windows[i].title)
              return lines.join("\n")
            }
            onPressed: function() { root.focusWorkspace(modelData) }

            GridLayout {
              id: content
              anchors.centerIn: parent
              columns: root.vertical ? 1 : -1
              rows: root.vertical ? -1 : 1
              columnSpacing: Style.space(3)
              rowSpacing: Style.space(2)

              Text {
                text: root.slotOf(button.modelData) === root.slots ? "0" : String(root.slotOf(button.modelData))
                color: button.fg
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.body
                font.bold: button.focused
                renderType: Text.NativeRendering
                Layout.alignment: Qt.AlignCenter
              }

              Repeater {
                model: button.shownIcons

                Image {
                  required property int index
                  source: button.windows[index] ? button.windows[index].icon : ""
                  Layout.preferredWidth: root.iconSize
                  Layout.preferredHeight: root.iconSize
                  Layout.alignment: Qt.AlignCenter
                  sourceSize.width: root.iconSize * Screen.devicePixelRatio
                  sourceSize.height: root.iconSize * Screen.devicePixelRatio
                  fillMode: Image.PreserveAspectFit
                  asynchronous: true
                  smooth: true
                  opacity: button.focused || button.visibleOnMonitor ? 1 : 0.7
                }
              }

              Text {
                visible: button.overflow > 0
                text: "+" + button.overflow
                color: button.fg
                opacity: 0.7
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Math.round(Style.font.body * 0.75)
                Layout.alignment: Qt.AlignCenter
              }
            }

            // Underline: workspace currently displayed on its monitor
            Rectangle {
              visible: button.visibleOnMonitor
              anchors.bottom: root.vertical ? undefined : parent.bottom
              anchors.bottomMargin: 2
              anchors.horizontalCenter: root.vertical ? undefined : parent.horizontalCenter
              anchors.left: root.vertical ? parent.left : undefined
              anchors.verticalCenter: root.vertical ? parent.verticalCenter : undefined
              width: root.vertical ? 2 : content.implicitWidth
              height: root.vertical ? content.implicitHeight : 2
              radius: 1
              color: button.fg
              opacity: button.focused ? 1 : 0.6
            }
          }
        }
      }
    }
  }
}
