import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter
import "../../qml/ThemeColors.js" as ThemeColors

TestCase {
    name: "Updates"
    when: main.visible
    AppCenter.Main { id: main; backend: backend }
    QtObject {
        id: backend
        property var jobs: []
        property var review: ({})
        property var installedApps: []
        property var installSizes: ({})
        property bool installedLoading: false
        property bool catalogLoading: false
        property string installedError: ""
        property bool busy: false
        property int iconRevision: 0
        property var updates: ({state:"idle", items:[]})
        property int checks: 0
        property var submitted: []
        function checkForUpdates() { checks++; updates = {state:"checking", items:[], status:"Checking fixture…"}; busy = true }
        function cancelUpdateCheck() { busy = false; updates = {state:"cancelled", items:[]} }
        function discardUpdateCheck() {
            if (jobs.some(job => job.action === "update" && job.active)) return
            busy = false; updates = {state:"idle", items:[]}
        }
        function selectUpdate(key, selected) { updates = Object.assign({}, updates, {items:updates.items.map(row => row.key === key ? Object.assign({}, row, {selected:selected}) : row)}) }
        function selectAllUpdates(selected) { updates = Object.assign({}, updates, {items:updates.items.map(row => Object.assign({}, row, {selected:selected}))}) }
        function installSelectedUpdates() { submitted = updates.items.filter(row => row.selected).map(row => row.key) }
        function requestInstallInfo(app) {}
    }
    function stack() { return findChild(main, "navigationStack") }
    function root() { return stack().get(0) }
    function page() { return findChild(root(), "updatesPage") }
    function row(name, scope) {
        return {key:scope + ":" + name, id:name, name:name, icon:"", installation:scope, remote:"fixture", runtime:false,
            oldVersion:"1.0", newVersion:"2.0", selected:true, downloadSize:"1.00 MiB", permissions:{state:"unchanged", groups:[]},
            plan:[{ref:name, commit:"a", downloadBytes:100}, {ref:"shared", commit:"b", downloadBytes:200}]}
    }
    function ready() {
        backend.busy = false
        backend.updates = {state:"ready", items:[row("Alpha", "user"), row("Beta", "user")], lastChecked:"23/09/2026 12:30", lastUpdated:"22/09/2026 11:00"}
        waitForPolish(page()); wait(50)
    }
    function init() {
        failOnWarning(/(ReferenceError|TypeError|Binding loop|Cannot assign)/)
        updateCountSpy.target = null
        main.showCatalog(); tryCompare(stack(), "busy", false)
        root().openCategory("Installed")
        backend.updates = {state:"idle", items:[]}; backend.checks = 0; backend.submitted = []; backend.busy = false
        backend.jobs = []; backend.review = ({})
        backend.catalogLoading = false
        main.width = 1180; main.height = 760; main.requestActivate()
        waitForPolish(root()); wait(30)
    }
    function open() { main.showUpdates(); tryCompare(stack(), "busy", false); waitForPolish(page()); wait(30) }
    function test_updates_navigation_disabled_while_catalog_loads() {
        const button = findChild(root(), "updatesButton")
        const previousCategory = main.selectedCategory
        backend.catalogLoading = true
        verify(!button.enabled)
        compare(button.contentItem.opacity, 0.38)
        mouseClick(button)
        compare(main.selectedCategory, previousCategory)
        compare(backend.checks, 0)
        backend.catalogLoading = false
        verify(button.enabled)
        compare(button.contentItem.opacity, 1)
        mouseClick(button)
        tryVerify(() => root().updatesView)
        compare(backend.checks, 0, "Enabling navigation must not start an update check")
    }
    function test_leaving_unused_scan_requires_a_fresh_check() {
        open()
        const items = []
        for (let i = 0; i < 30; ++i) items.push(row("App " + i, "user"))
        backend.updates = {state: "ready", items: items}
        const list = findChild(page(), "updatesList")
        tryCompare(list, "count", 30)
        waitForPolish(list)
        list.contentY = 400
        wait(30)
        main.showDownloads(); tryCompare(stack(), "busy", false)
        compare(list.count, 0)
        main.showCatalog(); tryCompare(stack(), "busy", false)
        tryCompare(list, "count", 0)
        compare(backend.updates.state, "idle")
        compare(findChild(page(), "updateActionButton").text, "Check for App Updates")
    }
    function test_status_selection_and_completion_preserve_surviving_delegates() {
        open(); ready()
        const list = findChild(page(), "updatesList")
        tryCompare(list, "count", 2)
        waitForPolish(list)
        const survivor = list.itemAtIndex(1)
        verify(survivor)
        backend.updates = Object.assign({}, backend.updates, {lastUpdated: "today"})
        waitForPolish(list)
        verify(list.itemAtIndex(1) === survivor)
        backend.selectUpdate("user:Alpha", false)
        verify(list.itemAtIndex(1) === survivor)
        compare(page().selected.length, 1)
        backend.updates = Object.assign({}, backend.updates, {items: backend.updates.items.slice(1)})
        tryCompare(list, "count", 1)
        waitForPolish(list)
        verify(list.itemAtIndex(0) === survivor, "Completing another update must not recreate this card")
        compare(survivor.modelData.name, "Beta")
    }
    function test_two_hundred_updates_repopulate_with_reduced_job_payload() {
        open()
        const items = Array.from({length:200}, (_, index) => row("App " + index, "user"))
        backend.updates = {state:"ready", items:items}
        const list = findChild(page(), "updatesList")
        tryCompare(list, "count", 200)
        // The production queue publishes identities and resolved transfer
        // fields only. Permissions remain on the update row, not the job.
        backend.jobs = [{index:0, action:"update", key:items[0].key, active:true,
            plan:items[0].plan.map(op => ({ref:op.ref, commit:op.commit})),
            operations:[{ref:"App 0", commit:"a", downloadBytes:100,
                receivedBytes:60, downloadProgress:1}]}]
        compare(page().jobFor(items[0], false).index, 0)
        compare(page().selectedBytes, 20160)
        const otherRelease = Object.assign({}, items[0], {plan:[{ref:"App 0", commit:"different"}]})
        compare(page().jobFor(otherRelease, false), null)
        main.showDownloads(); tryCompare(stack(), "busy", false)
        compare(list.count, 0)
        main.showCatalog(); tryCompare(stack(), "busy", false)
        tryCompare(list, "count", 200)
        compare(page().selected.length, 200)
        compare(page().selectedBytes, 20160)
        backend.updates = {state:"ready", items:[]}
        tryCompare(list, "count", 0)
    }
    function test_long_update_diagnostic_keeps_full_details() {
        open(); ready()
        const message = "org.example.App (system): Flatpak requires removing runtime runtime/org.kde.Platform/x86_64/6.9. App Center does not yet support removals within an update plan. Use flatpak update to review and apply this update. Other app updates can continue."
        backend.updates = Object.assign({}, backend.updates, {error: message})
        const label = findChild(page(), "updatesError")
        verify(label.visible)
        compare(label.textFormat, Text.PlainText)
        compare(label.ToolTip.text, message)
        verify(findChild(page(), "updateActionButton").enabled,
               "One unsupported plan must not prevent other selected updates")
    }
    SignalSpy { id: updateCountSpy; signalName: "countChanged" }
    function test_explicit_navigation_does_not_rebuild_hidden_updates_data() {
        return [{tag:"home", action:null},
            {tag:"search", action:{type:"search", value:"firefox"}},
            {tag:"category", action:{type:"category", value:"Games"}},
            {tag:"mime", action:{type:"mime", value:"image/png"}},
            {tag:"installed", action:{type:"mode", value:"Installed"}}]
    }
    function test_explicit_navigation_does_not_rebuild_hidden_updates(data) {
        open()
        backend.updates = {state:"ready", items:Array.from({length:200}, (_, i) => row("App " + i, "user"))}
        const list = findChild(page(), "updatesList")
        tryCompare(list, "count", 200)
        main.showDownloads(); tryCompare(stack(), "busy", false)
        compare(list.count, 0)
        updateCountSpy.target = list
        updateCountSpy.clear()
        if (data.action) main.handleCliAction(data.action)
        else main.showHome()
        tryCompare(stack(), "busy", false)
        compare(updateCountSpy.count, 0, "Do not reveal/rebuild the old Updates page before switching destination")
        updateCountSpy.target = null
    }
    function test_update_icons_follow_theme_data() {
        return [{tag:"dark", background:"#202326", foreground:"#ffffff"},
            {tag:"light", background:"#eff0f1", foreground:"#202326"},
            {tag:"custom", background:"#302922", foreground:"#f2e7d9"}]
    }
    function test_update_icons_follow_theme(data) {
        const background = main.palette.window, foreground = main.palette.windowText, network = main.networkStatus
        try {
            main.palette.window = data.background; main.palette.windowText = data.foreground
            open(); ready()
            const navigation = findChild(root(), "updatesNavigationIcon")
            compare(navigation.source.toString(), "system-upgrade")
            for (const icon of [navigation,
                    findChild(findChild(page(), "updateActionButton"), "fluffButtonMonochromeIcon"),
                    findChild(findChild(page(), "updateActionButton"), "fluffButtonMonochromeIcon")]) {
                verify(icon.visible && icon.isMask); compare(icon.color, main.textColor)
                tryCompare(icon, "status", 1) // Kirigami.Icon.Ready; native KDE captures verify rendered colors.
            }
            backend.checkForUpdates(); waitForPolish(page())
            const cancel = findChild(findChild(page(), "updateActionButton"), "fluffButtonMonochromeIcon")
            verify(cancel.visible && cancel.isMask); compare(cancel.color, main.textColor)
            tryCompare(cancel, "status", 1)
            ready(); backend.busy = true
            const install = findChild(page(), "updateActionButton")
            verify(install.enabled); compare(install.contentItem.opacity, 1)
            compare(findChild(install, "fluffButtonMonochromeIcon").color, main.textColor)
            main.networkStatus = {state:"offline", ready:true}
            verify(!findChild(root(), "updatesButton").enabled)
            compare(navigation.parent.opacity, 0.38); compare(navigation.color, main.textColor)
            main.networkStatus = network; backend.busy = false
            // Check recoloring of the existing renderer, without recreating it.
            main.palette.windowText = data.tag === "light" ? "#ffffff" : "#202326"
            compare(navigation.color, main.textColor)
        } finally {
            main.palette.window = background; main.palette.windowText = foreground; main.networkStatus = network
        }
    }
    function test_clear_app_update_labels() {
        open()
        compare(findChild(root(), "updatesButton").text, "App Updates")
        compare(findChild(page(), "appUpdatesTitle").text, "App Updates")
        compare(findChild(page(), "updateActionButton").text, "Check for App Updates")
        compare(findChild(page(), "updateDates").text, "Apps were last updated: Not recorded")
        verify(!findChild(page(), "updatesEmpty").visible)
        backend.updates = {state:"idle", items:[], lastUpdated:"24/09/2026 12:39", lastChecked:"24/09/2026 13:00"}
        compare(findChild(page(), "updateDates").text, "Apps were last updated: 24/09/2026 12:39")
        compare(backend.checks, 0)
    }
    function test_long_heading_at_narrow_width() {
        main.width = 720
        open()
        const title = findChild(page(), "appUpdatesTitle")
        const original = title.text
        try {
            title.text = "Anwendungsaktualisierungen"
            tryCompare(title, "lineCount", 1)
            verify(title.contentWidth <= title.width + 1)
            verify(title.fontInfo.pixelSize >= 24)
        } finally { title.text = original }
    }
    Component {
        id: translatedTextOverride
        Binding { property: "text"; restoreMode: Binding.RestoreBindingOrValue }
    }
    function test_long_translated_controls_stay_inside_window() {
        main.width = 720
        open(); ready()
        const replacements = [
            ["appUpdatesTitle", "செயலி புதுப்பிப்புகள்"],
            ["selectAllUpdates", "அனைத்தையும் தேர்ந்தெடு"],
            ["updateActionButton", "அனைத்துச் செயலிகளையும் புதுப்பி"],
            ["updatesDownloadSummary", "2 தேர்ந்தெடுக்கப்பட்டது - மொத்த அளவு: 256.00 MiB"]
        ]
        const overrides = []
        try {
            for (const [name, text] of replacements) {
                const item = findChild(page(), name)
                overrides.push(createTemporaryObject(translatedTextOverride, page(), {target:item, value:text}))
            }
            for (const override of overrides) tryVerify(function() {
                const item = override.target
                const p = item.mapToItem(main.contentItem, 0, 0)
                return p.x >= 0 && p.x + item.width <= main.width + 1
            }, 2000, "long translated update controls fit the narrow window")
        } finally {
            for (const override of overrides) override.when = false
        }
    }
    function test_manual_only_check_and_cancel() {
        mouseClick(findChild(root(), "updatesButton")); tryCompare(stack(), "busy", false)
        verify(page().visible); compare(stack().depth, 1); compare(backend.checks, 0)
        mouseClick(findChild(root(), "installedButton")); verify(!page().visible)
        open(); compare(backend.checks, 0)
        mouseClick(findChild(page(), "updateActionButton")); compare(backend.checks, 1)
        verify(page().checking); verify(findChild(page(), "updateActionButton").enabled)
        waitForPolish(page()); waitForRendering(page()) // Click the rendered Cancel button, not its pre-layout position.
        mouseClick(findChild(page(), "updateActionButton"))
        verify(findChild(page(), "updatesEmpty").text.indexOf("cancelled") >= 0)
    }
    function test_single_checking_message_for_all_sources() {
        open()
        const label = findChild(page(), "updateCheckStatus")
        verify(!label.visible)
        mouseClick(findChild(page(), "updateActionButton"))
        for (const status of ["", "Checking user updates…", "Checking system updates…",
                "Checking extra updates…", "Checking flathub-beta system updates…",
                "Adding flathub for existing system apps… Authorization may be required."]) {
            backend.updates = {state:"checking", items:[], status:status}
            verify(label.visible)
            compare(label.text, "Checking for app updates…")
        }
        waitForPolish(page()); waitForRendering(page())
        mouseClick(findChild(page(), "updateActionButton"))
        verify(!label.visible)
        ready()
        verify(!label.visible)
    }
    FontInfo { id: baseFont; font: main.font }
    function test_extensions_group_has_no_checkbox_and_size_is_counted_once() {
        open()
        const alpha=row("Alpha","user"), beta=row("Beta","user")
        const group=Object.assign({},row("Extensions","user"),{extensionGroup:true,runtime:true,
            plan:[{ref:"shared",commit:"b",downloadBytes:200}]})
        backend.updates={state:"ready",items:[alpha,beta,group]}
        waitForPolish(page());wait(50)
        compare(page().selectedApps.length,2)
        compare(page().selectedBytes,400)
        verify(page().allSelected)
        const card=findChild(page(),"updatesList").itemAtIndex(2)
        verify(!findChild(card,"selectUpdate-"+group.key).visible)
        const header = findChild(card, "updateAppDetailsButton")
        verify(!header.enabled); verify(!header.hoverEnabled)
        mouseMove(header)
        tryCompare(card, "color", main.cardHoverColor)
        compare(header.background.color, Qt.color("transparent"))
        mouseClick(header)
        compare(stack().depth, 1, "Extensions header must not open an app page")
        backend.updates={state:"ready",items:[alpha,Object.assign({},beta,{selected:false}),group]}
        compare(page().selectedApps.length,1)
        compare(page().selectedBytes,300)
        verify(!page().allSelected)
    }
    function test_checking_text_scale() {
        open()
        backend.updates={state:"checking",items:[],progress:67,phase:"source",target:"flathub"}
        waitForPolish(page())
        for (const name of ["updateCheckStatus","updateCheckPercentage","updateCheckTarget"])
            fuzzyCompare(findChild(page(),name).font.pointSize,baseFont.pointSize*1.25,0.01)
        compare(findChild(page(),"updateCheckProgress").height,10)
        compare(findChild(page(),"updateCheckSpinner").width,30)
    }
    function test_installed_height_does_not_change_update_cards() {
        open(); ready(); waitForPolish(page())
        const list=findChild(page(),"updatesList")
        const before=list.uniformCardHeight
        main.fitInstalledCardHeight(420)
        wait(50); waitForPolish(page())
        compare(list.uniformCardHeight,before)
        compare(main.installedCardHeight,420)
        main.installedCardHeight=264
    }
    function test_checking_progress_and_target_follow_layout_data() {
        return [{tag:"ltr",rtl:false},{tag:"rtl",rtl:true}]
    }
    function test_checking_progress_and_target_follow_layout(data) {
        main.contentItem.LayoutMirroring.enabled=data.rtl
        open()
        const bar=findChild(page(),"updateCheckProgress")
        const percent=findChild(page(),"updateCheckPercentage")
        const target=findChild(page(),"updateCheckTarget")
        for (const value of [0,25,45,80,99]) {
            backend.updates={state:"checking",items:[],progress:value,phase:"source",target:"flathub"}
            waitForPolish(page())
            verify(bar.visible)
            compare(bar.indeterminate,false)
            compare(bar.value,value)
            compare(percent.text,value+"%")
            verify(target.text.indexOf("Source:")>=0 && target.text.indexOf("flathub")>=0)
            const fill=findChild(bar,"progressFill")
            const start=fill.mapToItem(bar,0,0).x
            const end=fill.mapToItem(bar,fill.width,0).x
            fuzzyCompare(Math.min(start,end),data.rtl ? bar.width*(1-value/100) : 0,0.1)
            fuzzyCompare(Math.abs(end-start),bar.width*value/100,0.1)
        }
        // Waiting on a slow source must not advance on a timer.
        wait(200)
        compare(bar.value,99)
        backend.updates={state:"checking",items:[],progress:99,phase:"plan",target:"Untranslated App Name"}
        compare(target.text,"Untranslated App Name")
        backend.updates={state:"cancelled",items:[],progress:99}
        verify(!bar.visible)
        backend.updates={state:"checking",items:[],progress:0,phase:"inventory",target:""}
        compare(bar.value,0)
        verify(!target.visible)
        ready()
        verify(!bar.visible)
        main.contentItem.LayoutMirroring.enabled=false
    }
    function test_main_navigation_and_disabled_search() {
        const search = findChild(root(), "searchField")
        const sidebar = findChild(root(), "categorySidebar")
        const brand = findChild(root(), "brandLockup")
        const searchPosition = search.mapToItem(main.contentItem, 0, 0)
        const sidebarWidth = sidebar.width
        search.forceActiveFocus(); keyClick(Qt.Key_P)
        open(); wait(180)
        compare(stack().currentItem, root()); compare(stack().depth, 1)
        verify(sidebar.visible); verify(brand.visible); verify(search.visible)
        compare(findChild(root(), "updatesButton").icon.name, "system-upgrade")
        compare(findChild(page(), "updateActionButton").icon.name, "view-refresh")
        compare(sidebar.width, sidebarWidth)
        compare(search.mapToItem(main.contentItem, 0, 0), searchPosition)
        verify(!search.enabled); verify(search.opacity < 0.6); verify(!search.activeFocus)
        compare(search.text, ""); compare(main.searchText, ""); compare(main.selectedCategory, "Updates")
        verify(!findChild(root(), "installedList").visible)
        verify(!findChild(root(), "catalogGrid").visible)
        verify(!findChild(root(), "catalogEmptyMessage").visible)
        verify(!findChild(root(), "installedPageScrollBar").visible)
        verify(!findChild(root(), "catalogPageScrollBar").visible)
        mouseClick(search); keyClick(Qt.Key_I)
        compare(search.text, ""); compare(main.selectedCategory, "Updates")
        mouseClick(findChild(root(), "installedButton"))
        verify(search.enabled); compare(search.opacity, 1); verify(!page().visible)
        verify(!findChild(page(), "updatesPageScrollBar").visible)
        verify(findChild(root(), "installedList").visible)
        open(); ready()
        backend.selectUpdate("user:Alpha", false)
        mouseClick(findChild(root(), "categoryButton-Internet"))
        compare(main.selectedCategory, "Internet"); verify(search.enabled); verify(!page().visible)
        open(); compare(page().selected.length, 0); compare(backend.updates.state, "idle")
    }
    function test_check_indicator_centered_data() { return test_layout_data() }
    function test_check_indicator_centered(data) {
        main.width = data.width; main.height = data.height; open()
        mouseClick(findChild(page(), "updateActionButton"))
        waitForPolish(page()); wait(30)
        const area = findChild(page(), "updatesContentArea")
        const indicator = findChild(page(), "updateCheckIndicator")
        const spinner = findChild(page(), "updateCheckSpinner")
        const label = findChild(page(), "updateCheckStatus")
        verify(indicator.visible && spinner.running && label.visible)
        fuzzyCompare(indicator.x + indicator.width / 2, area.width / 2, 0.5)
        fuzzyCompare(indicator.y + indicator.height / 2, area.height / 2, 0.5)
        verify(indicator.x >= 0 && indicator.x + indicator.width <= area.width)
        verify(label.x >= spinner.x + spinner.width)
        verify(!label.truncated && label.contentWidth <= label.width + 1)
        verify(!findChild(page(), "updatesList").visible)
        verify(findChild(page(), "updateActionButton").enabled)
        root().openCategory("Installed"); verify(!spinner.running)
        open(); verify(!spinner.running); compare(backend.checks, 1)
        mouseClick(findChild(page(), "updateActionButton"))
        verify(spinner.running); compare(backend.checks, 2)
        mouseClick(findChild(page(), "updateActionButton"))
        verify(!indicator.visible && !spinner.running)
        ready(); verify(!indicator.visible && findChild(page(), "updatesList").visible)
    }
    function test_return_from_queue_and_settings() {
        open(); ready()
        for (const destination of ["showDownloads", "showSettings"]) {
            ready()
            main[destination](); tryCompare(stack(), "busy", false)
            compare(stack().depth, 2)
            main.goBack(); tryCompare(stack(), "busy", false)
            compare(stack().depth, 1); verify(page().visible)
            compare(main.selectedCategory, "Updates")
            const search = findChild(root(), "searchField")
            verify(!search.enabled); verify(!search.activeFocus)
            compare(page().selected.length, 0); compare(backend.updates.state, "idle")
        }
    }
    function test_defaults_selection_and_shared_downloads() {
        open(); ready()
        const button = findChild(page(), "updateActionButton")
        compare(button.text, "Update All Apps")
        compare(page().selected.length, 2); compare(page().selectedBytes, 400)
        compare(findChild(page(), "updatesDownloadSummary").text, "2 selected - Total size: 400 B")
        const alpha = findChild(page(), "selectUpdate-user:Alpha")
        mouseClick(alpha); compare(page().selected.length, 1); compare(page().selectedBytes, 300)
        compare(button.text, "Update selected apps")
        waitForPolish(page()); waitForRendering(button)
        mouseClick(button); compare(backend.submitted, ["user:Beta"])
        const all = findChild(page(), "selectAllUpdates")
        verify(all.contentItem.leftPadding >= all.indicator.width + 8)
        compare(all.checkState, Qt.PartiallyChecked)
        mouseClick(all); compare(page().selected.length, 2)
        compare(button.text, "Update All Apps")
        mouseClick(all); compare(page().selected.length, 0)
        compare(button.text, "Update selected apps")
        verify(!findChild(page(), "updateActionButton").enabled)
        mouseClick(all); mouseClick(findChild(page(), "updateActionButton"))
        compare(backend.submitted, ["user:Alpha", "user:Beta"])
        verify(!findChild(page(), "updateActionButton").activeFocus)
    }
    function test_card_click_regions_data() {
        return [{tag:"ltr", rtl:false}, {tag:"rtl", rtl:true}]
    }
    function test_card_click_regions(data) {
        main.contentItem.LayoutMirroring.enabled = data.rtl
        try {
            open(); ready()
            let card = findChild(page(), "updateRow-user:Alpha")
            const version = findChild(card, "updateVersion")
            mouseClick(version)
            compare(page().selected.length, 1, "Card details toggle selection once")
            mouseClick(card, card.width / 2, card.height - 5)
            compare(page().selected.length, 2, "Empty card space toggles selection")
            mouseClick(findChild(card, "selectUpdate-user:Alpha"))
            compare(page().selected.length, 1, "Checkbox must not also activate card selection")
            backend.busy = true
            mouseClick(version)
            compare(page().selected.length, 1, "Busy cards cannot change selection")
            backend.busy = false
            for (const target of ["updateAppIcon", "updateAppName", "updateAppPublisher"]) {
                open(); ready()
                backend.updates = Object.assign({}, backend.updates, {items: backend.updates.items.map(item => Object.assign({}, item, {developer:"Example publisher"}))})
                waitForPolish(page())
                card = findChild(page(), "updateRow-user:Alpha")
                mouseClick(findChild(card, target))
                tryCompare(stack(), "depth", 2)
                compare(main.selectedApp.id, "Alpha", "Header opens the app details")
                main.goBack(); tryCompare(stack(), "busy", false)
            }
            open(); ready()
            const changed = Object.assign(row("Alpha", "user"), {permissions:{state:"changed",groups:[]}})
            backend.updates = {state:"ready",items:[changed]}
            waitForPolish(page())
            card = findChild(page(), "updateRow-user:Alpha")
            mouseClick(findChild(card, "viewUpdatePermissionChanges"))
            compare(page().selected.length, 1, "Permission button must not toggle selection")
            const dialog = findChild(page(), "appPermissionsDialog")
            tryCompare(dialog, "opened", true)
            dialog.close(); tryCompare(dialog, "visible", false)
        } finally { main.showCatalog(); tryCompare(stack(), "busy", false); main.contentItem.LayoutMirroring.enabled = false }
    }
    function test_card_hover_regions_data() {
        return test_changed_permissions_orange_contrast_data()
    }
    function test_card_hover_regions(data) {
        const oldBackground = main.palette.window, oldForeground = main.palette.windowText
        main.palette.window = data.background; main.palette.windowText = data.foreground
        main.contentItem.LayoutMirroring.enabled = data.rtl
        try {
            open(); ready()
            const card = findChild(page(), "updateRow-user:Alpha")
            const header = findChild(card, "updateAppDetailsButton")
            mouseMove(main, 2, 2)
            tryCompare(card, "color", main.surfaceColor)
            mouseMove(header)
            tryCompare(header, "hovered", true)
            compare(card.color, main.surfaceColor)
            compare(header.background.color, main.hoverColor)
            compare(header.background.border.width, 1)
            mouseMove(card, card.width / 2, card.height - 5)
            tryCompare(header, "hovered", false)
            compare(card.color, main.cardHoverColor)
            compare(header.background.color, Qt.color("transparent"))
            compare(page().selected.length, 2, "Hover does not change selection")
            mouseMove(main, 2, 2)
            tryCompare(card, "color", main.surfaceColor)
            header.forceActiveFocus(Qt.TabFocusReason)
            verify(header.visualFocus)
            compare(header.background.border.width, 2)
            compare(header.background.border.color, main.accentColor)
        } finally {
            main.contentItem.LayoutMirroring.enabled = false
            main.palette.window = oldBackground; main.palette.windowText = oldForeground
        }
    }
    function test_card_drag_scroll_does_not_toggle_selection() {
        open()
        const items = []
        for (let index = 0; index < 40; ++index) items.push(row("Scroll app " + index, "user"))
        backend.updates = {state:"ready", items:items}
        const view = findChild(page(), "updatesList")
        tryVerify(() => view.contentHeight > view.height)
        tryVerify(() => view.itemAtIndex(0) !== null)
        const card = view.itemAtIndex(0)
        mouseDrag(card, card.width / 2, card.height - 10, 0, -120)
        tryVerify(() => view.contentY > 0)
        compare(page().selected.length, 40, "Scrolling must not toggle a card")
        view.cancelFlick()
    }
    function test_single_update_all_label() {
        open()
        backend.updates = {state:"ready", items:[row("Alpha", "user")]}
        const button = findChild(page(), "updateActionButton")
        tryCompare(button, "text", "Update All Apps")
        backend.selectAllUpdates(false)
        compare(button.text, "Update selected apps"); verify(!button.enabled)
        backend.selectAllUpdates(true)
        compare(button.text, "Update All Apps"); verify(button.enabled)
    }
    function test_version_labels_data() {
        return [{tag:"refresh804", oldVersion:"8.0.4", newVersion:"8.0.4", text:"8.0.4 (Refresh)"},
            {tag:"refresh171", oldVersion:"1.7.1", newVersion:"1.7.1", text:"1.7.1 (Refresh)"},
            {tag:"new", oldVersion:"1.7.1", newVersion:"1.7.2", text:"1.7.1 → 1.7.2"},
            {tag:"revisions", oldVersion:"Revision abc123", newVersion:"Revision def456", text:"Revision abc123 → Revision def456"},
            {tag:"missing", oldVersion:"", newVersion:"", text:""},
            {tag:"addition", oldVersion:"", newVersion:"49.2", text:"49.2"},
            {tag:"old-only", oldVersion:"49.1", newVersion:"", text:"49.1"}]
    }
    function test_version_labels(data) {
        open()
        backend.updates = {state:"ready", items:[Object.assign(row("Alpha", "user"), data)]}
        const list = findChild(page(), "updatesList")
        tryVerify(function() { return list.itemAtIndex(0) !== null })
        const label = findChild(list.itemAtIndex(0), "updateVersion")
        compare(label.Accessible.name, data.text)
        compare(label.textFormat, Text.RichText)
        if(!data.oldVersion && !data.newVersion){compare(label.text,"");return}
        verify(label.text.indexOf('<font color=') >= 0)
        if(!data.oldVersion || !data.newVersion){
            verify(label.text.indexOf("→")<0);verify(label.text.indexOf("↓")<0);return
        }
        if (data.oldVersion && data.oldVersion === data.newVersion) {
            compare(label.text.split('<font color=').length - 1, 1)
            verify(label.text.indexOf("→") < 0)
        } else {
            verify(label.text.indexOf("<br/>↓<br/>")>=0)
            verify(label.text.indexOf("→")<0)
        }
    }
    function test_long_headers_keep_compact_cards_data() {
        return [{tag:"ltr", rtl:false}, {tag:"rtl", rtl:true}]
    }
    function test_cards_share_compact_size_and_preserve_scan_order() {
        main.width = 1180
        open()
        const shortApp = Object.assign(row("Firefox", "user"), {developer:"Mozilla"})
        const longApp = row("org.mozilla.firefox.Locale", "user")
        backend.updates = {state:"ready",items:[longApp,shortApp]}
        const view = findChild(page(), "updatesList")
        tryVerify(() => view.itemAtIndex(0) && view.itemAtIndex(1))
        waitForPolish(view);wait(50)
        const longCard = view.itemAtIndex(0), shortCard = view.itemAtIndex(1)
        compare(shortCard.modelData.key, shortApp.key)
        compare(longCard.modelData.key, longApp.key)
        compare(shortCard.width, page().cardWidth(shortApp))
        compare(longCard.width, page().cardWidth(longApp))
        compare(longCard.width, shortCard.width)
        compare(shortCard.width,main.appCardWidth)
        compare(shortCard.height, longCard.height)
        const shortWidth = shortCard.width
        backend.updates = {state:"ready",items:[shortApp]}
        waitForPolish(view);wait(30)
        compare(view.itemAtIndex(0).width, shortWidth)
    }
    function test_unqueued_scan_order_stays_stable_with_many_cards() {
        open()
        const items=Array.from({length:50},(_,index)=>row("App"+index,"user"))
        backend.updates={state:"ready",items:items}
        const view=findChild(page(),"updatesList")
        tryCompare(view,"count",50)
        for(let index=0;index<6;index++) {
            tryVerify(()=>view.itemAtIndex(index)!==null)
            compare(view.itemAtIndex(index).modelData.key,items[index].key)
        }
    }
    function test_queue_order_overrides_scan_order() {
        open()
        const alpha=row("Alpha","user"),beta=row("Beta","user")
        backend.updates={state:"ready",items:[alpha,beta]}
        backend.jobs=[Object.assign({},beta,{index:0,action:"update",active:true,queued:false,queuePosition:1}),
            Object.assign({},alpha,{index:1,action:"update",active:true,queued:true,queuePosition:2})]
        const view=findChild(page(),"updatesList")
        tryVerify(()=>view.itemAtIndex(0) && view.itemAtIndex(0).modelData.key===beta.key)
        waitForPolish(view);wait(30)
        const first=view.itemAtIndex(0).mapToItem(view.contentItem,0,0)
        compare(first.y,0)
        compare(first.x,0)
        compare(view.itemAtIndex(1).modelData.key,alpha.key)
        backend.jobs=backend.jobs.map(job=>Object.assign({},job,{progress:0.5}))
        compare(view.itemAtIndex(0).modelData.key,beta.key)
    }
    function test_independent_cards_virtualize_and_scroll_data() {
        return [{tag:"ltr",rtl:false},{tag:"rtl",rtl:true}]
    }
    function test_independent_cards_virtualize_and_scroll(data) {
        main.width=1180; main.height=760
        main.contentItem.LayoutMirroring.enabled=data.rtl
        try {
            open()
            backend.updates={state:"ready",items:Array.from({length:200},(_,i)=>row(i%2 ? "org.mozilla.firefox.Locale "+i : "Firefox "+i,"user"))}
            const view=findChild(page(),"updatesList")
            tryVerify(()=>view.itemAtIndex(0)!==null)
            wait(100)
            let loaded=0
            for(let i=0;i<200;i++) if(view.itemAtIndex(i)) loaded++
            verify(loaded<30,"Only nearby cards should instantiate controls")
            const a=view.itemAtIndex(0),b=view.itemAtIndex(1)
            const ap=a.mapToItem(view.contentItem,0,0),bp=b.mapToItem(view.contentItem,0,0)
            verify(ap.x+a.width<=bp.x || bp.x+b.width<=ap.x || ap.y+a.height<=bp.y || bp.y+b.height<=ap.y)
            view.contentY=view.contentHeight-view.height
            tryVerify(()=>view.itemAtIndex(199)!==null)
            tryVerify(()=>view.itemAtIndex(0)===null)
            view.contentY=0
            tryVerify(()=>view.itemAtIndex(0)!==null)
        } finally { main.contentItem.LayoutMirroring.enabled=false }
    }
    function test_long_headers_keep_compact_cards(data) {
        main.width = 980
        main.contentItem.LayoutMirroring.enabled = data.rtl
        try {
            open()
            const app = Object.assign(row("org.mozilla.firefox.Locale", "user"),
                {developer:"A publisher with a longer name", oldVersion:"<old&>", newVersion:"<new&>"})
            backend.updates = {state:"ready",items:[app]}
            const grid = findChild(page(), "updatesList")
            tryVerify(() => grid.itemAtIndex(0) !== null)
            waitForPolish(grid); wait(50)
            const card = grid.itemAtIndex(0)
            const title = findChild(card, "updateAppName")
            const author = findChild(card, "updateAppPublisher")
            verify(title.lineCount <= 2)
            verify(author.lineCount <= 2)
            compare(card.width,main.appCardWidth)
            verify(card.height >= card.cardContentHeight)
            const version = findChild(card, "updateVersion")
            verify(version.text.indexOf("&lt;old&amp;&gt;") >= 0)
            verify(version.text.indexOf("&lt;new&amp;&gt;") >= 0)
        } finally { main.contentItem.LayoutMirroring.enabled = false }
    }
    function test_changed_permissions_orange_contrast_data() {
        return [{tag:"dark-ltr",background:"#202326",foreground:"#ffffff",rtl:false},
            {tag:"dark-rtl",background:"#202326",foreground:"#ffffff",rtl:true},
            {tag:"light-ltr",background:"#eff0f1",foreground:"#202326",rtl:false},
            {tag:"light-rtl",background:"#eff0f1",foreground:"#202326",rtl:true}]
    }
    function test_changed_permissions_orange_contrast(data) {
        const oldBackground=main.palette.window,oldForeground=main.palette.windowText
        try {
            main.palette.window=data.background;main.palette.windowText=data.foreground
            main.contentItem.LayoutMirroring.enabled=data.rtl
            open()
            backend.updates={state:"ready",items:[Object.assign(row("Alpha","user"),{permissions:{state:"changed",groups:[]}})]}
            const view=findChild(page(),"updatesList")
            tryVerify(()=>view.itemAtIndex(0)!==null)
            const card=view.itemAtIndex(0),label=findChild(card,"updatePermissionsStatus")
            verify(label.visible)
            verify(label.color.r>label.color.g && label.color.g>label.color.b)
            verify(ThemeColors.contrast(label.color,card.color)>=4.5)
        } finally {
            main.palette.window=oldBackground;main.palette.windowText=oldForeground
            main.contentItem.LayoutMirroring.enabled=false
        }
    }
    function test_permission_status_data() {
        return [{tag:"unchanged", state:"unchanged", runtime:false, visible:false, text:""},
            {tag:"changed", state:"changed", runtime:false, visible:true, text:"Permissions changed"},
            {tag:"unavailable", state:"unavailable", runtime:false, visible:true, text:"Permission comparison unavailable"},
            {tag:"runtime", state:"unavailable", runtime:true, visible:false, text:"Permission comparison unavailable"},
            {tag:"runtimeChanged", state:"changed", runtime:true, visible:false, text:"Permissions changed"}]
    }
    function test_permission_status(data) {
        open()
        backend.updates = {state:"ready", items:[Object.assign(row("Alpha", "user"),
            {runtime:data.runtime, permissions:{state:data.state, groups:[]}})]}
        const list = findChild(page(), "updatesList")
        tryVerify(function() { return list.itemAtIndex(0) !== null })
        const label = findChild(list.itemAtIndex(0), "updatePermissionsStatus")
        compare(label.visible, data.visible); compare(label.text, data.text)
        const button = findChild(list.itemAtIndex(0), "viewUpdatePermissionChanges")
        compare(button.visible, !data.runtime && data.state === "changed")
        if (button.visible) {
            waitForPolish(page()); waitForRendering(button); mouseClick(button)
            const dialog = findChild(page(), "appPermissionsDialog")
            tryCompare(dialog, "opened", true)
            dialog.close(); tryCompare(dialog, "visible", false)
        }
    }
    function test_running_updates_hide_selection_and_permissions_data() {
        return [{tag:"ltr", rtl:false}, {tag:"rtl", rtl:true}]
    }
    function test_running_updates_hide_selection_and_permissions(data) {
        main.width = 900; main.height = 720
        main.contentItem.LayoutMirroring.enabled = data.rtl
        try {
            open()
            const alpha = Object.assign(row("Alpha", "user"), {permissions:{state:"changed", groups:[]}})
            const beta = Object.assign(row("Beta", "user"), {runtime:true, permissions:null})
            backend.updates = {state:"ready", items:[alpha, beta]}
            const list = findChild(page(), "updatesList")
            tryVerify(() => list.itemAtIndex(0) && list.itemAtIndex(1))
            const first = list.itemAtIndex(0), second = list.itemAtIndex(1)
            compare(findChild(first, "updateVersion").font.pixelSize, 13)
            compare(findChild(second, "updateVersion").font.pixelSize, 16)
            const permissionButton = findChild(first, "viewUpdatePermissionChanges")
            verify(permissionButton.visible)
            verify(!findChild(second, "updatePermissionsStatus").visible)
            verify(!findChild(second, "viewUpdatePermissionChanges").visible)
            waitForPolish(page()); waitForRendering(permissionButton)
            const icon = findChild(first, "updateAppIcon")
            const title = findChild(first, "updateAppName")
            const iconPosition = icon.mapToItem(first, 0, 0)
            const titlePosition = title.mapToItem(first, data.rtl ? title.width : 0, 0)
            mouseClick(permissionButton)
            const dialog = findChild(page(), "appPermissionsDialog")
            tryCompare(dialog, "opened", true)
            backend.busy = true
            backend.jobs = [
                {index:0, key:alpha.key, action:"update", active:true, queued:false, progress:0.4,
                    status:"Downloading…", phase:"download", operations:[{ref:"Alpha", commit:"a"}]},
                {index:1, key:beta.key, action:"update", active:true, queued:true, status:"Queued", queuePosition:2, queueTotal:2}]
            verify(page().updating)
            compare(findChild(second, "updateVersion").font.pixelSize, 13)
            tryCompare(dialog, "visible", false)
            waitForPolish(page())
            const runningIcon=icon.mapToItem(first,0,0)
            const runningTitle=title.mapToItem(first,data.rtl ? title.width : 0,0)
            fuzzyCompare(data.rtl ? runningIcon.x+icon.width : runningIcon.x,
                data.rtl ? first.width-12 : 12,1)
            verify(data.rtl ? runningIcon.x>iconPosition.x : runningIcon.x<iconPosition.x)
            verify(data.rtl ? runningTitle.x>titlePosition.x : runningTitle.x<titlePosition.x)
            const labelAfter=title.mapToItem(first,0,0)
            fuzzyCompare(data.rtl ? runningIcon.x-(labelAfter.x+title.width)
                : labelAfter.x-(runningIcon.x+icon.width),14,1)
            for (const control of ["selectAllUpdates", "updatesDownloadSummary"])
                verify(!findChild(page(), control).visible, control + " hidden")
            for (const card of [first, second]) {
                verify(!findChild(card, "selectUpdate-" + card.modelData.key).visible)
                verify(!findChild(card, "updatePermissionsStatus").visible)
                verify(!findChild(card, "viewUpdatePermissionChanges").visible)
            }
            verify(findChild(first, "updateJobProgress").visible)
            compare(findChild(second, "updateJobStatus").text, data.rtl ? "Pending… \u20662/2\u2069" : "Pending… 2/2")
            verify(findChild(second, "updateJobStatus").visible)
            verify(findChild(second, "queuedPositionLabel")===null)
            wait(60)
            const queued = findChild(second, "updateJobStatus")
            const bar = findChild(first, "overallInstallProgress")
            fuzzyCompare(queued.mapToItem(second, queued.width / 2, queued.height / 2).x, second.width / 2, 1)
            fuzzyCompare(queued.mapToItem(second, 0, queued.height / 2).y,
                         bar.mapToItem(first, 0, bar.height / 2).y, 1)
            backend.updates = Object.assign({}, backend.updates, {items:[beta]})
            backend.jobs = [
                Object.assign({}, backend.jobs[0], {active:false, status:"Complete"}),
                Object.assign({}, backend.jobs[1], {queued:false, phase:"download", progress:0.6,
                    operations:[{ref:"Beta", commit:"a"}]})]
            tryCompare(list, "count", 1)
            waitForPolish(list)
            tryVerify(() => list.itemAtIndex(0) && findChild(list.itemAtIndex(0), "updateJobProgress").visible,
                      2000, "Next job retains progress after removing the first card")
            backend.jobs = []; backend.busy = false
            verify(!page().updating)
            verify(findChild(page(), "updatesDownloadSummary").visible)
            verify(findChild(list.itemAtIndex(0), "selectUpdate-user:Beta").visible)
        } finally {
            main.contentItem.LayoutMirroring.enabled = Qt.binding(function() { return main.rtl })
        }
    }
    function test_queued_updates_have_status_only_data() {
        const cases = []
        for (const theme of [{tag:"dark", background:"#202326", foreground:"#ffffff"},
                             {tag:"light", background:"#eff0f1", foreground:"#202326"}])
            for (const progress of [0, 0.45]) cases.push(Object.assign({}, theme, {tag:theme.tag + progress, progress:progress}))
        return cases
    }
    function test_queued_updates_have_status_only(data) {
        const originalBackground = main.palette.window, originalForeground = main.palette.windowText
        main.palette.window = data.background; main.palette.windowText = data.foreground
        open(); ready()
        const list = findChild(page(), "updatesList")
        const card = list.itemAtIndex(0), other = list.itemAtIndex(1)
        let label = findChild(card, "updateJobStatus")
        const progress = findChild(card, "updateJobProgress")
        const bar = findChild(progress, "overallInstallProgress")
        const queued = {key:"user:Alpha", action:"update", active:true, queued:true, progress:data.progress, status:"Queued"}
        backend.jobs = [queued]
        label = findChild(card, "updateJobStatus")
        verify(label.visible); compare(label.text, "Pending…"); verify(!progress.visible && !bar.visible)
        verify(label.font.bold); compare(label.color, main.textColor)
        verify(!findChild(other, "updateJobStatus").visible)
        backend.jobs = [Object.assign({}, queued, {queued:false, progress:0.5, status:"Updating…"})]
        label = findChild(card, "updateJobStatus")
        verify(progress.visible); compare(bar.value, 0.5); compare(label.text, "Updating…")
        verify(!label.font.bold); compare(label.color, main.mutedTextColor)
        backend.jobs = [queued]
        label = findChild(card, "updateJobStatus")
        verify(!progress.visible); compare(label.text, "Pending…")
        verify(label.font.bold); compare(label.color, main.textColor)
        backend.jobs = [Object.assign({}, queued, {cancelling:true, status:"Cancelling…"})]
        label = findChild(card, "updateJobStatus")
        compare(label.text, "Cancelling…"); verify(!progress.visible)
        verify(!label.font.bold); compare(label.color, main.mutedTextColor)
        backend.jobs = [Object.assign({}, queued, {active:false, queued:false, failed:true, status:"Failed", error:"Connection lost"})]
        verify(!progress.visible); compare(label.text, "Failed\nConnection lost")
        verify(!label.font.bold); compare(label.color, main.accentTextColor)
        backend.jobs = [Object.assign({}, queued, {active:false, queued:false, status:"Complete"})]
        verify(!progress.visible); compare(label.text, "Complete")
        backend.jobs = []
        verify(!label.visible && !progress.visible)
        main.palette.window = originalBackground; main.palette.windowText = originalForeground
    }
    function test_shared_live_progress_data() { return test_layout_data() }
    function test_shared_live_progress(data) {
        main.width = data.width; main.height = data.height; open(); ready()
        const card = findChild(page(), "updatesList").itemAtIndex(0)
        const progress = findChild(card, "updateJobProgress")
        const bar = findChild(progress, "overallInstallProgress")
        const bytes = findChild(progress, "downloadBytesLabel")
        const percentage = findChild(progress, "overallPercentageLabel")
        const status = findChild(card, "updateJobStatus")
        const size = findChild(card, "updateDownloadSize")
        const job = {index:0, key:"user:Alpha", action:"update", active:true, queued:false, queuePosition:2, queueTotal:5,
            progress:0.5, hasDownload:true, downloadComplete:false, phase:"download",
            downloadedSize:"128.00 MiB", downloadTotalSize:"512.00 MiB", downloadSpeed:"2.30 MiB/s",
            status:"Dependency: shared\nDownloading…", operations:[{ref:"Alpha", commit:"a", downloadBytes:100}]}
        backend.jobs = [job]; waitForPolish(page()); wait(30)
        verify(progress.visible && bar.visible && !bar.indeterminate)
        compare(findChild(progress, "queuePositionLabel").text, data.rtl ? "\u20662/5\u2069" : "2/5")
        verify(findChild(progress, "queuePositionLabel").visible)
        compare(bar.value, 0.5); compare(findChild(bar,"progressActivity"), null)
        compare(bytes.text.replace(/\n/g," "), "128.00 MiB / 512.00 MiB (2.30 MiB/s)"); verify(bytes.visible)
        compare(bytes.color, main.textColor); compare(percentage.text, "50%")
        verify(!status.visible, "Shared display replaces duplicate download status")
        compare(size.text, "Size: 512.00 MiB")
        verify(bytes.x + bytes.width <= percentage.x, "Bytes and percentage must not overlap")
        verify(bytes.contentWidth <= bytes.width + 1, "Bytes wrap in narrow cards")
        verify(bar.width > 0 && bar.width <= card.width)
        backend.jobs = [Object.assign({}, job, {phase:"install", progress:0.95, progressIndeterminate:true, downloadComplete:true,
            downloadTotalSize:"256.00 MiB"})]
        verify(!bytes.visible); verify(bar.indeterminate); verify(!percentage.visible)
        compare(findChild(progress,"progressStageLabel").text,"Installing…")
        compare(size.text, "Size: 256.00 MiB")
        backend.jobs = [Object.assign({}, job, {hasDownload:false, downloadComplete:true, progressIndeterminate:true,
            downloadTotalSize:"0 B", phase:"install"})]
        verify(!bytes.visible && bar.visible && bar.indeterminate); compare(size.text, "Size: 0 B")
        backend.jobs = [Object.assign({}, job, {operations:[], status:"Preparing…"})]
        verify(bar.indeterminate); verify(!bytes.visible && !percentage.visible)
        verify(status.visible); compare(status.text, "Preparing…")
        backend.jobs = [job]; backend.review = {jobIndex:0}
        verify(status.visible, "Review status remains visible")
        backend.review = ({})
        verify(!status.visible)
        backend.jobs = [Object.assign({}, job, {cancelling:true, status:"Cancelling…"})]
        verify(status.visible); compare(status.text, "Cancelling…")
        backend.jobs = [Object.assign({}, job, {active:false, failed:true, status:"Failed", error:"Connection lost"})]
        verify(status.visible && !progress.visible); compare(status.text, "Failed\nConnection lost")
        backend.jobs = [Object.assign({}, job, {active:false, progress:1, status:"Complete"})]
        verify(!progress.visible); compare(status.text, "Complete")
    }
    function test_resolved_download_totals() {
        open(); ready()
        const summary = findChild(page(), "updatesDownloadSummary")
        const operations = [{ref:"Alpha", commit:"a", downloadBytes:100, receivedBytes:60, downloadProgress:1},
            {ref:"shared", commit:"b", downloadBytes:200, receivedBytes:0, downloadProgress:1}]
        backend.jobs = [{key:"user:Alpha", action:"update", active:true, operations:operations}]
        compare(page().selectedBytes, 160) // 60 actual + 100 for Beta; cached shared runtime is zero.
        compare(summary.text, "2 selected - Total size: 160 B")
        backend.jobs = [{key:"user:Alpha", action:"update", active:true, queued:true, operations:operations}]
        compare(page().selectedBytes, 400, "Queued values must not replace the plan")
        backend.jobs = [{key:"user:Alpha", action:"update", active:true, operations:
            [{ref:"Alpha", commit:"a", downloadBytes:100, receivedBytes:150, downloadProgress:0.9}]}]
        compare(page().selectedBytes, 450, "Received bytes may exceed the initial estimate")
        backend.jobs = [{key:"user:Alpha", action:"update", active:false, operations:
            [{ref:"shared", commit:"b", downloadBytes:200, receivedBytes:80, downloadProgress:1}]},
            {key:"user:Beta", action:"update", active:true, operations:
            [{ref:"shared", commit:"b", downloadBytes:200, receivedBytes:0, downloadProgress:1}]}]
        compare(page().selectedBytes, 280, "A later cache hit must not erase the shared bytes already received")
        backend.selectAllUpdates(false)
        compare(summary.text, "0 selected - Total size: 0 B")
    }
    function test_download_size_labels_data() {
        return [{tag:"zero", bytes:0, text:"0 B"}, {tag:"small", bytes:1024, text:"1.00 KiB"},
            {tag:"large", bytes:1170378588, text:"1.09 GiB"}]
    }
    function test_download_size_labels(data) {
        open()
        backend.updates = {state:"ready", items:[Object.assign(row("Alpha", "user"), {downloadBytes:data.bytes})]}
        const list = findChild(page(), "updatesList")
        tryVerify(function() { return list.itemAtIndex(0) !== null })
        compare(findChild(list.itemAtIndex(0), "updateDownloadSize").text, "Size: " + data.text)
    }
    function test_old_jobs_do_not_supply_new_scan_totals() {
        open()
        const candidate = Object.assign(row("Alpha", "user"), {oldCommit:"old", commit:"new", downloadBytes:300})
        backend.updates = {state:"ready", items:[candidate]}
        const list = findChild(page(), "updatesList")
        tryVerify(function() { return list.itemAtIndex(0) !== null })
        const card = list.itemAtIndex(0)
        const oldJob = {key:candidate.key, action:"update", active:false, status:"Complete",
            oldCommit:"older", commit:"old", downloadTotalSize:"10 B", plan:candidate.plan,
            operations:[{ref:"Alpha", commit:"a", downloadBytes:100, receivedBytes:10, downloadProgress:1}]}
        backend.jobs = [oldJob]
        compare(page().selectedBytes, 300)
        verify(!findChild(card, "updateJobStatus").visible)
        compare(findChild(card, "updateDownloadSize").text, "Size: 300 B")
        backend.jobs = [Object.assign({}, oldJob, {oldCommit:"old", commit:"new",
            plan:[{ref:"Alpha", commit:"a"}, {ref:"shared", commit:"previous-runtime"}]})]
        compare(page().selectedBytes, 300, "Old dependency refresh must not supply current transfer totals")
        verify(!findChild(card, "updateJobStatus").visible)
        backend.jobs = [Object.assign({}, oldJob, {oldCommit:"old", commit:"new"})]
        compare(page().selectedBytes, 210)
        compare(findChild(card, "updateDownloadSize").text, "Size: 10 B")
    }
    function test_replanned_live_job_keeps_progress_after_earlier_rows_finish_data() {
        return [{tag:"app",runtime:false},{tag:"runtime",runtime:true}]
    }
    function test_replanned_live_job_keeps_progress_after_earlier_rows_finish(data) {
        open()
        const candidate=Object.assign(row("Remaining","system"),{oldCommit:"old",commit:"new",runtime:data.runtime})
        backend.updates={state:"ready",items:[row("Finished","system"),candidate]}
        const job={index:1,key:candidate.key,action:"update",active:true,queued:false,
            commit:"new",oldCommit:"old",scanPlan:candidate.plan,
            plan:[{ref:"Remaining",commit:"re-resolved"}],
            operations:[{ref:"Remaining",commit:"re-resolved",downloadBytes:100}],
            progress:0.27,progressPercent:27,phase:"download",hasDownload:true,
            downloadedSize:"27 B",downloadTotalSize:"100 B",downloadSpeed:"10 B/s"}
        backend.jobs=[job]
        backend.updates={state:"ready",items:[candidate]}
        const list=findChild(page(),"updatesList")
        tryCompare(list,"count",1)
        tryVerify(function(){return list.itemAtIndex(0)!==null})
        const card=list.itemAtIndex(0)
        const progress=findChild(card,"updateJobProgress")
        compare(page().jobFor(candidate).index,1)
        verify(progress.visible)
        compare(findChild(card,"overallPercentageLabel").text,"27%")
        backend.jobs=[Object.assign({},job,{phase:"install",progressIndeterminate:true})]
        verify(progress.visible)
        verify(findChild(card,"overallInstallProgress").indeterminate)
        verify(!findChild(card,"overallPercentageLabel").visible)
        backend.jobs=[Object.assign({},job,{active:false,failed:true,status:"Failed",error:"fixture"})]
        verify(findChild(card,"updateJobStatus").visible)
        verify(findChild(card,"updateJobStatus").text.indexOf("fixture")>=0)
        const later=Object.assign({},candidate,{plan:[{ref:"Remaining",commit:"future"}]})
        compare(page().jobFor(later),null,"A later scan must not inherit the earlier attempt")
    }
    function test_never_says_up_to_date_while_a_runtime_update_is_active() {
        open()
        backend.updates={state:"ready",items:[]}
        backend.jobs=[{index:0,key:"system:runtime",action:"update",runtime:true,active:true,queued:false}]
        verify(findChild(page(),"updatesEmpty").text!=="Your apps are up to date.")
        backend.jobs=[]
        compare(findChild(page(),"updatesEmpty").text,"Your apps are up to date.")
    }
    function test_scopes_and_dates() {
        open(); ready()
        backend.updates = Object.assign({}, backend.updates, {items:[row("Alpha", "user"), row("Alpha", "system")]})
        compare(page().selectedBytes, 600)
        compare(findChild(page(), "updateDates").text,
            "Apps were last updated: 22/09/2026 11:00")
    }
    function test_centered_status_text_is_larger_data() {
        return [
            {tag:"up-to-date",state:"ready",error:"",skipped:[]},
            {tag:"unavailable-sources",state:"ready",error:"",skipped:[{name:"Unavailable source"}]},
            {tag:"cancelled",state:"cancelled",error:"",skipped:[]},
            {tag:"error",state:"error",error:"Fixture error",skipped:[]}]
    }
    function test_centered_status_text_is_larger(data) {
        main.width=720;open()
        backend.updates={state:data.state,items:[],error:data.error,skipped:data.skipped}
        const label=findChild(page(),"updatesEmpty")
        waitForPolish(page())
        verify(label.visible)
        fuzzyCompare(label.font.pointSize,baseFont.pointSize*1.25,0.01)
        verify(label.contentWidth<=label.width+1)
    }
    function test_empty_error_and_busy() {
        open(); backend.updates = {state:"ready", items:[], error:"Offline source"}
        verify(findChild(page(), "updatesEmpty").text.indexOf("up to date") < 0)
        backend.updates = {state:"ready", items:[]}
        compare(findChild(page(), "updatesEmpty").text, "Your apps are up to date.")
        ready(); backend.busy = true
        verify(findChild(page(), "updateActionButton").enabled)
        verify(!findChild(page(), "selectAllUpdates").enabled)
    }
    function test_unavailable_sources_are_not_offered() {
        open()
        backend.updates = {state:"ready", items:[], skipped:["Skipped Firefox: flathub (System) is missing."]}
        verify(findChild(page(), "updatesSkipped").visible)
        verify(findChild(page(), "updatesSkipped").text.indexOf("Firefox") >= 0)
        verify(!findChild(page(), "updatesError").visible)
        verify(findChild(page(), "updatesEmpty").text.indexOf("Your apps are up to date") < 0)
        backend.updates = Object.assign({}, backend.updates, {items:[row("Available app", "user")]})
        compare(page().selected.length, 1)
        verify(findChild(page(), "updateActionButton").enabled)
    }
    function test_layout_data() { return [{tag:"small", width:720, height:520}, {tag:"normal", width:1180, height:760}, {tag:"large", width:1920, height:1080}] }
    function test_layout(data) {
        main.width = data.width; main.height = data.height; open(); ready()
        const list = findChild(page(), "updatesList")
        verify(list.width > 0 && list.height >= 100, "Leave room for update cards")
        verify(page().width < main.width)
        const title = findChild(page(), "appUpdatesTitle"), check = findChild(page(), "updateActionButton")
        verify(title.contentWidth <= title.width + 1, "App Updates title fits")
        const titlePoint = title.mapToItem(page(), 0, 0), checkPoint = check.mapToItem(page(), 0, 0)
        verify(checkPoint.x >= titlePoint.x + title.width || checkPoint.y >= titlePoint.y + title.height,
            "Longer title and check button must not overlap")
        for (const name of ["updateActionButton", "selectAllUpdates", "updateActionButton"]) {
            const button = findChild(page(), name)
            const point = button.mapToItem(page(), 0, 0)
            verify(point.x >= 0 && point.x + button.width <= page().width, name + " must fit beside the sidebar")
        }
        backend.selectUpdate("user:Alpha", false)
        waitForPolish(page())
        const selectedButton = findChild(page(), "updateActionButton")
        compare(selectedButton.text, "Update selected apps")
        const selectedPoint = selectedButton.mapToItem(page(), 0, 0)
        verify(selectedPoint.x >= 0 && selectedPoint.x + selectedButton.width <= page().width,
               "Partial-selection label fits beside the sidebar")
        compare(list.contentWidth, list.width)
        const bar = findChild(page(), "updatesPageScrollBar")
        compare(bar.parent, page().contentItem)
        compare(bar.height, page().height)
        compare(bar.x + bar.width, page().width)
        backend.updates = Object.assign({}, backend.updates, {error:"A repository could not be reached. Please check your connection and try again."})
        waitForPolish(page()); verify(list.height > 0)
    }
    function test_permission_changes_dialog() {
        open(); ready()
        const dialog = findChild(page(), "appPermissionsDialog")
        dialog.app = row("Alpha", "user")
        dialog.changes = {groups:[{id:"files", title:"File Access", icon:"folder", description:"", added:["Downloads - read and write"], removed:["Downloads - read only"]}]}
        dialog.open(); tryCompare(dialog, "opened", true)
        compare(findChild(dialog, "permissionsTitle").text, "Permission Changes - <b>Alpha</b>")
        compare(dialog.groups[0].details, ["Added: Downloads - read and write", "Removed: Downloads - read only"])
        mouseClick(findChild(dialog, "closePermissionsButton")); tryCompare(dialog, "visible", false)
    }
}
