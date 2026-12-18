import QtQuick
import "QueueText.js" as QueueText
import "VersionDisplay.js" as VersionDisplay
import "Bidi.js" as Bidi
import QtQuick.Controls
import QtQuick.Layouts

Page {
    focusPolicy: Qt.ClickFocus
    id: page
    objectName: "downloadsPage"
    // Keep delegates alive while the backend replaces its progress snapshots.
    // Recreating a pressed card loses its mouse grab before release/click.
    readonly property bool hasExtensionCard: window.downloadQueue.jobs.length > 0 && !!window.queueExtensionCard
    onHasExtensionCardChanged: syncJobRows()
    ListModel { id: jobRows }
    function syncJobRows() {
        const keys = window.downloadQueue.displayJobs.map(job => job.index)
        if (hasExtensionCard) keys.push(-1000001)
        // Populate/clear in one model notification. Hundreds of individual
        // insertions/removals otherwise block navigation before the first frame.
        if (!keys.length) {
            if (jobRows.count) {
                jobRows.clear()
                scroll.forceLayout()
            }
            return
        }
        if (!jobRows.count) {
            jobRows.append(keys.map(jobIndex => ({jobIndex: jobIndex})))
            scroll.forceLayout()
            return
        }
        const present = new Set(keys)
        let changed = false
        for (let row = jobRows.count - 1; row >= 0; --row) {
            if (!present.has(jobRows.get(row).jobIndex)) {
                jobRows.remove(row)
                changed = true
            }
        }
        for (let row = 0; row < keys.length; ++row) {
            if (row < jobRows.count && jobRows.get(row).jobIndex === keys[row]) continue
            let existing = row + 1
            while (existing < jobRows.count && jobRows.get(existing).jobIndex !== keys[row]) ++existing
            if (existing < jobRows.count) jobRows.move(existing, row, 1)
            else jobRows.insert(row, {jobIndex: keys[row]})
            changed = true
        }
        if (changed) scroll.forceLayout()
    }
    Component.onCompleted: syncJobRows()
    StackView.onActivated: window.downloadQueue.markViewed()
    Connections {
        target: window.downloadQueue
        function onMembershipChanged() { page.syncJobRows() }
        function onAllActiveCountChanged() {
            if (page.StackView.status === StackView.Active) window.downloadQueue.markViewed()
        }
    }
    background: Control { focusPolicy: Qt.ClickFocus }
    header: ToolBar {
        focusPolicy: Qt.ClickFocus
        height: 72
        background: Rectangle {
            color: window.backgroundColor
            border.width: 0
            FluffSeparator { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom }
        }
        RowLayout {
            id: toolbar
            anchors.fill: parent; anchors.margins: 12
            readonly property real sideWidth: Math.max(backButton.implicitWidth, actions.implicitWidth)
            Item {
                Layout.preferredWidth: toolbar.sideWidth
                Layout.preferredHeight: backButton.implicitHeight
                FluffToolButton {
                    id: backButton
                    objectName: "downloadsBackButton"
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Back"); icon.name: mirrored ? "go-next" : "go-previous"
                    contentItem: FluffButtonContent { monochromeIcon: true }
                    onClicked: window.goBack()
                }
            }
            Label {
                id: titleLabel
                objectName: "downloadsTitle"
                Layout.fillWidth: true
                text: qsTr("Queue"); color: window.textColor
                font.pixelSize: 24; font.bold: true
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }
            // Equal side columns keep the title centered on the whole page.
            Item {
                Layout.preferredWidth: toolbar.sideWidth
                Layout.preferredHeight: actions.implicitHeight
                Row {
                    id: actions
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    FluffToolButton {
                        id: cancelDownloads
                        objectName: "cancelAllDownloadsButton"
                        visible: window.downloadQueue.allActiveCount > 0
                        text: qsTr("Cancel All")
                        icon.name: "dialog-cancel"
                        onClicked: window.requestCancelDownloads()
                    }
                    FluffToolButton {
                        id: clearHistory
                        objectName: "clearDownloadHistoryButton"
                        readonly property string label: qsTr("Clear History")
                        // Keep the title centered when translated labels are wide.
                        readonly property bool compact: cancelDownloads.visible
                            && cancelDownloads.implicitWidth + actions.spacing + labelWidth.advanceWidth
                                + leftPadding + rightPadding + 28 > (toolbar.width - titleLabel.implicitWidth) / 2 - toolbar.spacing
                        TextMetrics { id: labelWidth; font: clearHistory.font; text: clearHistory.label }
                        text: compact ? "" : label
                        Accessible.name: label
                        ToolTip.visible: compact && hovered
                        ToolTip.text: label
                        icon.name: "edit-clear-history"
                        enabled: window.downloadQueue.jobs.some(function(job) { return !job.active })
                        onClicked: if (window.backend) window.backend.clearDownloadHistory()
                    }
                }
            }
        }
    }
    CardFlowView {
        id: scroll
        // Reserve shared rows across virtualized cards. Keep their high-water
        // marks while the page is open so finishing a job never shifts actions up.
        property int headerHeight: 64
        property int versionHeight: 54
        function reserveRows(header, version) {
            headerHeight = Math.max(headerHeight, Math.ceil(header))
            versionHeight = Math.max(versionHeight, Math.ceil(version))
        }
        objectName: "downloadJobs"
        EmptySpaceFocus { parent: scroll }
        anchors.fill: parent
        anchors.margins: 24
        contentWidth: width
        clip: true
        spacing: 16
        // Only visible cards and a small look-ahead are instantiated. A long
        // completed queue must not keep hundreds of controls/images alive.
        widthFor: function(model) { return window.appCardWidth }
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: PageScrollBar {
            objectName: "downloadsPageScrollBar"
            // Keep the rail in the page gutter, outside the cards. The
            // trailing anchor mirrors to the left in RTL layouts.
            parent: page.contentItem
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            visible: page.visible && size < 1
        }
        model: jobRows
        delegate: AbstractButton {
            focusPolicy: Qt.NoFocus
            hoverEnabled: !!detailsApp || !!modelData.extensionGroup
            id: downloadCard
            readonly property int jobIndex: parent && parent.cardModel ? parent.cardModel.jobIndex : -1
            readonly property real cardContentHeight: implicitHeight
            readonly property var modelData: window.downloadQueue.jobsByIndex[jobIndex]
                || (jobIndex === -1000001 ? window.queueExtensionCard : null)
                || {id: "", name: "", active: false, operations: []}
            // Progress is not app identity. Keep catalog/publisher lookups
            // independent of a changing row's transfer/operation payload.
            readonly property string appId: modelData.id || ""
            readonly property string installation: modelData.installation || ""
            readonly property string installedBranch: modelData.installedBranch || ""
            readonly property bool addon: modelData.addon === true
            readonly property var installedApp: window.findInstalled({id: appId,
                installation: installation || undefined, installedBranch: installedBranch || undefined})
            readonly property var detailsApp: modelData.extensionGroup ? null : addon
                ? window.installedApps.find(item => modelData.parent
                    && item.installedRef === modelData.parent.installedRef
                    && item.installation === modelData.parent.installation) || null
                : modelData.runtime || String(modelData.flatpakRef || "").startsWith("runtime/") || !appId ? null : installedApp
                || window.catalogApp(appId)
                || Object.assign({summary: "", description: "", screenshots: [], developer: "", category: "", license: "", homepage: ""}, modelData)
            readonly property var appJob: window.jobForApp(installedApp)
            readonly property bool canOpen: !modelData.active && !modelData.failed
                && !modelData.cancelled && !modelData.runtime && !addon
                && !String(modelData.flatpakRef || "").startsWith("runtime/")
                && !!installedApp && (!appJob || !appJob.active)
            padding: 12
            Timer {
                id: measureRows
                interval: 0
                onTriggered: {
                    if (versionRows.width > 0 && detailsButton.width > 0)
                        scroll.reserveRows(detailsButton.implicitHeight, versionRows.implicitHeight)
                }
            }
            implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
            onClicked: if (detailsApp) window.openApp(detailsApp)
            HoverHandler { enabled: !!downloadCard.detailsApp; cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: window.cornerRadius
                color: (downloadCard.detailsApp || modelData.extensionGroup) && downloadCard.hovered ? window.cardHoverColor : window.surfaceColor
                border.color: window.borderColor
            }
            contentItem: ColumnLayout {
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.alignment: Qt.AlignTop
                    spacing: 14
                    AbstractButton {
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredHeight: scroll.headerHeight
                        Layout.fillHeight: false
                        implicitHeight: contentItem.implicitHeight
                        onImplicitHeightChanged: measureRows.restart()
                        Component.onCompleted: measureRows.restart()
                        focusPolicy: Qt.TabFocus
                        PointerFocusHandler {}
                        id: detailsButton
                        objectName: "downloadAppDetailsButton"
                        Layout.fillWidth: true
                        hoverEnabled: enabled
                        Accessible.ignored: !enabled
                        enabled: !!downloadCard.detailsApp
                        Accessible.name: Bidi.format(modelData.addon ? qsTr("View parent app details for %1") : qsTr("View details for %1"), [modelData.name], window.rtl)
                        onClicked: window.openApp(downloadCard.detailsApp)
                        background: Rectangle {
                            color: "transparent"; radius: window.cornerRadius
                            border.color: detailsButton.visualFocus ? window.accentColor : "transparent"
                            border.width: detailsButton.visualFocus ? 2 : 0
                        }
                        contentItem: RowLayout {
                            spacing: 14
                            AppIcon {
                                objectName: "downloadAppIcon"
                                Layout.preferredWidth: 40; Layout.preferredHeight: 40
                                Layout.alignment: Qt.AlignVCenter
                                sourceSize: Qt.size(64, 64)
                                Accessible.ignored: true
                                icon: modelData.icon || ""
                            }
                            ColumnLayout {
                                objectName: "downloadAppText"
                                Layout.fillWidth: true; spacing: 5
                                Label { objectName: "downloadAppName"; text: modelData.name; textFormat: Text.PlainText; wrapMode: Text.Wrap; maximumLineCount: 2; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14; elide: Text.ElideRight; font.pixelSize: 16; font.bold: true; color: window.textColor; Layout.fillWidth: true; Layout.minimumWidth: 0 }
                                AppPublisher { objectName: "downloadAppPublisher"; app: downloadCard.detailsApp; Layout.fillWidth: true }
                                Label {
                                    objectName: "downloadJobAction"
                                    Layout.fillWidth: true
                                    visible: !modelData.extensionGroup
                                    text: modelData.action === "uninstall" ? qsTr("Action: Remove")
                                        : modelData.action === "update" ? qsTr("Action: Update") : qsTr("Action: Install")
                                    color: window.textColor
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                        HoverHandler { enabled: detailsButton.enabled; cursorShape: Qt.PointingHandCursor }
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: scroll.versionHeight
                        ColumnLayout {
                            id: versionRows
                            width: parent.width
                            spacing: 6
                            onImplicitHeightChanged: measureRows.restart()
                            Component.onCompleted: measureRows.restart()
                            Label {
                                objectName: "downloadJobVersion"
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignTop
                                visible: modelData.action === "update" && !modelData.extensionGroup && text.length > 0
                                text: VersionDisplay.markup(modelData, window.darkMode, window.surfaceColor,
                                    window.textColor, qsTranslate("AppCenter", "Refresh"), true)
                                textFormat: Text.RichText
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WrapAnywhere
                                color: window.textColor
                            }
                            FluffButton {
                                visible: !!modelData.extensionGroup
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTranslate("AppCenter", "View extensions list")
                                icon.name: "view-visible"
                                contentItem: FluffButtonContent { monochromeIcon: true }
                                onClicked: window.openExtensions(true)
                            }
                            Label {
                                objectName: "queueExtensionsSize"
                                visible: !!modelData.extensionGroup && !!window.extensionProgress && window.extensionProgress.active === true
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTranslate("AppCenter", "Size: %1").arg(window.formatDownloadBytes(modelData.downloadBytes))
                                color: window.mutedTextColor
                            }
                        }
                    }
                    AppActionButton {
                        objectName: modelData.extensionGroup ? "cancelExtensionUpdatesButton" : "cancelDownloadButton"
                        blendWithCard: true; cardSurface: downloadCard.background.color
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: false
                        visible: modelData.extensionGroup ? extensionProgress.visible && extensionProgress.canCancel : modelData.active
                        text: qsTr("Cancel")
                        icon.name: "dialog-cancel"
                        onClicked: {
                            if (modelData.extensionGroup) window.requestCancelExtensions(extensionProgress.job.queueBatch)
                            else window.requestCancelJob(modelData.index)
                        }
                    }
                    ColumnLayout {
                        visible: modelData.failed === true && !modelData.active
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: false
                        Layout.preferredWidth: 176
                        Layout.maximumWidth: 176
                        spacing: 8
                        AppActionButton {
                            objectName: "retryDownloadButton"
                            blendWithCard: true; cardSurface: downloadCard.background.color
                            visible: modelData.canRetry === true
                            enabled: !window.backend || !window.backend.sourcesBusy
                            text: qsTr("Retry")
                            icon.name: "view-refresh"
                            onClicked: if (window.backend) window.backend.retryJob(modelData.index)
                        }
                        AppActionButton {
                            objectName: "clearFailedDownloadButton"
                            blendWithCard: true; cardSurface: downloadCard.background.color
                            Layout.fillWidth: false
                            visible: modelData.failed === true && !modelData.active
                            text: qsTr("Clear")
                            icon.name: "edit-clear-history"
                            Accessible.name: qsTr("Clear failed operation for %1").arg(modelData.name)
                            onClicked: if (window.backend) window.backend.clearFailedJob(modelData.index)
                        }
                    }
                    AppActionButton {
                        objectName: "openDownloadButton"
                        blendWithCard: true; cardSurface: downloadCard.background.color
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: false
                        visible: downloadCard.canOpen
                        text: qsTr("Open")
                        icon.name: "media-playback-start"
                        onClicked: if (window.backend && downloadCard.canOpen)
                            window.backend.launchApp(downloadCard.installedApp)
                    }
                    AppActionButton {
                        objectName: "clearCompletedDownloadButton"
                        blendWithCard: true; cardSurface: downloadCard.background.color
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: false
                        visible: !modelData.extensionGroup && !modelData.active && !modelData.failed && !downloadCard.canOpen
                        text: qsTr("Clear")
                        icon.name: "edit-clear-history"
                        onClicked: if (window.backend) window.backend.clearFinishedJob(modelData.index)
                    }
                }
                Label {
                    objectName: "downloadJobStatus"
                    Layout.fillWidth: true
                    visible: text.length > 0
                    // Successful history is represented by Open, never completion text.
                    text: modelData.failed ? qsTr("Failed")
                          : !modelData.active ? ""
                          : modelData.cancelling ? qsTr("Cancelling…")
                          : window.backend && window.backend.review && window.backend.review.jobIndex === modelData.index ? qsTr("Waiting for confirmation")
                          : modelData.waitingStartup ? ""
                          : modelData.queued ? QueueText.pending(modelData, qsTr("Pending…"), window.rtl)
                          : !(modelData.operations || []).length ? qsTr("Preparing…") : ""
                    textFormat: Text.PlainText; wrapMode: Text.Wrap
                    horizontalAlignment: modelData.queued ? Text.AlignHCenter : Text.AlignLeft
                    font.bold: modelData.active && modelData.queued === true
                    color: modelData.failed ? window.accentTextColor : font.bold ? window.textColor : window.mutedTextColor
                }

                StartupJobLoading { Layout.fillWidth: true; job: modelData.extensionGroup ? null : modelData }
                InstallationProgress {
                    objectName: "downloadJobProgress"
                    Layout.fillWidth: true
                    job: modelData.extensionGroup ? null : modelData
                }
                ExtensionProgress {
                    id: extensionProgress
                    inlineCancel: false
                    Layout.fillWidth: true
                    visible: !!modelData.extensionGroup && !!window.extensionProgress && window.extensionProgress.active
                }
                Label {
                    objectName: "downloadJobError"
                    Layout.fillWidth: true; visible: !!modelData.error
                    text: window.jobError(modelData); textFormat: Text.PlainText; wrapMode: Text.Wrap
                    LayoutMirroring.enabled: false
                    horizontalAlignment: page.mirrored ? Text.AlignRight : Text.AlignLeft
                    color: window.accentTextColor
                }
            }
        }
        PageStatusLabel { objectName: "queueEmptyMessage"; visible: !scroll.count; text: qsTr("No operations yet.") }
    }
}
