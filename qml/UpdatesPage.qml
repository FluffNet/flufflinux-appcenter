import QtQuick
import "QueueText.js" as QueueText
import QtQuick.Controls
import QtQuick.Layouts
import "Bidi.js" as Bidi
import "ThemeColors.js" as ThemeColors
import "VersionDisplay.js" as VersionDisplay

Page {
    id: page
    objectName: "updatesPage"
    focusPolicy: Qt.ClickFocus
    readonly property var updateData: !visible || !window.backend ? ({state: "idle"})
        : typeof window.backend.updateStatus !== "undefined" ? window.backend.updateStatus : window.backend.updates
    readonly property var rows: !visible ? [] : !window.groupExtensions ? window.updateItems
        : window.updateItems.filter(row=>!window.isExtension(row)).concat(window.updateExtensionCard ? [window.updateExtensionCard] : [])
    FontInfo { id: checkingBaseFont; font: window.font }
    function cardWidth(row) { return window.appCardWidth }
    readonly property var rowsByKey: {
        const result = {}
        for (const row of rows) result["$" + row.key] = row
        return result
    }
    readonly property string membership: JSON.stringify(rows.map(row => row.key))
    readonly property string queueOrdering: JSON.stringify(rows.map(row => {
        const job=jobFor(row)
        return [row.key,job ? job.queuePosition || 0 : 0,job ? job.index : -1]
    }))
    ListModel { id: updateRows }
    function syncRows() {
        const scanOrder={}
        page.rows.forEach((row,index)=>scanOrder["$"+row.key]=index)
        const keys = page.rows.slice().sort((a, b) => {
            if(a.extensionGroup || b.extensionGroup) return a.extensionGroup ? 1 : -1
            const first=page.jobFor(a),second=page.jobFor(b)
            const originalOrder=scanOrder["$"+a.key]-scanOrder["$"+b.key]
            if (!first && !second) return originalOrder
            if (!first) return 1
            if (!second) return -1
            return Number(first.queuePosition || first.index+1)-Number(second.queuePosition || second.index+1)
                || Number(first.index || 0)-Number(second.index || 0) || originalOrder
        }).map(row => row.key)
        if (!keys.length) {
            if (updateRows.count) updateRows.clear()
            return
        }
        if (!updateRows.count) {
            updateRows.append(keys.map(updateKey => ({updateKey})))
            return
        }
        const present = new Set(keys)
        for (let row = updateRows.count - 1; row >= 0; --row)
            if (!present.has(updateRows.get(row).updateKey)) updateRows.remove(row)
        for (let row = 0; row < keys.length; ++row) {
            if (row < updateRows.count && updateRows.get(row).updateKey === keys[row]) continue
            let existing = row + 1
            while (existing < updateRows.count && updateRows.get(existing).updateKey !== keys[row]) ++existing
            if (existing < updateRows.count) updateRows.move(existing, row, 1)
            else updateRows.insert(row, {updateKey: keys[row]})
        }
        // Moving existing model rows preserves their controls, but also needs
        // fresh visual positions so queue order matches the model on screen.
        Qt.callLater(function() { cardMeasure.restart() })
    }
    onMembershipChanged: syncRows()
    onQueueOrderingChanged: syncRows()
    Component.onCompleted: syncRows()
    readonly property bool checking: updateData.state === "checking"
    readonly property bool hasUpdates: updateData.state === "ready" && rows.length > 0
    readonly property var skipped: updateData.skipped || []
    readonly property bool busy: !!window.backend && window.backend.busy
    readonly property bool updating: window.backendJobs.some(job => job.action === "update" && job.active && !job.cancelled)
    onUpdatingChanged: if (updating) changesDialog.close()
    readonly property bool compact: width < 600
    property real savedScrollY: 0
    property bool restoringScroll: true
    onVisibleChanged: {
        if (!visible) {
            restoringScroll = true; changesDialog.close()
            if (!updating) savedScrollY = 0
            if (window.backend && typeof window.backend.discardUpdateCheck === "function")
                window.backend.discardUpdateCheck()
        }
        else Qt.callLater(function() {
            if (!page.visible) return
            list.forceLayout()
            list.contentY = Math.max(list.originY, Math.min(page.savedScrollY,
                list.originY + Math.max(0, list.contentHeight - list.height)))
            page.restoringScroll = false
        })
    }
    readonly property var selected: (window.groupExtensions ? window.updateItems : rows).filter(row => row.selected)
    readonly property var selectableRows: rows.filter(row => !row.extensionGroup)
    readonly property var selectedApps: selected.filter(row => !row.extensionGroup && (!window.groupExtensions || !window.isExtension(row)))
    readonly property bool allSelected: selectableRows.length > 0 ? selectedApps.length === selectableRows.length : selected.length > 0
    readonly property var plannedSizes: {
        const sizes = {}
        if (!visible) return sizes
        for (const row of selected) for (const op of row.plan || []) {
            const key = row.installation + ":" + op.ref + ":" + op.commit
            sizes[key] = Number(op.downloadBytes || 0)
        }
        return sizes
    }
    readonly property real selectedBytes: {
        if (!visible) return 0
        const sizes = Object.assign({}, plannedSizes)
        // Use resolved transfer totals once jobs start, just as the install
        // page does. Completed pulls report actual bytes, including cache hits.
        // Apply these after the plans so a queued app's shared dependency
        // cannot overwrite an already-resolved total.
        const resolved = {}
        for (const row of selected) {
            const job = jobFor(row, true)
            if (!job) continue
            for (const op of job.operations || []) {
                const key = row.installation + ":" + op.ref + ":" + op.commit
                if (sizes[key] === undefined) continue
                const received = Number(op.receivedBytes || 0)
                const bytes = op.downloadProgress >= 1 ? received
                    : Math.max(received, Number(op.downloadBytes || 0))
                resolved[key] = Math.max(resolved[key] || 0, bytes)
            }
        }
        Object.assign(sizes, resolved)
        return Object.values(sizes).reduce((total, bytes) => total + bytes, 0)
    }
    function sizeText(bytes) { return window.formatDownloadBytes(bytes) }
    readonly property var updateJobsByKey: {
        const grouped = {}
        if (!visible) return grouped
        for (const job of window.backendJobs) {
            if (job.action !== "update") continue
            const key = "$" + job.key
            if (!grouped[key]) grouped[key] = []
            grouped[key].push(job)
        }
        return grouped
    }
    function jobFor(row, skipQueued) {
        const jobs = updateJobsByKey["$" + row.key] || []
        for (let index = jobs.length - 1; index >= 0; --index) {
            const job = jobs[index]
            // A current queued job has no resolved bytes; do not fall back to
            // a previous completed attempt or compare all its dependency refs.
            if (skipQueued && job.queued) return null
            // Finished history must not supply sizes/status for a later scan
            // of another release (including dependency-only refreshes).
            if (row.commit && (job.commit !== row.commit || job.oldCommit !== row.oldCommit)) continue
            // Execution can resolve a different dependency graph. Match the
            // scan that queued this job, while rendering its live operations.
            const scanPlan = job.scanPlan || job.plan
            if (!row.plan || !scanPlan || (row.plan.length === scanPlan.length
                && row.plan.every(op => scanPlan.some(other => op.ref === other.ref && op.commit === other.commit)))) return job
        }
        return null
    }
    function versionLabel(row) {
        const oldVersion = String(row.oldVersion || "").trim()
        const newVersion = String(row.newVersion || "").trim()
        if (!oldVersion) return newVersion + (newVersion && row.refresh === true ? " ("+qsTr("Refresh")+")" : "")
        if (!newVersion) return oldVersion
        return oldVersion === newVersion
            ? newVersion + " (" + qsTr("Refresh") + ")"
            : qsTr("%1 → %2").arg(oldVersion).arg(newVersion)
    }
    function versionMarkup(row) {
        return VersionDisplay.markup(row, window.darkMode, window.surfaceColor,
            window.textColor, qsTr("Refresh"), true)
    }
    function sourceLabel(row) {
        const parts = String(row.flatpakRef || "").split("/")
        return row.remote + (row.installation !== "user" ? " (" + qsTr("System") + ")" : "")
            + (parts.length === 4 ? " - " + parts[3] + (row.runtime ? " / " + parts[2] : "") : "")
            + (row.runtime ? " - " + qsTr("Runtime") : "")
    }
    background: Control { focusPolicy: Qt.ClickFocus }
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 28; anchors.rightMargin: 28
        anchors.topMargin: 26; anchors.bottomMargin: 20
        spacing: 14
        GridLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            columns: page.compact ? 1 : 2
            Label {
                objectName: "appUpdatesTitle"
                text: qsTr("App Updates"); color: window.textColor
                font.pixelSize: 32; font.weight: Font.DemiBold
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20
                Layout.fillWidth: true; Layout.minimumWidth: 0
                wrapMode: Text.Wrap
            }
            FluffButton {
                objectName: "updateActionButton"
                text: page.checking ? qsTr("Cancel") : page.hasUpdates
                    ? (page.allSelected ? qsTr("Update All Apps") : qsTr("Update selected apps"))
                    : qsTr("Check for App Updates")
                icon.name: page.checking ? "dialog-cancel" : page.hasUpdates ? "system-upgrade" : "view-refresh"
                contentItem: FluffButtonContent { monochromeIcon: true }
                Layout.alignment: Qt.AlignRight
                Layout.minimumWidth: 0
                Layout.maximumWidth: page.width - 56
                enabled: page.checking || (!window.networkOffline
                    && (!page.hasUpdates || page.selected.length > 0))
                onClicked: {
                    if (page.checking) window.backend.cancelUpdateCheck()
                    else if (page.hasUpdates) window.backend.installSelectedUpdates()
                    else window.backend.checkForUpdates()
                }
            }
        }
        Label {
            objectName: "updateDates"
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: window.mutedTextColor
            text: Bidi.format(qsTr("Apps were last updated: %1"), [page.updateData.lastUpdated || qsTr("Not recorded")], page.mirrored)
        }
        NetworkNotice {
            objectName: "updatesOfflineNote"
            networkState: "offline"; compact: true
            visible: window.networkOffline
            Layout.fillWidth: true
        }
        Label {
            objectName: "updatesError"; visible: !!page.updateData.error
            Layout.fillWidth: true; maximumLineCount: 3
            text: page.updateData.error || ""; textFormat: Text.PlainText; wrapMode: Text.Wrap; elide: Text.ElideRight; color: window.accentTextColor
            HoverHandler { id: errorHover }
            ToolTip.visible: errorHover.hovered
            ToolTip.text: text
        }
        Label {
            objectName: "updatesSkipped"
            visible: page.skipped.length > 0
            Layout.fillWidth: true; maximumLineCount: 3
            text: page.skipped.join("\n"); textFormat: Text.PlainText
            wrapMode: Text.Wrap; elide: Text.ElideRight; color: window.mutedTextColor
            HoverHandler { id: skippedHover }
            ToolTip.visible: skippedHover.hovered
            ToolTip.text: text
        }
        GridLayout {
            objectName: "updateSelectionControls"
            visible: page.rows.length > 0 && !page.updating; Layout.fillWidth: true
            Layout.minimumWidth: 0
            columns: page.compact ? 1 : 2
            UpdateCheckBox {
                Layout.row: 0; Layout.column: 0
                objectName: "selectAllUpdates"
                visible: page.selectableRows.length > 0
                Layout.minimumWidth: 0
                Layout.maximumWidth: page.width - 56
                text: qsTr("Select All"); enabled: !page.busy && page.updateData.state === "ready"
                checkState: page.allSelected ? Qt.Checked : page.selected.length ? Qt.PartiallyChecked : Qt.Unchecked
                nextCheckState: function() { return checkState === Qt.Checked ? Qt.Unchecked : Qt.Checked }
                onClicked: window.backend.selectAllUpdates(checkState === Qt.Checked)
            }
            Label {
                objectName: "updatesDownloadSummary"
                Layout.row: page.compact ? 1 : 0; Layout.column: page.compact ? 0 : 1
                Layout.columnSpan: 1
                Layout.minimumWidth: 0
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: window.mutedTextColor
                text: page.selectableRows.length ? Bidi.format(qsTr("%1 selected - Total size: %2"), [page.selectedApps.length, page.sizeText(page.selectedBytes)], page.mirrored)
                    : qsTr("Size: %1").arg(page.sizeText(page.selectedBytes))
                HoverHandler { id: downloadSummaryHover }
                ToolTip.visible: downloadSummaryHover.hovered
                ToolTip.text: qsTr("Required components update with selected apps. Shared components are counted once; cached data may reduce the download.")
            }
        }
        Item {
            objectName: "updatesContentArea"
            Layout.fillWidth: true; Layout.fillHeight: true
            Flickable {
                id: list
                objectName: "updatesList"
                visible: !page.checking
                anchors.fill: parent
                clip: true
                anchors.rightMargin: page.mirrored ? 0 : 12
                anchors.leftMargin: page.mirrored ? 12 : 0
                contentWidth: width
                contentHeight: layoutHeight
                readonly property int count: cards.count
                property real layoutHeight: 0
                property real uniformCardHeight: 170
                property real progressCenterY: 154
                function itemAtIndex(index) {
                    const slot = cards.itemAt(index)
                    return slot ? slot.loadedCard : null
                }
                function forceLayout() {
                    let height = 150
                    for (let index = 0; index < cards.count; ++index) {
                        const slot = cards.itemAt(index)
                        if (slot) height = Math.max(height, slot.measuredHeight)
                    }
                    window.fitAppCardHeight(height)
                    uniformCardHeight = window.appCardHeight
                    height = uniformCardHeight
                    let progressY = height - 16
                    for (let index = 0; index < cards.count; ++index) {
                        const card = itemAtIndex(index)
                        if (card && card.progressCenter >= 0) { progressY = card.progressCenter; break }
                    }
                    progressCenterY = progressY
                    let x = 0, y = 0, rowHeight = 0
                    for (let index = 0; index < cards.count; ++index) {
                        const slot = cards.itemAt(index)
                        if (!slot) continue
                        if (x > 0 && x + slot.width > width) {
                            x = 0; y += rowHeight + 8; rowHeight = 0
                        }
                        slot.x = page.mirrored ? width - x - slot.width : x
                        slot.y = y
                        slot.positioned = true
                        rowHeight = Math.max(rowHeight, slot.height)
                        x += slot.width + 8
                    }
                    layoutHeight = cards.count ? y + rowHeight : 0
                }
                onWidthChanged: cardMeasure.restart()
                onCountChanged: cardMeasure.restart()
                Connections { target: page; function onMirroredChanged() { cardMeasure.restart() } }
                Connections { target: window; function onAppCardHeightChanged() { cardMeasure.restart() } }
                Timer { id: cardMeasure; interval: 0; onTriggered: list.forceLayout() }
                onContentYChanged: if (page.visible && !page.restoringScroll) page.savedScrollY = contentY
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: PageScrollBar {
                    objectName: "updatesPageScrollBar"
                    parent: page.contentItem
                    anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right
                    visible: page.visible && size < 1
                }
                PageWheelScroll { scrollTarget: list }
                Repeater {
                    id: cards
                    model: updateRows
                    delegate: Item {
                        id: slot
                        required property string updateKey
                        readonly property var rowData: page.rowsByKey["$" + updateKey] || ({})
                        readonly property var loadedCard: cardLoader.item
                        property real measuredHeight: 170
                        property bool positioned: false
                        width: Math.min(list.width, page.cardWidth(rowData))
                        height: list.uniformCardHeight
                        onMeasuredHeightChanged: cardMeasure.restart()
                        onWidthChanged: cardMeasure.restart()
                        onHeightChanged: cardMeasure.restart()
                        Timer {
                            id: slotMeasure
                            interval: 0
                            onTriggered: if (cardLoader.item) slot.measuredHeight = cardLoader.item.cardContentHeight
                        }
                        Loader {
                            id: cardLoader
                            anchors.fill: parent
                            // Keep only visible cards and a short scroll buffer
                            // instantiated, even for hundreds of queued updates.
                            active: page.visible && slot.positioned && slot.y + slot.height >= list.contentY - 200
                                && slot.y <= list.contentY + list.height + 200
                            sourceComponent: Rectangle {
                    id: updateRow
                    readonly property string updateKey: slot.updateKey
                    readonly property var modelData: page.rowsByKey["$" + updateKey]
                        || ({key: updateKey, name: "", selected: false, remote: "", permissions: {state: "unchanged"}})
                    objectName: "updateRow-" + modelData.key
                    readonly property var job: modelData.extensionGroup ? null : page.jobFor(modelData)
                    readonly property bool queuedStatus: !!job && job.active && job.queued && !job.waitingStartup && !job.failed && !job.cancelling
                    readonly property bool selectionEnabled: !page.updating && !modelData.extensionGroup
                        && !page.busy && page.updateData.state === "ready"
                    readonly property var detailsApp: modelData.runtime || modelData.extensionGroup ? null
                        : window.findInstalled(modelData) || window.catalogApp(modelData.id)
                        || Object.assign({summary: "", description: "", screenshots: [], developer: "", category: "", license: "", homepage: ""}, modelData)
                    readonly property var permissionChanges: modelData.permissions || ({state:"unavailable", groups:[]})
                    readonly property bool spaciousDetails: !job
                        && (page.updating || modelData.runtime || permissionChanges.state === "unchanged")
                    readonly property int detailFontSize: spaciousDetails ? 16 : 13
                    readonly property real cardContentHeight: contents.implicitHeight + 24
                    readonly property real progressCenter: updateProgress.visible
                        ? contents.y + updateProgress.parent.y + updateProgress.y + updateProgress.height - 4 : -1
                    onProgressCenterChanged: cardMeasure.restart()
                    onCardContentHeightChanged: slotMeasure.restart()
                    Component.onCompleted: slotMeasure.restart()
                    color: cardHover.hovered && (selectionEnabled || modelData.extensionGroup) && !detailsButton.hovered
                        ? window.cardHoverColor : window.surfaceColor
                    radius: window.cornerRadius; border.color: window.borderColor
                    HoverHandler { id: cardHover }
                    MouseArea {
                        objectName: "updateSelectionArea"
                        anchors.fill: parent
                        enabled: updateRow.selectionEnabled
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: window.backend.selectUpdate(modelData.key, !modelData.selected)
                    }
                    ColumnLayout {
                        id: contents
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: page.updating ? 14 : 8
                        Item {
                            visible: !page.updating && !modelData.extensionGroup
                            Layout.preferredWidth: selectionBox.implicitWidth
                            Layout.preferredHeight: selectionBox.implicitHeight
                        UpdateCheckBox {
                            id: selectionBox
                            objectName: "selectUpdate-" + modelData.key
                            visible: !page.updating && !modelData.extensionGroup
                            checked: modelData.selected; enabled: updateRow.selectionEnabled
                            Accessible.name: qsTr("Update %1").arg(modelData.name)
                            onClicked: window.backend.selectUpdate(modelData.key, checked)
                        }
                        }
                        AbstractButton {
                            id: detailsButton
                            objectName: "updateAppDetailsButton"
                            Layout.fillWidth: true
                            focusPolicy: Qt.TabFocus
                            hoverEnabled: enabled
                            Accessible.ignored: !enabled
                            PointerFocusHandler {}
                            HoverHandler { enabled: detailsButton.enabled; cursorShape: Qt.PointingHandCursor }
                            enabled: !!updateRow.detailsApp
                            Accessible.name: Bidi.format(qsTranslate("AppCenter", "View details for %1"), [modelData.name], page.mirrored)
                            onClicked: window.openApp(updateRow.detailsApp)
                            background: Rectangle {
                                color: detailsButton.hovered || detailsButton.down ? window.hoverColor : "transparent"
                                radius: window.cornerRadius
                                border.color: detailsButton.visualFocus ? window.accentColor
                                    : detailsButton.hovered ? window.borderColor : "transparent"
                                border.width: detailsButton.visualFocus ? 2 : detailsButton.hovered ? 1 : 0
                            }
                            contentItem: RowLayout {
                                spacing: page.updating ? 14 : 8
                                AppIcon { objectName: "updateAppIcon"; icon: modelData.icon || ""; sourceSize: Qt.size(48, 48); Layout.preferredWidth: 40; Layout.preferredHeight: 40 }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Label { objectName: "updateAppName"; horizontalAlignment: Text.AlignLeft; text: modelData.name; textFormat: Text.PlainText; font.pixelSize: 16; font.weight: Font.DemiBold; color: window.textColor; Layout.fillWidth: true; wrapMode: Text.Wrap; maximumLineCount: 2; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14; Layout.minimumWidth: 0; elide: Text.ElideRight; ToolTip.visible: truncated && nameHover.hovered; ToolTip.text: text; HoverHandler { id: nameHover } }
                                    AppPublisher { objectName: "updateAppPublisher"; app: modelData; horizontalAlignment: Text.AlignLeft; Layout.fillWidth: true; maximumLineCount: 2; wrapMode: Text.Wrap }
                                }
                            }
                        }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: updateRow.spaciousDetails ? 8 : 4
                            Label { font.pixelSize: updateRow.detailFontSize; horizontalAlignment: Text.AlignHCenter; objectName: "updateVersion"; visible: !modelData.extensionGroup; text: page.versionMarkup(modelData); Accessible.name: page.versionLabel(modelData); textFormat: Text.RichText; color: window.textColor; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere }
                            Label {
                                objectName: "updateDownloadSize"
                                font.pixelSize: updateRow.detailFontSize
                                horizontalAlignment: Text.AlignHCenter
                                text: Bidi.format(qsTr("Size: %1"), [job && job.downloadTotalSize
                                    ? job.downloadTotalSize : page.sizeText(modelData.downloadBytes || 0)], page.mirrored)
                                color: window.mutedTextColor; Layout.fillWidth: true; wrapMode: Text.Wrap
                            }
                            Label { font.pixelSize: updateRow.detailFontSize; horizontalAlignment: Text.AlignHCenter; visible: !modelData.extensionGroup; text: page.sourceLabel(modelData); textFormat: Text.PlainText; color: window.mutedTextColor; Layout.fillWidth: true; wrapMode: Text.Wrap }
                            Label {
                                objectName: "updatePermissionsStatus"
                                horizontalAlignment: Text.AlignHCenter
                                visible: !page.updating && !modelData.runtime && updateRow.permissionChanges.state !== "unchanged"
                                text: updateRow.permissionChanges.state === "changed" ? qsTr("Permissions changed")
                                    : updateRow.permissionChanges.state === "unchanged" ? "" : qsTr("Permission comparison unavailable")
                                color: updateRow.permissionChanges.state === "changed"
                                    ? ThemeColors.readableText(Qt.color("#ff7139"), [window.surfaceColor], window.textColor)
                                    : window.accentTextColor
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                            }
                            FluffButton {
                                objectName: "viewExtensionsListButton"
                                visible: !!modelData.extensionGroup
                                Layout.fillWidth: true
                                text: qsTranslate("AppCenter", "View extensions list")
                                icon.name: "view-visible"
                                contentItem: FluffButtonContent { monochromeIcon: true }
                                onClicked: window.openExtensions(false)
                            }
                            FluffButton {
                                objectName: "viewUpdatePermissionChanges"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: !page.updating && !modelData.runtime && updateRow.permissionChanges.state === "changed"
                                text: qsTr("View Permission Changes"); icon.name: "object-locked"
                                contentItem: FluffButtonContent { monochromeIcon: true }
                                onClicked: { changesDialog.app = modelData; changesDialog.changes = updateRow.permissionChanges; changesDialog.open() }
                            }
                            Label {
                                objectName: updateRow.queuedStatus ? "" : "updateJobStatus"
                                horizontalAlignment: Text.AlignHCenter
                                readonly property bool queuedStatus: !!job && job.active && job.queued && !job.waitingStartup && !job.failed && !job.cancelling
                                // The shared installation display supplies normal
                                // transfer/deployment details. Keep actionable states.
                                visible: !!job && !job.waitingStartup && !queuedStatus && (!job.active || job.failed || job.error || job.cancelling
                                    || !updateProgress.planned || (job.index !== undefined && window.backend.review && window.backend.review.jobIndex === job.index))
                                text: job ? (queuedStatus ? QueueText.pending(job, qsTranslate("AppCenter", "Pending…"), page.mirrored) : window.jobStatus(job))
                                    + (job.error ? "\n" + window.jobError(job) : "") : ""
                                textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap
                                font.bold: queuedStatus
                                color: job && job.failed ? window.accentTextColor : queuedStatus ? window.textColor : window.mutedTextColor
                            }
                            StartupJobLoading { Layout.fillWidth: true; job: updateRow.job }
                            InstallationProgress {
                                id: updateProgress
                                objectName: "updateJobProgress"
                                Layout.fillWidth: true
                                job: updateRow.job
                            }
                            ExtensionProgress {
                                Layout.fillWidth: true
                                visible: !!modelData.extensionGroup && !!window.extensionProgress && window.extensionProgress.active
                            }
                            Item { visible: updateRow.queuedStatus; Layout.preferredHeight: queuedFooter.implicitHeight + 12 }
                        }
                    }
                    Label {
                        id: queuedFooter
                        objectName: updateRow.queuedStatus ? "updateJobStatus" : "queuedProgressPlaceholder"
                        visible: updateRow.queuedStatus
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: 12
                        y: list.progressCenterY - implicitHeight / 2
                        horizontalAlignment: Text.AlignHCenter
                        text: QueueText.pending(updateRow.job, qsTranslate("AppCenter", "Pending…"), page.mirrored); textFormat: Text.PlainText
                        font.bold: true; color: window.textColor
                        wrapMode: Text.Wrap
                    }

                }
                        }
                    }
                }
            }
            LoadingStatus {
                objectName: "updateCheckIndicator"
                anchors.centerIn: parent
                width: Math.min(600, parent.width)
                visible: page.checking
                text: qsTr("Checking for app updates…")
                value: Number(page.updateData.progress || 0)
                detail: !page.updateData.target ? "" : (page.updateData.phase === "plan" ? "" : qsTr("Source:")+" ")
                    + Bidi.format("%1",[String(page.updateData.target)],window.rtl)
                statusObjectName: "updateCheckStatus"
                spinnerObjectName: "updateCheckSpinner"
                percentageObjectName: "updateCheckPercentage"
                progressObjectName: "updateCheckProgress"
                detailObjectName: "updateCheckTarget"
            }
            PageStatusLabel {
                objectName: "updatesEmpty"
                font.pointSize: checkingBaseFont.pointSize * 1.25
                anchors.centerIn: parent; width: parent.width; horizontalAlignment: Text.AlignHCenter
                visible: page.rows.length === 0 && !page.checking && text.length > 0
                text: window.networkOffline ? ""
                    : page.updating ? qsTranslate("AppCenter", "Preparing…")
                    : page.updateData.state === "ready" && !page.updateData.error
                    ? (page.skipped.length ? qsTr("No app updates available from the sources that could be checked.") : qsTr("Your apps are up to date."))
                    : page.updateData.state === "cancelled" ? qsTr("App update check cancelled.")
                    : page.updateData.error ? qsTr("Could not check all app updates. Please try again.") : ""
                wrapMode: Text.Wrap
            }
        }
    }
    AppPermissionsDialog { id: changesDialog; changesView: true; onClosed: if (page.visible) page.forceActiveFocus(Qt.OtherFocusReason) }
}
