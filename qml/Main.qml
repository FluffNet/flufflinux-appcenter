import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ThemeColors.js" as ThemeColors

ApplicationWindow {
    id: window
    readonly property int appCardWidth: 280
    property real appCardHeight: 264
    property real installedCardHeight: 264
    // Overrides keep simulated fixtures separate from the native backend.
    property var extensionPreviewRows: null
    property var extensionPreviewCard: null
    property var extensionProgressOverride: null
    readonly property var extensionProgress: extensionProgressOverride || extensionState.extensionProgress || null
    readonly property var extensionState: !backend ? ({}) : backend.updateStatus !== undefined ? backend.updateStatus : backend.updates || ({})
    readonly property bool groupExtensions: extensionState.groupExtensions === true || backendJobs.some(job=>job.extension === true)
    function isExtension(row) { return String(row.flatpakRef || "").startsWith("runtime/") }
    function extensionKey(row) { return String(row.installation || "user")+":"+String(row.flatpakRef || "") }
    readonly property var updateExtensions: extensionPreviewRows !== null ? extensionPreviewRows
        : (extensionState.extensions || []).filter(row=>row.selected && (updateItems.some(item=>item.key===row.key || (row.ownerKeys || []).indexOf(item.key)>=0) || backendJobs.some(job=>job.action==="update" && job.active)))
    readonly property var queueExtensions: {
        const indexed={}
        const metadata={}
        for(const row of extensionState.extensions || []) metadata[extensionKey(row)]=row
        for(const job of backendJobs) {
            if(job.action!=="update" || job.cancelled) continue
            const saved={}
            for(const row of job.extensionVersions || []) saved[extensionKey(row)]=row
            const operations=isExtension(job) ? [Object.assign({},job,{ref:job.flatpakRef})] : (job.operations || []).length ? job.operations : job.scanPlan || []
            for(const op of operations) {
                if(!String(op.ref || "").startsWith("runtime/")) continue
                const key=String(job.installation || "user")+":"+op.ref
                const details=saved[key] || (isExtension(job) && (job.oldVersion || job.newVersion) ? job : null) || metadata[key] || ({id:op.ref.split("/")[1],name:op.ref.split("/")[1],flatpakRef:op.ref,installation:job.installation,
                    oldVersion:op.installedCommit ? String(op.installedCommit).slice(0,12) : "",
                    newVersion:op.commit ? String(op.commit).slice(0,12) : "",operationAction:op.action || "",downloadBytes:op.downloadBytes || 0})
                // Later retries supersede the failed job's display state.
                indexed[key]=Object.assign({},details,{job:job})
            }
        }
        return extensionPreviewCard ? updateExtensions : Object.values(indexed)
    }
    function formatDownloadBytes(bytes) {
        bytes=Math.max(0,Number(bytes) || 0)
        const units=["B","KiB","MiB","GiB","TiB"]
        let index=0
        while(bytes>=1024 && index<units.length-1){bytes/=1024;index++}
        return bytes.toLocaleString(Qt.locale(),'f',index ? 2 : 0)+" "+units[index]
    }
    function makeExtensionCard(rows) {
        return rows.length ? ({key:"~app-extensions",id:"",name:qsTranslate("AppCenter","App Extensions"),extensionGroup:true,
            runtime:true,selected:false,icon:"package-x-generic",active:false,operations:[],
            downloadBytes:rows.reduce((sum,row)=>sum+Number(row.downloadBytes || 0),0),permissions:{state:"unchanged"}}) : null
    }
    readonly property var updateExtensionCard: extensionPreviewCard || makeExtensionCard(updateExtensions)
    readonly property var queueExtensionCard: extensionPreviewCard || makeExtensionCard(queueExtensions)
    function openExtensions(queueView) {
        extensionDialog.queueView=queueView
        extensionDialog.open()
    }
    function openExtensionPreview() { openExtensions(false) }
    ExtensionsDialog {
        id: extensionDialog
        property bool queueView:false
        rows: queueView ? window.queueExtensions : window.updateExtensions
    }
    function fitInstalledCardHeight(height) {
        if (height > installedCardHeight) installedCardHeight = Math.ceil(height)
    }
    function fitAppCardHeight(height) {
        if (height > appCardHeight) appCardHeight = Math.ceil(height)
    }
    width: 1180; height: 760
    minimumWidth: 720; minimumHeight: 520
    // The native launcher restores geometry before showing the real window.
    // Standalone QML fixtures keep their explicit, non-persistent geometry.
    visible: typeof fluffWindowManaged === "undefined" || !fluffWindowManaged
    title: qsTr("App Center")
    readonly property bool rtl: Qt.application.layoutDirection === Qt.RightToLeft
    contentItem.LayoutMirroring.enabled: rtl
    contentItem.LayoutMirroring.childrenInherit: true
    Overlay.overlay.LayoutMirroring.enabled: rtl
    Overlay.overlay.LayoutMirroring.childrenInherit: true
    // Inherit the native launcher's desktop font and rendering preferences,
    // not a control style's independent default family.
    font: Qt.application.font
    color: backgroundColor

    readonly property bool darkMode: palette.window.hslLightness < 0.5
    // Keep the brand accent fixed for controls. Colored explanatory text
    // still follows a readable KDE text role in either color scheme.
    readonly property color accentColor: "#820101"
    readonly property color accentTextColor: ThemeColors.readableText(palette.link, [backgroundColor, surfaceColor], textColor)
    readonly property color accentForegroundColor: "#ffffff"
    readonly property color textColor: palette.windowText
    readonly property color mutedTextColor: palette.placeholderText
    // Two opaque, theme-derived levels. No independent blue-gray/translucent
    // panels: the header/sidebar belong to the window, cards/fields sit above it.
    readonly property color backgroundColor: Qt.rgba(palette.window.r, palette.window.g, palette.window.b, 1)
    readonly property color surfaceColor: Qt.tint(backgroundColor, Qt.rgba(1, 1, 1, darkMode ? 0.035 : 0.60))
    readonly property color raisedSurfaceColor: surfaceColor
    readonly property color sidebarColor: backgroundColor
    readonly property color borderColor: Qt.tint(surfaceColor, Qt.rgba(textColor.r, textColor.g, textColor.b, 0.11))
    // Keep hover visibly distinct from the raised button surface. This is a
    // background tint only; hovering must not look like keyboard focus.
    readonly property color hoverColor: Qt.tint(surfaceColor, Qt.rgba(textColor.r, textColor.g, textColor.b, 0.085))
    readonly property color cardHoverColor: Qt.tint(surfaceColor, Qt.rgba(textColor.r, textColor.g, textColor.b, darkMode ? 0.035 : 0.025))
    readonly property int cornerRadius: 8
    function normalizedId(value) {
        const id=String(value || "")
        if (!id.endsWith(".desktop")) return id
        const candidate=id.slice(0,-8)
        return candidate.length<=255 && /^[A-Za-z_][A-Za-z0-9_-]*(?:\.[A-Za-z0-9_-]+){2,}$/.test(candidate) ? candidate : id
    }
    function appId(app) {
        if (!app) return ""
        for (const reference of [app.installedRef,app.flatpakRef]) {
            const parts=String(reference || "").split("/")
            if (parts.length===4 && (parts[0]==="app" || parts[0]==="runtime")) return parts[1]
        }
        if (app.installedBranch) return String(app.id || "")
        return normalizedId(app.id)
    }
    property var desktopTheme: typeof fluffDesktopTheme !== "undefined" ? fluffDesktopTheme : null
    // KDE notifies both the theme adapter and Flatpak's desktop integration.
    // Use one revision source, otherwise every icon is decoded twice for the
    // same change. The backend revision remains the non-KDE/test fallback.
    readonly property int iconThemeRevision: desktopTheme ? desktopTheme.revision : iconRevision
    readonly property url appIconUrl: iconSource("flufflinux-appcenter")

    property var catalog: backend ? Array.from(backend.catalog || []) : []
    property int catalogIconRevision: 0
    onCatalogChanged: ++catalogIconRevision
    readonly property var catalogByAppId: {
        const indexed = {}
        for (const app of catalog) {
            const key = "$" + window.appId(app)
            if (!indexed[key]) indexed[key] = app
        }
        return indexed
    }
    function catalogApp(id) { return catalogByAppId["$" + String(id)] || catalogByAppId["$" + window.normalizedId(id)] || null }
    function jobError(job) {
        if (!job || !job.error) return ""
        return job.error + (job.errorKind === "network"
            ? "\n" + qsTr("Please check your internet connection and try again.") : "")
    }
    function jobStatus(job) {
        return !job ? "" : job.localizedStatus !== undefined ? job.localizedStatus
            : qsTranslate("AppCenter",job.status || "")
    }
    property var selectedApp: null
    property var backend: typeof fluffBackend !== "undefined" ? fluffBackend : null
    property var catalogStats: typeof fluffCatalogStats !== "undefined" ? fluffCatalogStats : null
    property var catalogPreferences: typeof fluffCatalogPreferences !== "undefined" ? fluffCatalogPreferences : null
    property var networkStatus: typeof fluffNetworkStatus !== "undefined" ? fluffNetworkStatus : null
    readonly property string networkState: networkStatus ? networkStatus.state : "unknown"
    readonly property bool networkOffline: networkState === "offline"
    readonly property bool networkReady: !networkStatus || networkStatus.ready !== false
    property bool catalogSourcesUnavailable: !!backend && backend.catalogSourcesUnavailable === true
    property var installedApps: []
    property var updateItems: []
    function syncUpdateItems() {
        const items = !backend ? [] : typeof backend.updateItems !== "undefined"
            ? backend.updateItems : backend.updates && backend.updates.items || []
        // Nested QVariant plans/permissions otherwise remain references into
        // backend.updateItems by index. Removing a completed row would make
        // every surviving card read the next row's nested data.
        updateItems = JSON.parse(JSON.stringify(items))
    }
    function syncInstalledApps() {
        installedApps = backend ? Array.from(backend.installedApps || [], app => Object.assign({}, app)) : []
    }
    readonly property var installedByAppId: {
        const grouped = {}
        for (const app of installedApps) {
            const key = "$" + window.appId(app)
            if (!grouped[key]) grouped[key] = []
            grouped[key].push(app)
        }
        return grouped
    }
    property bool installedLoading: backend ? backend.installedLoading : false
    property string installedError: backend ? backend.installedError : ""
    readonly property int iconRevision: backend ? backend.iconRevision : 0
    property string selectedCategory: "All Apps"
    property string searchCategoryFilter: "All Apps"
    property string searchText: ""
    readonly property bool catalogLoading: !!backend && backend.catalogLoading === true
    readonly property int catalogProgress: backend && typeof backend.catalogProgress === "number"
        ? Math.max(0, Math.min(100, backend.catalogProgress)) : 0
    readonly property bool catalogLoaded: !catalogLoading || catalog.length > 0
    // Keep unchanged rows in JS. Native progress transports only changed rows,
    // avoiding conversion of every app's dependency plan on each tick.
    property var backendJobs: []
    property var pendingJobRows: ({})
    function syncBackendJobs() {
        if (jobProgressTimer) jobProgressTimer.stop()
        pendingJobRows = ({})
        backendJobs = backend ? Array.from(backend.jobs || [], job => Object.assign({}, job)) : []
    }
    function flushJobRows() {
        jobProgressTimer.stop()
        const rows = pendingJobRows
        pendingJobRows = ({})
        if (Object.keys(rows).length) backendJobs = patchedRows(backendJobs, rows)
    }
    function scheduleJobRows(rows) {
        let urgent = false
        for (const key of Object.keys(rows)) {
            const next = Object.assign({}, rows[key]), previous = backendJobs[Number(key)]
            pendingJobRows[key] = next
            // Completion/cancellation and queue membership must be immediate.
            // Only replaceable in-flight progress is coalesced to one frame.
            if (!previous || ["active", "queued", "cancelled", "failed", "id", "action", "index"]
                    .some(field => previous[field] !== next[field])) urgent = true
        }
        if (urgent) flushJobRows()
        else if (!jobProgressTimer.running) jobProgressTimer.start()
    }
    Timer { id: jobProgressTimer; interval: 33; onTriggered: window.flushJobRows() }
    function patchedRows(current, rows, detachNested) {
        const values = current.slice()
        for (let i = (rows.removed || []).length - 1; i >= 0; --i) values.splice(rows.removed[i], 1)
        for (const key of Object.keys(rows)) {
            const index = Number(key)
            if (Number.isInteger(index) && index >= 0 && index < values.length)
                values[index] = detachNested ? JSON.parse(JSON.stringify(rows[key])) : Object.assign({}, rows[key])
        }
        return values
    }
    onBackendChanged: { syncBackendJobs(); syncInstalledApps(); syncUpdateItems() }
    Component.onCompleted: { syncBackendJobs(); syncInstalledApps(); syncUpdateItems() }
    readonly property var jobsByAppId: {
        const grouped = {}
        for (const job of backendJobs) {
            if (job.cancelled === true) continue
            const key = "$" + window.appId(job)
            if (!grouped[key]) grouped[key] = []
            grouped[key].push(job)
        }
        return grouped
    }
    DownloadQueue {
        id: downloads
        objectName: "downloadQueue"
        groupExtensions: window.groupExtensions || !!window.extensionPreviewCard
        jobs: window.backendJobs.filter(function(job) {
            return job.action !== "uninstall" && job.cancelled !== true
        })
    }
    readonly property alias downloadQueue: downloads
    function findInstalled(app) {
        if (!app) return null
        const id = window.appId(app)
        const matches = installedByAppId["$" + id] || []
        return matches.find(function(item) { return item.installation === app.installation
            && item.installedBranch === app.installedBranch }) || matches[0] || null
    }
    function jobForApp(app) {
        if (!app) return null
        const id = window.appId(app)
        // App/Installed progress also includes removals, which never belong
        // in Downloads or its badge. Cancellations are never status history.
        const matches = jobsByAppId["$" + id] || []
        for (let index = matches.length - 1; index >= 0; --index) {
            const job = matches[index]
            if (job.action !== "update" || !app.installation
                    || (job.installation === app.installation && job.flatpakRef === app.installedRef)) return job
        }
        return null
    }
    function iconSource(icon) {
        let source = icon || "application-x-executable"
        if (source.indexOf("://") < 0)
            source = source.indexOf("/") >= 0 ? "file://" + source : "image://icon/" + source
        if (source.startsWith("image://icon/"))
            return source + "?theme=" + iconThemeRevision
        // Desktop icon invalidation does not change AppStream files. Reload
        // those only with the catalog, not after every item in a large queue.
        return source.startsWith("file://") ? source + "?revision=" + catalogIconRevision : source
    }
    function installApp(app) { if (backend) backend.installApp(app) }
    function publisherIndex(apps) {
        const indexed = {}
        for (const entry of apps) for (const candidate of [entry].concat(entry.sources || [])) {
            const developer = String(candidate.developer || "").trim()
            if (!developer) continue
            const ref = String(candidate.installedRef || candidate.flatpakRef || "")
            const parts = ref.split("/")
            const id = parts.length === 4 ? parts[1] : String(candidate.id || "")
            const key = "$" + id
            if (!indexed[key]) indexed[key] = []
            indexed[key].push({developer: developer, ref: ref,
                remote: candidate.installedOrigin || candidate.remote || "", sourceUrl: candidate.sourceUrl || ""})
        }
        return indexed
    }
    readonly property var catalogPublishers: publisherIndex(catalog)
    readonly property var installedPublishers: publisherIndex(installedApps)
    function publisherFor(app) {
        if (!app) return ""
        const direct = String(app.developer || "").trim()
        if (direct) return direct
        const ref = String(app.installedRef || app.flatpakRef || "")
        if (app.runtime || ref.startsWith("runtime/")) return ""
        function identity(item) {
            const parts = String(item.installedRef || item.flatpakRef || "").split("/")
            return parts.length === 4 ? parts[1] : String(item.id || "")
        }
        const id = identity(app), remote = app.installedOrigin || app.remote || ""
        if (!id) return ""
        // Updates and queue entries may only carry an identity. Resolve their
        // publisher from existing local metadata, never from the repository name
        // or a different branch/source. This does not make a network request.
        for (const alias of [false, true]) {
            if (alias && ref) break
            if (alias && !id.endsWith(".desktop")) continue
            const key = "$" + (alias ? id.slice(0, -8) : id)
            const candidates = (installedPublishers[key] || []).concat(catalogPublishers[key] || [])
            for (const candidate of candidates) {
                if (ref && candidate.ref !== ref) continue
                if (remote && candidate.remote !== remote) continue
                if (app.sourceUrl && candidate.sourceUrl !== app.sourceUrl) continue
                return candidate.developer
            }
        }
        return ""
    }
    function detailsFor(app) {
        const installed = findInstalled(app)
        if (installed) return installed
        const installedFields = ["installedSize", "installedBytes", "installedVersion", "installedOrigin", "installation", "installedRef", "installedBranch", "installedArch", "installedAt", "installedDate", "updatedAt", "updatedDate"]
        // Keep the app identity stable when an unrelated installed-list refresh
        // arrives, so an open permissions dialog is not treated as a new app.
        if (app && !installedFields.some(field => field in app)) return app
        const clean = Object.assign({}, app)
        for (const field of installedFields)
            delete clean[field]
        return clean
    }
    function uninstallApp(app) { if (backend) backend.uninstallApp(app) }
    function requestCancelJob(index) { cancelJobDialog.request(index) }
    function requestCancelDownloads() { cancelJobDialog.requestDownloads() }
    function requestCancelExtensions(batch) { cancelJobDialog.requestExtensions(batch) }
    Connections {
        target: window.backend
        ignoreUnknownSignals: true
        function onJobsSnapshotChanged() { window.syncBackendJobs() }
        function onJobRowsChanged(rows) {
            window.scheduleJobRows(rows)
        }
        function onInstalledAppsSnapshotChanged() { window.syncInstalledApps() }
        function onUpdateItemsSnapshotChanged() { window.syncUpdateItems() }
        function onUpdateItemRowsChanged(rows) { window.updateItems = window.patchedRows(window.updateItems, rows, true) }
        function onUpdatesChanged() {
            if (typeof window.backend.updateItemRowsChanged !== "function") window.syncUpdateItems()
        }
        function onInstalledAppRowsChanged(rows) { window.installedApps = window.patchedRows(window.installedApps, rows) }
        function onInstalledAppsChanged() {
            if (typeof window.backend.installedAppRowsChanged !== "function") window.syncInstalledApps()
        }
        function onJobsChanged() {
            // Standalone fixtures and simple alternate backends use snapshots.
            if (typeof window.backend.jobRowsChanged !== "function") window.syncBackendJobs()
        }
        function onAppOpened(app) { window.openApp(app) }
        function onHomeRequested() { window.showHome() }
        function onUpdatesRequested() { window.showUpdates() }
        function onInputError(message) { inputError.text = message; errorDialog.open() }
    }
    function showDownloads() {
        if (stack.currentItem.objectName !== "downloadsPage")
            stack.push(downloadsPage)
    }
    function goBack() { if (stack.depth > 1 && !stack.busy) stack.pop() }
    function showSettings() {
        if (stack.currentItem.objectName !== "settingsPage") stack.push(settingsPage)
        if (backend && typeof backend.refreshSources === "function") backend.refreshSources()
    }
    function showAbout() { aboutDialog.open() }
    function showRecovery() { recoveryDialog.open() }
    RecoveryDialog { id: recoveryDialog; backend: window.backend }
    function showHome() {
        aboutDialog.close()
        errorDialog.close()
        showCatalog()
        stack.get(0).openCliFilter("search", "")
    }
    function showUpdates() {
        if (networkOffline) return
        aboutDialog.close()
        stack.get(0).openCategory("Updates")
        showCatalog()
    }
    function handleCliAction(action) {
        const kind = String(action.type || ""), value = String(action.value || "")
        if (kind !== "mode" || value !== "About") aboutDialog.close()
        if (kind === "mode") {
            if (value === "Sources") { showSettings(); return }
            if (value === "About") { showAbout(); return }
            if (value === "Update") { showUpdates(); return }
            showCatalog()
            if (value === "Search") stack.get(0).openCliFilter("search", "")
            else stack.get(0).openCategory(value === "Installed" ? "Installed" : "All Apps")
        } else if (kind === "search" || kind === "category" || kind === "mime") {
            showCatalog()
            stack.get(0).openCliFilter(kind, value)
        }
    }
    function selectSource(source) {
        selectedApp = Object.assign({}, source, { sources: selectedApp.sources || [] })
        if (backend) backend.requestInstallInfo(selectedApp)
    }
    function openApp(app) {
        selectedApp = app
        // Track the displayed app even while installed. The backend refreshes
        // these local estimates after transactions, before revealing Install
        // again; otherwise an uninstall refreshes nothing (or the prior app).
        if (backend && typeof backend.requestInstallInfo === "function")
            backend.requestInstallInfo(app)
        if (stack.depth === 1 || stack.currentItem.objectName === "downloadsPage")
            stack.push(appPage)
        else
            stack.replace(appPage)
    }
    function showCatalog() {
        // Pop back to the existing CatalogPage instance. Keeping that item
        // alive preserves its exact GridView position, search, and category.
        if (stack.depth > 1)
            stack.pop(stack.get(0))
    }
    FluffBackground { anchors.fill: parent }
    MouseArea {
        anchors.fill: parent
        z: 100
        acceptedButtons: Qt.LeftButton | Qt.BackButton
        onPressed: function(mouse) {
            if (mouse.button === Qt.BackButton) {
                // Do not navigate the underlying page through a menu/dialog.
                // Hidden screenshot surfaces can keep Overlay itself visible.
                if (!window.Overlay.overlay.children.some(item => item.visible && item.objectName !== "ToolTip")) window.goBack()
                mouse.accepted = true
                return
            }
            // Observe the press, then pass it through untouched. Clearing
            // before delivery lets the clicked control take focus normally.
            // This also works with KDE controls that swallow empty-area clicks.
            const focused = window.activeFocusItem
            let ancestor = focused
            while (ancestor && ancestor !== stack) ancestor = ancestor.parent
            if (ancestor && focused !== stack
                    && !focused.contains(focused.mapFromItem(this, mouse.x, mouse.y))) {
                focused.focus = false
                window.contentItem.forceActiveFocus(Qt.MouseFocusReason)
            }
            mouse.accepted = false
        }
    }
    StackView {
        id: stack
        objectName: "navigationStack"
        anchors.fill: parent
        initialItem: catalogPage
        background: null
        pushEnter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
        pushExit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 100 } }
        popEnter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
        popExit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 100 } }
        replaceEnter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } }
        replaceExit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 100 } }
    }
    Component { id: catalogPage; CatalogPage {} }
    Component { id: appPage; AppPage { app: window.detailsFor(window.selectedApp) } }
    Component { id: downloadsPage; DownloadsPage {} }
    Component { id: settingsPage; SettingsPage {} }
    Dialog {
        id: aboutDialog
        objectName: "aboutDialog"
        anchors.centerIn: parent; width: Math.min(window.width - 48, 440)
        title: qsTr("About App Center")
        modal: true
        footer: DialogButtonBox {
            alignment: Qt.AlignHCenter
            topPadding: 8; bottomPadding: 8
            leftPadding: 8; rightPadding: 8
            FluffButton { objectName: "aboutCloseButton"; text: qsTr("Close"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            onRejected: aboutDialog.close()
        }
        contentItem: ColumnLayout {
            spacing: 16
            Image {
                objectName: "aboutAppIcon"
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 72; Layout.preferredHeight: 72
                source: visible ? window.appIconUrl : ""; fillMode: Image.PreserveAspectFit
            }
            Label { text: qsTr("App Center"); font.pixelSize: 26; font.bold: true; Layout.alignment: Qt.AlignHCenter }
            Label { objectName: "aboutVersion"; text: qsTr("Version %1").arg(Qt.application.version || "2026.10"); Layout.alignment: Qt.AlignHCenter }
            Label { text: qsTr("Discover and manage Flatpak apps on Fluff Linux."); Layout.fillWidth: true; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter }
            Label {
                objectName: "aboutCopyright"
                text: qsTr("Copyright © 2026 FluffNet LLC - MIT License")
                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
        }
    }
    TransactionReview { backend: window.backend }
    CancelJobDialog { id: cancelJobDialog }
    Dialog {
        id: errorDialog
        objectName: "flatpakErrorDialog"
        anchors.centerIn: parent; width: Math.min(window.width - 48, 600)
        title: qsTr("Could not open Flatpak")
        modal: true; standardButtons: Dialog.Ok
        footer: DialogButtonBox {
            standardButtons: Dialog.Ok
            delegate: FluffButton {}
            onAccepted: errorDialog.accept()
        }
        contentItem: Label { id: inputError; wrapMode: Text.Wrap; textFormat: Text.PlainText }
    }
    DropArea {
        anchors.fill: parent
        onDropped: function(drop) {
            if (!backend || !drop.hasUrls) return
            for (let i = 0; i < Math.min(drop.urls.length, 16); ++i) backend.openSource(drop.urls[i].toString())
            drop.acceptProposedAction()
        }
    }
}
