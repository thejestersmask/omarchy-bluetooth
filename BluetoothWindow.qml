import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Standalone theme-synced Bluetooth manager window opened from the bottom
// "Bluetooth Settings…" button in the bar dropdown. Shares live BlueZ state
// and actions with the bar panel so discovery and pending states stay in sync.
Item {
  id: root

  required property var panelRoot
  required property var strings
  property bool shown: false

  signal closeRequested()

  property bool _wasVisible: false
  property string filterText: ""
  property string focusArea: "list" // "header" | "list"
  property string focusedKey: ""
  property int focusedIndex: 0
  property bool actionFocused: false
  property bool cursorActive: false
  property var expandedGroups: ({})
  property int hyprRevision: 0

  function findOwnToplevel() {
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < list.length; i++) {
      var tl = list[i]
      if (!tl) continue
      var ipc = tl.lastIpcObject || null
      var cls = ipc && ipc.class ? String(ipc.class) : ""
      var title = ipc && ipc.title ? String(ipc.title) : String(tl.title || "")
      if (title === window.title && (cls === "" || cls === "org.quickshell")) return tl
    }
    return null
  }

  readonly property bool windowFloating: {
    var _ = root.hyprRevision
    var tl = root.findOwnToplevel()
    if (tl && tl.lastIpcObject && tl.lastIpcObject.floating !== undefined)
      return tl.lastIpcObject.floating === true
    return true
  }

  readonly property color background: Commons.Color.background
  readonly property color foreground: Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property color muted: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: panelRoot && panelRoot.bar && panelRoot.bar.fontFamily
    ? panelRoot.bar.fontFamily
    : Style.font.family
  readonly property color hoverFill: Style.hoverFillFor(foreground, accent)
  readonly property color selectedFill: Style.selectedFillFor(foreground, accent)

  readonly property var adapter: panelRoot ? panelRoot.adapter : null
  readonly property bool adapterEnabled: !!(adapter && adapter.enabled)
  readonly property bool adapterDiscovering: !!(adapter && adapter.discovering)
  readonly property var deviceGroups: panelRoot ? panelRoot.deviceGroups : ({ connected: [], known: [], discovered: [] })
  readonly property var allConnected: deviceGroups.connected || []
  readonly property var allKnown: deviceGroups.known || []
  readonly property var allDiscovered: adapterDiscovering ? (deviceGroups.discovered || []) : []

  readonly property var rows: Model.windowRows(
    deviceGroups,
    adapterDiscovering,
    expandedGroups,
    focusedKey,
    filterText
  )
  readonly property var rowsByKey: {
    var map = new Map()
    for (var i = 0; i < rows.length; i++) map.set(Model.rowKey(rows[i].dev), rows[i])
    return map
  }
  readonly property int focusedRowIndex: {
    if (!focusedKey) return -1
    for (var i = 0; i < rows.length; i++) {
      if (Model.rowKey(rows[i].dev) === focusedKey) return i
    }
    return -1
  }

  readonly property bool headerHasCursor: cursorActive && focusArea === "header"

  readonly property string headerSubtitle: {
    if (!adapter) return Commons.I18n.t("bluetooth.noAdapter")
    if (!adapterEnabled) return Commons.I18n.t("bluetooth.turnedOff")
    var parts = []
    if (allConnected.length > 0)
      parts.push(strings.tn("connectedCount", allConnected.length).arg(Commons.I18n.formatNumber(allConnected.length)))
    if (adapterDiscovering)
      parts.push(strings.t("scanningStatus"))
    else if (parts.length === 0)
      parts.push(strings.tn("pairedCount", allKnown.length).arg(Commons.I18n.formatNumber(allKnown.length)))
    return parts.join(" · ")
  }

  readonly property string footerSummary: {
    if (!adapter) return Commons.I18n.t("bluetooth.noAdapter")
    if (!adapterEnabled) return Commons.I18n.t("bluetooth.turnedOff")
    var parts = [
      strings.tn("connectedCount", allConnected.length).arg(Commons.I18n.formatNumber(allConnected.length)),
      strings.tn("pairedCount", allKnown.length).arg(Commons.I18n.formatNumber(allKnown.length))
    ]
    if (adapterDiscovering)
      parts.push(strings.tn("nearbyCount", allDiscovered.length).arg(Commons.I18n.formatNumber(allDiscovered.length)))
    return parts.join(" · ")
  }

  function sectionHeaderText(index) {
    if (index < 0 || index >= rows.length) return ""
    var current = rows[index]
    if (index > 0 && rows[index - 1].section === current.section) return ""
    var label = current.section === "connected"
      ? Commons.I18n.t("bluetooth.connected")
      : (current.section === "known"
        ? Commons.I18n.t("bluetooth.paired")
        : Commons.I18n.t("bluetooth.available"))
    return label + " · " + Commons.I18n.formatNumber(current.sectionTotal)
  }

  function toggleGroup(dev) {
    if (!dev || !dev.groupKey) return
    var next = Model.cloneMap(expandedGroups)
    if (dev.expanded) delete next[dev.groupKey]
    else next[dev.groupKey] = true
    expandedGroups = next
  }

  function selectHeader() {
    cursorActive = true
    focusArea = "header"
    focusedKey = ""
    focusedIndex = 0
    actionFocused = false
  }

  function selectRow(index, action) {
    if (index < 0 || index >= rows.length) return
    var row = rows[index]
    var key = Model.rowKey(row.dev)
    focusArea = "list"
    focusedKey = key
    focusedIndex = index
    actionFocused = !!(action && (row.section === "connected" || row.section === "known") && !row.dev.groupKey)
  }

  function revealRow(index) {
    if (index >= 0 && index < listModel.count)
      Qt.callLater(function() {
        if (index >= 0 && index < listModel.count)
          deviceListView.positionViewAtIndex(index, ListView.Contain)
      })
  }

  function moveCursor(delta) {
    pointerGate.reset()
    reselectCursor()
    if (!cursorActive) {
      cursorActive = true
      if (rows.length > 0) {
        selectRow(delta < 0 ? rows.length - 1 : 0, false)
        revealRow(focusedIndex)
      } else {
        selectHeader()
      }
      return
    }

    if (focusArea === "header") {
      if (delta > 0 && rows.length > 0) {
        selectRow(0, false)
        revealRow(0)
      }
      return
    }

    if (rows.length === 0) {
      selectHeader()
      return
    }

    var next = focusedIndex + delta
    if (next < 0) {
      if (delta === -1) {
        selectHeader()
      } else {
        selectRow(0, false)
        revealRow(0)
      }
      return
    }
    if (next >= rows.length) {
      selectRow(rows.length - 1, false)
      revealRow(rows.length - 1)
      return
    }
    selectRow(next, false)
    revealRow(next)
  }

  function moveCursorH(delta) {
    reselectCursor()
    if (!cursorActive) { cursorActive = true; return }
    if (focusArea !== "list") return
    var row = focusedRowIndex >= 0 ? rows[focusedRowIndex] : null
    if (!row || !row.dev || row.dev.groupKey) return
    if (row.section !== "connected" && row.section !== "known") return
    if (delta > 0) actionFocused = true
    else if (delta < 0) actionFocused = false
  }

  function activateRow(row) {
    if (!row || !row.dev || !panelRoot) return
    if (row.dev.groupKey) {
      toggleGroup(row.dev)
      return
    }
    var dev = panelRoot.deviceFor(row.dev)
    if (!dev) return
    if (dev.connected) panelRoot.disconnectDevice(dev)
    else panelRoot.connectDevice(dev)
  }

  function forgetRow(row) {
    if (!row || !row.dev || row.dev.groupKey || !panelRoot) return
    if (row.section !== "connected" && row.section !== "known") return
    var dev = panelRoot.deviceFor(row.dev)
    if (dev) panelRoot.forgetDevice(dev)
  }

  function activateCursor() {
    if (!reselectCursor()) return
    if (focusArea === "header") {
      if (panelRoot) panelRoot.toggleBluetooth()
      return
    }
    var idx = focusedRowIndex
    if (idx < 0 || idx >= rows.length) return
    var row = rows[idx]
    if (actionFocused) forgetRow(row)
    else activateRow(row)
  }

  function activateFromSearch() {
    if (rows.length === 0) return
    var idx = (cursorActive && focusArea === "list" && focusedRowIndex >= 0) ? focusedRowIndex : 0
    cursorActive = true
    selectRow(idx, false)
    revealRow(idx)
    activateRow(rows[idx])
  }

  function deleteSelected() {
    if (!reselectCursor() || focusArea !== "list") return
    var idx = focusedRowIndex
    if (idx < 0 || idx >= rows.length) return
    forgetRow(rows[idx])
  }

  function reselectCursor() {
    if (focusArea === "header") return true
    if (focusedKey) {
      for (var i = 0; i < rows.length; i++) {
        if (Model.rowKey(rows[i].dev) === focusedKey) {
          var canAction = (rows[i].section === "connected" || rows[i].section === "known") && !rows[i].dev.groupKey
          focusedIndex = i
          actionFocused = canAction && actionFocused
          return true
        }
      }
    }

    cursorActive = false
    actionFocused = false
    if (rows.length > 0) {
      var clamped = Math.max(0, Math.min(focusedIndex, rows.length - 1))
      focusedIndex = clamped
      focusedKey = Model.rowKey(rows[clamped].dev)
      focusArea = "list"
    } else {
      focusArea = "header"
      focusedKey = ""
      focusedIndex = 0
    }
    return false
  }

  function clearFilter() {
    if (searchField) searchField.text = ""
    filterText = ""
  }

  function onWindowShown() {
    clearFilter()
    expandedGroups = ({})
    pointerGate.reset()
    actionFocused = false
    cursorActive = false
    if (rows.length > 0) {
      focusArea = "list"
      focusedIndex = 0
      focusedKey = Model.rowKey(rows[0].dev)
    } else {
      focusArea = "header"
      focusedIndex = 0
      focusedKey = ""
    }
    Qt.callLater(function() {
      if (root.shown && keyCatcher) keyCatcher.forceActiveFocus()
    })
    hyprRefreshTimer.restart()
  }

  Connections {
    target: Hyprland
    enabled: root.shown
    function onRawEvent(event) {
      switch (event.name) {
      case "openwindow": case "changefloatingmode": case "movewindowv2": case "windowtitlev2":
        hyprRefreshTimer.restart()
      }
    }
  }

  Timer {
    id: hyprRefreshTimer
    interval: 40
    onTriggered: {
      Hyprland.refreshToplevels()
      hyprSettleTimer.restart()
    }
  }

  Timer {
    id: hyprSettleTimer
    interval: 120
    onTriggered: root.hyprRevision++
  }

  function present() {
    if (window.visible) {
      window.requestActivate()
      Hyprland.dispatch("focuswindow title:^(Bluetooth Settings)$")
      Qt.callLater(function() {
        if (root.shown && keyCatcher) keyCatcher.forceActiveFocus()
      })
    }
  }

  onRowsChanged: Qt.callLater(reselectCursor)

  FloatingWindow {
    id: window
    title: "Bluetooth Settings"
    color: root.background
    implicitWidth: Style.space(620)
    implicitHeight: Style.space(660)
    minimumSize: Qt.size(Style.space(440), Style.space(380))
    visible: root.shown

    onVisibleChanged: {
      if (visible) {
        root._wasVisible = true
        root.onWindowShown()
      } else if (root._wasVisible) {
        root._wasVisible = false
        if (root.shown) root.closeRequested()
      }
    }

    Binding {
      target: window.contentItem
      property: "LayoutMirroring.enabled"
      value: Commons.I18n.rightToLeft
    }
    Binding {
      target: window.contentItem
      property: "LayoutMirroring.childrenInherit"
      value: true
    }

    PointerMoveGate {
      id: pointerGate
      referenceItem: windowContent
    }

    FocusScope {
      id: focusScope
      anchors.fill: parent
      focus: true

      Keys.priority: Keys.AfterItem
      Keys.onPressed: function(event) {
        if (searchField.activeFocus) return
        if (event.key === Qt.Key_PageDown) {
          root.moveCursor(8); event.accepted = true
        } else if (event.key === Qt.Key_PageUp) {
          root.moveCursor(-8); event.accepted = true
        } else if (event.key === Qt.Key_Home && root.rows.length > 0) {
          pointerGate.reset()
          root.cursorActive = true
          root.selectRow(0, false)
          root.revealRow(0)
          event.accepted = true
        } else if (event.key === Qt.Key_End && root.rows.length > 0) {
          pointerGate.reset()
          root.cursorActive = true
          root.selectRow(root.rows.length - 1, false)
          root.revealRow(root.rows.length - 1)
          event.accepted = true
        }
      }

      PanelKeyCatcher {
        id: keyCatcher
        anchors.fill: parent
        blocked: searchField.activeFocus
        onMoveRequested: function(dx, dy) {
          if (dy !== 0) root.moveCursor(dy)
          else if (dx !== 0) root.moveCursorH(dx)
        }
        onActivateRequested: if (root.cursorActive) root.activateCursor()
        onDeleteRequested: if (root.cursorActive) root.deleteSelected()
        onCloseRequested: {
          if (root.filterText !== "") {
            root.clearFilter()
          } else {
            root.closeRequested()
          }
        }
        onTextKey: function(t) {
          if (t === "/") {
            searchField.forceActiveFocus()
            searchField.selectAll()
          } else if (t === "b" || t === "B") {
            if (root.panelRoot) root.panelRoot.toggleBluetooth()
          }
        }

        ColumnLayout {
          id: windowContent
          anchors.fill: parent
          anchors.margins: Style.space(20)
          spacing: Style.space(12)

          // ---------- Header: icon · title · subtitle · power · close ----------
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(12)

            Text {
              textFormat: Text.PlainText
              text: root.panelRoot ? root.panelRoot.icon : "󰂯"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
              opacity: root.adapterEnabled ? 1.0 : 0.5
              Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: root.strings.t("windowTitle")
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: root.headerSubtitle.toUpperCase()
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
                elide: Text.ElideRight
              }
            }

            ToggleSwitch {
              id: powerSwitch
              visible: !!root.adapter
              checked: root.adapterEnabled
              hasCursor: root.headerHasCursor
              foreground: root.foreground
              Layout.alignment: Qt.AlignVCenter
              onHovered: function(on) { if (on) root.selectHeader() }
              onToggled: if (root.panelRoot) root.panelRoot.toggleBluetooth()

              PanelToolTip {
                visible: powerSwitch.containsMouse
                text: root.panelRoot ? root.panelRoot.toggleHint : ""
                fontFamily: root.fontFamily
              }
            }

            PanelActionButton {
              id: closeButton
              visible: !root.windowFloating
              iconText: "✕"
              fontSize: Style.font.bodySmall
              tooltipText: root.strings.t("closeWindow")
              foreground: root.dim
              hoverColor: root.foreground
              fontFamily: root.fontFamily
              Layout.alignment: Qt.AlignVCenter
              onClicked: root.closeRequested()
            }
          }

          // ---------- Search / filter bar ----------
          TextField {
            id: searchField
            Layout.fillWidth: true
            placeholderText: root.strings.t("searchPlaceholder")
            foreground: root.foreground
            accent: root.accent
            font.family: root.fontFamily
            horizontalPadding: Style.space(32)
            trailingPadding: clearFilterBtn.visible ? clearFilterBtn.width + Style.space(10) : Style.spacing.controlPaddingX
            enabled: !!root.adapter && root.adapterEnabled
            onEnabledChanged: if (!enabled && activeFocus) keyCatcher.forceActiveFocus()

            onTextChanged: {
              if (root.filterText !== text) {
                root.filterText = text
                if (deviceListView.count > 0) deviceListView.contentY = 0
              }
            }

            Keys.onDownPressed: {
              root.moveCursor(1)
            }
            Keys.onUpPressed: {
              root.moveCursor(-1)
            }
            Keys.onReturnPressed: root.activateFromSearch()
            Keys.onEnterPressed: root.activateFromSearch()
            Keys.onEscapePressed: {
              if (text !== "") {
                root.clearFilter()
              } else {
                keyCatcher.forceActiveFocus()
                root.closeRequested()
              }
            }
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_PageDown) {
                root.moveCursor(8); event.accepted = true
              } else if (event.key === Qt.Key_PageUp) {
                root.moveCursor(-8); event.accepted = true
              }
            }

            Text {
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: "󰍉"
              color: searchField.activeFocus ? root.foreground : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            PanelActionButton {
              id: clearFilterBtn
              visible: searchField.text !== ""
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              iconText: "✕"
              fontSize: Style.font.bodySmall
              tooltipText: root.strings.t("clearSearch")
              foreground: root.dim
              hoverColor: root.foreground
              fontFamily: root.fontFamily
              onClicked: {
                root.clearFilter()
                keyCatcher.forceActiveFocus()
              }
            }
          }

          PanelSeparator {
            Layout.fillWidth: true
            foreground: root.foreground
          }

          // ---------- Full scrollable device list ----------
          Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
              id: deviceListView
              anchors.fill: parent
              visible: root.rows.length > 0
              spacing: Style.space(4)
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              interactive: contentHeight > height
              currentIndex: -1

              ScrollBar.vertical: ScrollBar {
                id: listScrollBar
                policy: ScrollBar.AsNeeded
                minimumSize: 0.12
                contentItem: Rectangle {
                  visible: listScrollBar.size < 1.0
                  implicitWidth: Style.space(5)
                  implicitHeight: Style.space(40)
                  radius: width / 2
                  color: listScrollBar.pressed
                    ? Util.alpha(root.foreground, 0.55)
                    : (listScrollBar.hovered
                      ? Util.alpha(root.foreground, 0.38)
                      : Util.alpha(root.foreground, 0.22))
                  Behavior on color { ColorAnimation { duration: Style.duration(120) } }
                }
                background: Item { implicitWidth: Style.space(5) }
              }

              WheelScroll {
                flickable: deviceListView
                stepHeight: Style.space(52)
                gate: pointerGate
              }

              model: ListModel { id: listModel }

              function refreshRows() {
                var nextRows = root.rows
                var nextByKey = root.rowsByKey
                for (var i = listModel.count - 1; i >= 0; i--) {
                  if (!nextByKey.has(listModel.get(i).deviceKey)) listModel.remove(i)
                }
                for (var index = 0; index < nextRows.length; index++) {
                  var key = Model.rowKey(nextRows[index].dev)
                  var existing = index
                  while (existing < listModel.count && listModel.get(existing).deviceKey !== key) existing++
                  if (existing === listModel.count)
                    listModel.insert(index, { deviceKey: key })
                  else if (existing !== index)
                    listModel.move(existing, index, 1)
                }
              }

              Component.onCompleted: refreshRows()
              Connections {
                target: root
                function onRowsByKeyChanged() { deviceListView.refreshRows() }
              }

              delegate: Item {
                id: delegateItem
                required property string deviceKey
                required property int index
                readonly property var rowData: root.rowsByKey.get(deviceKey)
                readonly property string headerText: root.sectionHeaderText(index)

                width: deviceListView.width - (deviceListView.interactive ? listScrollBar.width + Style.space(8) : 0)
                height: delegateColumn.implicitHeight

                Column {
                  id: delegateColumn
                  width: parent.width
                  spacing: Style.space(8)
                  topPadding: delegateItem.index > 0 && delegateItem.headerText !== "" ? Style.space(8) : 0

                  PanelSeparator {
                    visible: delegateItem.index > 0 && delegateItem.headerText !== ""
                    foreground: root.foreground
                  }

                  PanelSectionHeader {
                    visible: delegateItem.headerText !== ""
                    text: delegateItem.headerText
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                  }

                  WindowDeviceRow {
                    width: parent.width
                    rowData: delegateItem.rowData
                    rowIndex: delegateItem.index
                  }
                }
              }
            }

            // ---------- Empty / no-match state ----------
            Column {
              visible: root.rows.length === 0
              anchors.centerIn: parent
              width: Math.min(parent.width - Style.space(32), Style.space(360))
              spacing: Style.space(12)

              Text {
                textFormat: Text.PlainText
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: !root.adapter
                  ? Commons.I18n.t("bluetooth.noBluetoothAdapter")
                  : (!root.adapterEnabled
                    ? Commons.I18n.t("bluetooth.turnOnToScan")
                    : (root.filterText.trim() !== ""
                      ? root.strings.t("noMatches").arg(root.filterText.trim())
                      : Commons.I18n.t("bluetooth.scanning")))
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }

              Button {
                visible: root.filterText.trim() !== "" && root.adapterEnabled
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.strings.t("clearSearch")
                foreground: root.foreground
                accent: root.accent
                fontFamily: root.fontFamily
                bordered: true
                onClicked: {
                  root.clearFilter()
                  keyCatcher.forceActiveFocus()
                }
              }
            }
          }

          PanelSeparator {
            Layout.fillWidth: true
            foreground: root.foreground
          }

          // ---------- Footer status & hints ----------
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(12)

            Text {
              textFormat: Text.PlainText
              Layout.fillWidth: true
              text: root.footerSummary
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Text {
              textFormat: Text.PlainText
              text: root.strings.t("shortcutsHint")
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }

  component WindowDeviceRow: CursorSurface {
    id: row
    required property var rowData
    required property int rowIndex

    readonly property var dev: rowData ? rowData.dev : null
    readonly property string sectionName: rowData ? rowData.section : ""
    readonly property bool isGroup: !!(dev && dev.groupKey)
    readonly property bool isConnected: !!(dev && dev.connected)
    readonly property bool isDiscovered: sectionName === "discovered"
    readonly property int devState: dev && dev.state !== undefined ? dev.state : -1
    readonly property string action: root.panelRoot ? root.panelRoot.pendingAction(dev ? dev.address : "") : ""
    readonly property bool rowSelected: root.cursorActive
      && root.focusArea === "list"
      && !!root.focusedKey
      && Model.rowKey(dev) === root.focusedKey
    readonly property bool forgetAvailable: (sectionName === "known" || sectionName === "connected") && !isGroup
    readonly property bool showForgetButton: forgetAvailable && rowSelected

    readonly property string actionLabel: {
      if (!dev || isGroup) return ""
      if (action === "forgetting") return Commons.I18n.t("bluetooth.forgetting")
      if (action === "disconnecting" || devState === 2) return Commons.I18n.t("bluetooth.disconnecting")
      if (action === "connecting" || devState === 3 || dev.pairing === true) return Commons.I18n.t("bluetooth.connecting")
      if (isConnected) return Commons.I18n.t("bluetooth.disconnect")
      if (isDiscovered) return Commons.I18n.t("bluetooth.pair")
      return Commons.I18n.t("bluetooth.connect")
    }

    readonly property string secondaryText: {
      if (!dev || isGroup) return ""
      var parts = []
      if (action === "forgetting") parts.push(Commons.I18n.t("bluetooth.forgetting"))
      else if (action === "disconnecting" || devState === 2) parts.push(Commons.I18n.t("bluetooth.disconnecting"))
      else if (action === "connecting" || devState === 3 || dev.pairing === true) parts.push(Commons.I18n.t("bluetooth.connecting"))
      else if (isConnected) {
        if (dev.batteryAvailable)
          parts.push(Commons.I18n.t("bluetooth.connectedStatus") + " · " + Commons.I18n.formatNumber(Math.round(dev.battery * 100)) + "%")
        else
          parts.push(Commons.I18n.t("bluetooth.connectedStatus"))
      }
      if (dev.address) parts.push(dev.address)
      return parts.join(" · ")
    }

    readonly property color iconColor: {
      if (isConnected || action !== "" || devState === 3 || (dev && dev.pairing)) return root.foreground
      return root.dim
    }

    hasCursor: rowSelected && !root.actionFocused
    current: isConnected
    foreground: root.foreground
    accent: root.accent
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: row.dev ? Qt.PointingHandCursor : Qt.ArrowCursor

      onPositionChanged: function(mouse) {
        if (!pointerGate.moved(row, mouse)) return
        root.cursorActive = true
        root.selectRow(row.rowIndex, false)
      }

      onClicked: function(mouse) {
        keyCatcher.forceActiveFocus()
        root.cursorActive = true
        root.selectRow(row.rowIndex, false)
        if (!row.rowData) return
        if (mouse.button === Qt.RightButton) {
          if (row.isConnected) root.activateRow(row.rowData)
          else if (row.forgetAvailable) root.forgetRow(row.rowData)
          return
        }
        root.activateRow(row.rowData)
      }
    }

    RowLayout {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: row.isGroup ? (row.dev.expanded ? "⌄" : "›") : (row.isConnected ? "󰂱" : "󰂯")
        color: row.iconColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          text: row.isGroup
            ? Model.deviceLabel(row.dev) + " (" + Commons.I18n.formatNumber(row.dev.groupCount) + ")"
            : (Model.deviceLabel(row.dev) || Commons.I18n.t("bluetooth.device"))
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: row.isConnected
          elide: Text.ElideRight
        }

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: row.secondaryText !== ""
          text: row.secondaryText
          color: row.isConnected ? root.dim : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: row.actionLabel !== "" && (row.rowSelected || row.action !== "" || row.devState === 2 || row.devState === 3 || !!(row.dev && row.dev.pairing))
        text: row.actionLabel
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        Layout.alignment: Qt.AlignVCenter
      }

      PanelActionButton {
        id: forgetBtn
        visible: row.showForgetButton
        iconText: "󰅙"
        tooltipText: Commons.I18n.t("bluetooth.forget")
        foreground: root.foreground
        hoverColor: root.foreground
        fontFamily: root.fontFamily
        hasCursor: row.rowSelected && root.actionFocused
        Layout.alignment: Qt.AlignVCenter
        HoverHandler {
          onPointChanged: if (hovered && pointerGate.moved(forgetBtn, point.position)) {
            root.cursorActive = true
            root.selectRow(row.rowIndex, true)
          }
        }
        onClicked: {
          keyCatcher.forceActiveFocus()
          root.cursorActive = true
          root.selectRow(row.rowIndex, true)
          root.forgetRow(row.rowData)
        }
      }
    }
  }
}
