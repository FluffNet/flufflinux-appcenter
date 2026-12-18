import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter

TestCase {
    id: testCase
    name: "DownloadsPage"
    when: main.visible
    QtObject {
        id: backend
        property var jobs: []
        property var review: ({})
        property var installedApps: []
        property bool installedLoading: false
        property string installedError: ""
        property int iconRevision: 0
        property bool busy: false
        property var installSizes: ({})
        property var launched: null
        property int cancelledIndex: -1
        property int cancelledBatch: -1
        property int clearCount: 0
        property int clearedIndex: -1
        signal appOpened(var app)
        signal inputError(string message)
        function launchApp(app) { launched = app }
        function cancelJob(index) { cancelledIndex = index }
        function cancelDownloads(batch) { cancelledBatch = batch }
        function clearDownloadHistory() { ++clearCount; jobs = jobs.filter(job => job.active) }
        function clearFailedJob(index) {
            clearedIndex = index
            jobs = jobs.filter(job => job.index !== index || job.active || !job.failed)
        }
    }
    AppCenter.Main { id: main; backend: backend; visible: true }
    readonly property var app: { return {
        id: "org.example.App", name: "Example application", installation: "user",
        installedBranch: "stable", installedArch: "x86_64", installedVersion: "1.0", installedSize: "512.00 MiB"
    } }
    readonly property var job: { return {
        id: app.id, name: app.name, index: 3, action: "install", active: true, progress: 0.25,
        status: "Downloading dependency", hasDownload: true, downloadComplete: false,
        downloadedSize: "128.00 MiB", downloadTotalSize: "512.00 MiB", downloadSpeed: "2.30 MiB/s",
        operations: [{name: "org.example.Runtime", dependency: true, status: "Complete", downloadSize: "384.00 MiB"},
                     {name: app.id, status: "Downloading", downloadSize: "128.00 MiB"}]
    } }
    function stack() { return findChild(main, "navigationStack") }
    function card() { return findChild(stack().currentItem, "downloadJobs").itemAtIndex(0) }
    function confirmCancellation() {
        const dialog=findChild(main,"cancelJobDialog")
        tryCompare(dialog,"opened",true)
        mouseClick(findChild(dialog,"confirmCancelJobButton"))
        tryCompare(dialog,"visible",false)
    }
    function visibleText(item) {
        if (!item.visible) return ""
        let result = item.text || ""
        for (const child of (item.children || [])) result += "\n" + visibleText(child)
        return result
    }
    function init() {
        main.width = 1180
        backend.jobs = [Object.assign({}, job)]
        main.showDownloads()
        tryCompare(stack(), "busy", false)
        waitForRendering(stack().currentItem)
    }
    function cleanup() {
        main.extensionPreviewCard = null
        main.extensionProgressOverride = null
        main.contentItem.LayoutMirroring.enabled = main.rtl
        main.showCatalog()
        tryCompare(stack(), "busy", false)
        backend.jobs = []; backend.installedApps = []; backend.review = ({})
        backend.launched = null; backend.cancelledIndex = -1; backend.cancelledBatch = -1
        backend.clearCount = 0; main.catalog = []
        backend.clearedIndex = -1
    }
    function test_queue_action_alignment_data() {
        return [{tag:"ltr", rtl:false}, {tag:"rtl", rtl:true}]
    }
    function test_queue_action_alignment(data) {
        main.contentItem.LayoutMirroring.enabled = data.rtl
        const jobs = [
            {oldVersion:"1.0", newVersion:"2.0", developer:"Example"},
            {oldVersion:"2.17.7", newVersion:"2.17.7", queued:true},
            {name:"Application with a very long title that wraps", newVersion:"3.1"},
            {action:"install"},
            {active:false, oldVersion:"1.2", newVersion:"1.3"}
        ].map((entry, i) => Object.assign({}, job, {index:i, id:"org.example.App"+i, action:"update"}, entry))
        main.extensionPreviewCard = main.makeExtensionCard([{downloadBytes:1024}])
        main.extensionProgressOverride = {active:true, started:true, queued:false, completed:1, total:2}
        backend.jobs = jobs
        const view = findChild(stack().currentItem, "downloadJobs")
        tryCompare(view, "count", jobs.length + 1)
        tryVerify(() => view.itemAtIndex(5) !== null)
        waitForRendering(view)
        waitForPolish(view)
        function top(item, name) { return findChild(item, name).mapToItem(item, 0, 0).y }
        const actionY = top(view.itemAtIndex(0), "cancelDownloadButton")
        const versionY = top(view.itemAtIndex(0), "downloadJobVersion")
        const group = view.itemAtIndex(5)
        compare(top(group, "cancelExtensionUpdatesButton"), actionY)
        verify(findChild(group, "cancelExtensionUpdatesButton").visible)
        verify(actionY > versionY && actionY < 240, "Unexpected action position " + actionY)
        for (let i = 0; i < jobs.length; ++i) {
            const item = view.itemAtIndex(i)
            compare(top(item, i === 4 ? "clearCompletedDownloadButton" : "cancelDownloadButton"), actionY)
            const label = findChild(item, "downloadJobVersion")
            if (label.visible) {
                compare(top(item, "downloadJobVersion"), versionY)
                verify(versionY + label.contentHeight <= actionY, [i,versionY,label.contentHeight,actionY,view.headerHeight,view.versionHeight].join(","))
            }
        }
        backend.jobs = jobs.map(entry => Object.assign({}, entry, {queued:false, progress:0.8}))
        waitForPolish(view)
        compare(top(view.itemAtIndex(1), "cancelDownloadButton"), actionY)
    }
    function test_whole_card_hover() {
        tryVerify(()=>card()!==null)
        const item=card(), title=findChild(item,"downloadAppDetailsButton")
        mouseMove(item,item.width-4,item.height-4)
        tryCompare(item.background,"color",main.cardHoverColor)
        mouseMove(title,title.width/2,title.height/2)
        tryCompare(item.background,"color",main.cardHoverColor)
        compare(title.background.color,Qt.rgba(0,0,0,0))
        const cancel=findChild(item,"cancelDownloadButton")
        mouseMove(cancel,cancel.width/2,cancel.height/2)
        tryCompare(item.background,"color",main.cardHoverColor)
        mouseMove(stack().currentItem,2,2)
        tryCompare(item.background,"color",main.surfaceColor)
    }
    function test_wheel_over_populated_queue_cards() {
        main.requestActivate();tryCompare(main,"active",true)
        backend.jobs=Array.from({length:50},(_,i)=>Object.assign({},job,{index:i,queued:i>0,queuePosition:i+1,queueTotal:50}))
        const view=findChild(stack().currentItem,"downloadJobs")
        tryCompare(view,"count",50)
        tryVerify(()=>view.itemAtIndex(0)!==null)
        for(const targetName of ["body","downloadAppDetailsButton","cancelDownloadButton"]) {
            view.positionViewAtBeginning();wait(100)
            const card=view.itemAtIndex(0)
            const target=targetName==="body" ? card : findChild(card,targetName)
            mouseWheel(target,targetName==="body" ? target.width-6 : target.width/2,
                       targetName==="body" ? target.height-6 : target.height/2,0,-120,Qt.NoButton)
            tryVerify(()=>view.contentY>0,2000,"Wheel over "+targetName+" scrolls the populated Queue")
            wait(400)
        }
    }
    function test_scrollbar_has_separate_gutter_data() {
        const cases = []
        for (const rtl of [false, true]) for (const width of [720, 1180])
            cases.push({tag: (rtl ? "rtl-" : "ltr-") + width, rtl: rtl, width: width})
        return cases
    }
    function test_scrollbar_has_separate_gutter(data) {
        main.width = data.width
        main.contentItem.LayoutMirroring.enabled = data.rtl
        backend.jobs = Array.from({length: 200}, (_, index) => Object.assign({}, job,
            {index: index, id: "org.example.App" + index}))
        const page = stack().currentItem
        const rows = findChild(page, "downloadJobs")
        const bar = findChild(page, "downloadsPageScrollBar")
        waitForPolish(page)
        tryCompare(bar, "visible", true)
        compare(bar.parent, page.contentItem)
        compare(bar.height, page.contentItem.height)
        const rail = bar.mapToItem(page.contentItem, 0, 0)
        const viewport = rows.mapToItem(page.contentItem, 0, 0)
        verify(data.rtl ? rail.x + bar.width + 8 <= viewport.x
                        : viewport.x + rows.width + 8 <= rail.x,
               "The entire scrollbar must stay outside the card viewport with an 8px gap")
        compare(data.rtl ? rail.x : rail.x + bar.width, data.rtl ? 0 : page.contentItem.width)
        const thumb = bar.contentItem
        mousePress(thumb, thumb.width / 2, thumb.height / 2)
        mouseMove(thumb, thumb.width / 2, thumb.height / 2 + 100, 30)
        mouseRelease(thumb, thumb.width / 2, thumb.height / 2 + 100)
        verify(rows.contentY > 0, "Dragging the external rail still scrolls the queue")
        backend.jobs = []
        tryCompare(bar, "visible", false)
    }
    function test_open_details_from_icon_and_title_data() {
        return [{tag: "icon", object: "downloadAppIcon"}, {tag: "title", object: "downloadAppName"}]
    }
    function test_open_details_from_icon_and_title(data) {
        main.catalog = [Object.assign({}, app, {summary: "App information", description: "Description", screenshots: [], developer: "Developer", category: "Utilities", homepage: "", license: "MIT"})]
        const downloads = stack().currentItem
        mouseClick(findChild(card(), data.object))
        tryCompare(stack(), "busy", false)
        compare(stack().depth, 3)
        compare(stack().currentItem.app.id, app.id)
        compare(stack().currentItem.app.description, "Description")
        mouseClick(findChild(stack().currentItem, "backButton"))
        tryCompare(stack(), "busy", false)
        compare(stack().currentItem, downloads, "Back should return to the same Downloads page")
        compare(backend.jobs.length, 1)
    }
    function test_whole_card_navigation_data() {
        const cases = []
        for (const rtl of [false, true]) for (const target of ["body", "downloadJobVersion", "downloadBytesLabel"])
            cases.push({tag:(rtl ? "rtl-" : "ltr-") + target, rtl:rtl, target:target})
        return cases
    }
    function test_whole_card_navigation(data) {
        main.contentItem.LayoutMirroring.enabled = data.rtl
        main.catalog = [Object.assign({}, app, {description:"Card details", screenshots:[]})]
        backend.jobs = [Object.assign({}, job, {action:"update", oldVersion:"1.0", newVersion:"2.0"})]
        const downloads = stack().currentItem
        if (data.target === "body") mouseClick(card(), card().width - 5, card().height - 5)
        else mouseClick(findChild(card(), data.target))
        tryCompare(stack(), "busy", false)
        compare(stack().currentItem.app.id, app.id)
        compare(stack().currentItem.app.description, "Card details")
        main.goBack(); tryCompare(stack(), "busy", false)
        compare(stack().currentItem, downloads)
        mouseClick(findChild(card(), "cancelDownloadButton"))
        compare(stack().currentItem, downloads, "Cancel must not open app details")
        const dialog = findChild(main, "cancelJobDialog")
        tryCompare(dialog, "opened", true)
        mouseClick(findChild(dialog, "rejectCancelJobButton"))
        tryCompare(dialog, "visible", false)
    }
    function test_card_drag_scroll_does_not_navigate_data() {
        return [{tag:"mouse", touch:false}, {tag:"touch", touch:true}]
    }
    function test_card_drag_scroll_does_not_navigate(data) {
        backend.jobs = Array.from({length:40}, (_, index) => Object.assign({}, job, {index:index}))
        const downloads = stack().currentItem
        const view = findChild(downloads, "downloadJobs")
        tryCompare(view, "count", 40)
        tryVerify(() => view.contentHeight > view.height && view.itemAtIndex(0) !== null)
        const item = view.itemAtIndex(0), x = item.width - 8, y = item.height - 8
        if (data.touch) {
            const sequence = touchEvent(item)
            sequence.press(0, item, x, y).commit()
            for (let step = 1; step <= 5; ++step) {
                sequence.move(0, item, x, y - step * 26).commit()
                wait(20)
            }
            sequence.release(0, item, x, y - 130).commit()
        } else mouseDrag(item, x, y, 0, -130)
        tryVerify(() => view.contentY > 0)
        compare(stack().currentItem, downloads, "Dragging must scroll without opening app details")
        view.cancelFlick()
    }
    function test_extensions_card_hovers_without_navigation() {
        backend.jobs = [Object.assign({}, job, {id:"org.example.Runtime", action:"update", extension:true,
            runtime:true, flatpakRef:"runtime/org.example.Runtime/x86_64/stable", operations:[]})]
        const view = findChild(stack().currentItem, "downloadJobs")
        tryCompare(view, "count", 1)
        tryVerify(() => view.itemAtIndex(0) !== null)
        const item = view.itemAtIndex(0), header = findChild(item, "downloadAppDetailsButton")
        verify(item.modelData.extensionGroup)
        compare(item.detailsApp, null)
        verify(!header.enabled); verify(!header.hoverEnabled)
        mouseMove(header)
        tryCompare(item.background, "color", main.cardHoverColor)
        compare(header.background.color, Qt.color("transparent"))
        mouseMove(item, item.width - 5, item.height - 5)
        compare(item.background.color, main.cardHoverColor)
        const downloads = stack().currentItem
        mouseClick(header)
        mouseClick(item, item.width - 5, item.height - 5)
        compare(stack().currentItem, downloads)
    }
    function test_progress_updates_preserve_a_pressed_card_data() {
        return [{tag: "icon", object: "downloadAppIcon"}, {tag: "title", object: "downloadAppName"},
                {tag: "cancel", object: "cancelDownloadButton"}]
    }
    function test_progress_updates_preserve_a_pressed_card(data) {
        const originalCard = card()
        const button = findChild(originalCard, data.object)
        mousePress(button)
        for (let update = 1; update <= 8; ++update) {
            backend.jobs = [Object.assign({}, job, {progress: update / 10, downloadedSize: update + " MiB"})]
            compare(card(), originalCard, "Progress must update the existing card, not replace it mid-click")
        }
        mouseRelease(button)
        if (data.tag === "cancel") { compare(backend.cancelledIndex,-1);confirmCancellation();compare(backend.cancelledIndex, job.index) }
        else {
            tryCompare(stack(), "busy", false)
            compare(stack().currentItem.app.id, app.id, "One press/release opens details despite progress updates")
        }
    }
    function test_cancel_all_tracks_the_confirmed_batch() {
        main.width = 720
        const page = stack().currentItem
        const cancel = findChild(page, "cancelAllDownloadsButton")
        const dialog = findChild(main, "cancelJobDialog")
        const running = Object.assign({}, job, {queueBatch: 7})
        const extension = Object.assign({}, job, {queueBatch: 7, index: 4, queued: true,
            action: "update", flatpakRef: "runtime/org.example.Extension/x86_64/stable"})
        backend.jobs = [running, extension]
        waitForPolish(page)
        const title = findChild(page, "downloadsTitle")
        verify(Math.abs(title.mapToItem(page, title.width / 2, 0).x - page.width / 2) < 1)
        verify(title.mapToItem(page, title.width, 0).x <= cancel.mapToItem(page, 0, 0).x)
        mouseClick(cancel)
        tryCompare(dialog, "opened", true)
        compare(dialog.title, "Cancel All")
        mouseClick(findChild(dialog, "rejectCancelJobButton"))
        tryCompare(dialog, "visible", false)
        compare(backend.cancelledBatch, -1)
        mouseClick(cancel)
        tryCompare(dialog, "opened", true)
        backend.jobs = [extension]
        confirmCancellation()
        compare(backend.cancelledBatch, 7)
        compare(backend.clearCount, 0)
        backend.jobs = [Object.assign({}, running, {active: false})]
        verify(!cancel.visible)
    }
    function test_cancel_all_dismisses_when_a_new_batch_replaces_the_queue() {
        backend.jobs = [Object.assign({}, job, {queueBatch: 1})]
        mouseClick(findChild(stack().currentItem, "cancelAllDownloadsButton"))
        const dialog = findChild(main, "cancelJobDialog")
        tryCompare(dialog, "opened", true)
        backend.jobs = [Object.assign({}, job, {queueBatch: 2})]
        tryCompare(dialog, "visible", false)
        compare(backend.cancelledBatch, -1)
    }
    function test_clear_history_preserves_active_jobs() {
        const clear = findChild(stack().currentItem, "clearDownloadHistoryButton")
        verify(clear.visible && !clear.enabled)
        backend.jobs = [job, Object.assign({}, job, {id: "org.example.Done", index: 4, active: false, status: "Complete"}),
            Object.assign({}, job, {id: "org.example.Failed", index: 5, active: false, failed: true, status: "Failed"})]
        verify(clear.enabled)
        mouseClick(clear)
        compare(backend.clearCount, 1)
        compare(backend.jobs.length, 1)
        compare(backend.jobs[0].index, 3)
        verify(!clear.enabled)
        backend.jobs = [Object.assign({}, job, {active: false, status: "Complete"})]
        mouseClick(clear)
        compare(findChild(stack().currentItem, "downloadJobs").count, 0)
    }
    function test_action_labels_data() {
        const cases = []
        for (const action of ["install", "update"])
            for (const state of ["running", "queued", "complete", "failed"])
                cases.push({tag: action + "-" + state, action: action, state: state})
        return cases
    }
    function test_addon_details_open_parent_not_runtime() {
        const parent = {id:"org.example.Parent", name:"Parent", installation:"user", installedRef:"app/org.example.Parent/x86_64/stable", screenshots:[]}
        backend.installedApps = [parent]
        backend.jobs = [Object.assign({}, job, {id:"org.example.Parent.Plugin", addon:true,
            parent:{installation:parent.installation, installedRef:parent.installedRef}})]
        compare(card().detailsApp.id, parent.id)
        verify(!card().canOpen)
        backend.installedApps = []
        compare(card().detailsApp, null)
    }
    function test_action_labels(data) {
        backend.jobs = [Object.assign({}, job, {action: data.action,
            active: data.state === "running" || data.state === "queued",
            queued: data.state === "queued", failed: data.state === "failed"})]
        compare(findChild(card(), "downloadJobAction").text,
                data.action === "update" ? "Action: Update" : "Action: Install")
        verify(findChild(card(), "downloadJobAction").visible)
    }
    function test_adding_to_live_queue_updates_count_without_replacing_card() {
        const running = Object.assign({}, job, {queuePosition: 2, queueTotal: 5})
        backend.jobs = [running]
        const originalCard = card()
        compare(findChild(originalCard, "queuePositionLabel").text, "2/5")
        backend.jobs = [Object.assign({}, running, {queueTotal: 6}),
            Object.assign({}, job, {id: "org.example.Added", index: 9, name: "Added app", queued: true,
                queuePosition: 6, queueTotal: 6, progress: 0})]
        compare(card(), originalCard)
        compare(findChild(card(), "queuePositionLabel").text, "2/6")
        compare(findChild(stack().currentItem, "downloadJobs").count, 2)
        compare(findChild(card(), "downloadBytesLabel").text, "128.00 MiB / 512.00 MiB (2.30 MiB/s)")
    }
    function test_clear_history_icon_and_header_alignment_data() {
        return [{tag: "wide", width: 1180}, {tag: "narrow", width: 720}]
    }
    function test_clear_history_icon_and_header_alignment(data) {
        main.width = data.width
        backend.jobs = [Object.assign({}, job, {active: false})]
        const page = stack().currentItem
        const clear = findChild(page, "clearDownloadHistoryButton")
        const icon = findChild(clear, "fluffButtonMonochromeIcon")
        const label = findChild(clear, "fluffButtonLabel")
        const title = findChild(page, "downloadsTitle")
        waitForPolish(main.contentItem)
        compare(clear.icon.name, "edit-clear-history")
        verify(icon.visible && label.visible)
        compare(icon.source.toString(), "edit-clear-history")
        compare(icon.color, main.textColor)
        compare(icon.width, 20); compare(icon.height, 20)
        verify(icon.mapToItem(clear, icon.width, 0).x < label.mapToItem(clear, 0, 0).x)
        verify(Math.abs(icon.mapToItem(clear, 0, icon.height / 2).y
                        - label.mapToItem(clear, 0, label.height / 2).y) < 1)
        verify(Math.abs(title.mapToItem(page, title.width / 2, 0).x - page.width / 2) < 1)
        verify(title.mapToItem(page, title.width, 0).x <= clear.mapToItem(page, 0, 0).x)
        verify(clear.mapToItem(page, clear.width, 0).x <= page.width - 11)
    }
    function test_history_changes_preserve_surviving_cards_and_ids() {
        const rows = findChild(stack().currentItem, "downloadJobs")
        const original = card()
        const other = Object.assign({}, job, {index: 8, id: "org.example.Other", name: "Other"})
        backend.jobs = [other, job]
        compare(rows.count, 2)
        compare(rows.itemAtIndex(1), original)
        const otherCard = rows.itemAtIndex(0)
        backend.jobs = [job, other]
        compare(rows.itemAtIndex(0), original)
        compare(rows.itemAtIndex(1), otherCard)
        backend.jobs = [other]
        compare(rows.count, 1)
        compare(rows.itemAtIndex(0), otherCard)
        mouseClick(findChild(otherCard, "cancelDownloadButton"))
        confirmCancellation()
        compare(backend.cancelledIndex, 8, "Removing history must not change a surviving job's cancellation ID")
    }
    function test_bulk_population_clear_and_repopulate() {
        const rows = findChild(stack().currentItem, "downloadJobs")
        backend.jobs = []
        compare(rows.count, 0)
        const jobs = Array.from({length: 200}, (_, index) => Object.assign({}, job,
            {index: index + 1000, id: "org.example.App" + index, name: "App " + index}))
        backend.jobs = jobs
        compare(rows.count, 200)
        for (let i = 0; i < rows.count; ++i) compare(rows.model.get(i).jobIndex, i + 1000)
        const originalCard = rows.itemAtIndex(0)
        verify(originalCard)
        backend.jobs = jobs.map((item, i) => i === 0 ? Object.assign({}, item, {progress: 0.5}) : item)
        compare(rows.itemAtIndex(0), originalCard)
        backend.jobs = []
        compare(rows.count, 0)
        backend.jobs = [Object.assign({}, job, {index: 2001})]
        compare(rows.count, 1)
        compare(rows.model.get(0).jobIndex, 2001)
        mouseClick(findChild(rows.itemAtIndex(0), "cancelDownloadButton"))
        confirmCancellation()
        compare(backend.cancelledIndex, 2001)
    }
    function test_simple_progress_data() {
        return [{tag: "wide", width: 1180}, {tag: "narrow", width: 720}]
    }
    function test_simple_progress(data) {
        main.width = data.width
        waitForRendering(card())
        const text = visibleText(stack().currentItem)
        verify(text.indexOf("This session") < 0)
        verify(text.indexOf("org.example.") < 0, "Neither dependency nor app operation rows should be shown")
        verify(text.indexOf("Complete") < 0)
        const progress = findChild(card(), "overallInstallProgress")
        verify(progress.visible)
        const bytes = findChild(card(), "downloadBytesLabel")
        const percentage = findChild(card(), "overallPercentageLabel")
        compare(bytes.text, "128.00 MiB / 512.00 MiB (2.30 MiB/s)")
        compare(percentage.text, "25%")
        verify(bytes.mapToItem(card(), bytes.width, 0).x <= percentage.mapToItem(card(), 0, 0).x)
        const cancel = findChild(card(), "cancelDownloadButton")
        verify(cancel.width >= 176 && cancel.height >= 56)
        verify(cancel.mapToItem(card(), cancel.width, 0).x <= card().width - 19)
        mouseClick(cancel)
        confirmCancellation()
        compare(backend.cancelledIndex, 3)
        verify(!findChild(card(), "openDownloadButton").visible)
    }
    function test_completed_open_uses_current_installed_record() {
        backend.jobs = [Object.assign({}, job, {active: false, progress: 1, status: "Complete"})]
        verify(!findChild(card(), "openDownloadButton").visible, "Wait for the installed-app refresh")
        backend.installedApps = [app]
        const open = findChild(card(), "openDownloadButton")
        verify(open.visible)
        verify(!findChild(card(), "downloadJobStatus").visible)
        verify(!findChild(card(), "downloadJobProgress").visible)
        verify(!findChild(card(), "cancelDownloadButton").visible)
        verify(visibleText(card()).indexOf("Complete") < 0)
        mouseClick(open)
        compare(backend.launched.id, app.id)
        compare(backend.launched.installation, "user")
        compare(backend.launched.installedBranch, "stable")
        backend.installedApps = []
        verify(!open.visible, "An app uninstalled later must not retain an Open button")
    }
    function test_removing_app_cannot_be_opened_from_history() {
        backend.installedApps = [app]
        backend.jobs = [Object.assign({}, job, {active: false, status: "Complete"}),
                        {id: app.id, index: 4, action: "uninstall", active: true}]
        verify(!findChild(card(), "openDownloadButton").visible)
        compare(findChild(stack().currentItem, "downloadJobs").count, 1)
    }
    function test_failure_keeps_error_not_open() {
        backend.installedApps = [app]
        backend.jobs = [Object.assign({}, job, {active: false, failed: true, status: "Failed", error: "Network unavailable"})]
        verify(!findChild(card(), "openDownloadButton").visible)
        verify(findChild(card(), "downloadJobError").visible)
        compare(findChild(card(), "downloadJobError").text, "Network unavailable")
        compare(findChild(card(), "downloadJobStatus").text, "Failed")
    }
    function test_clear_one_failure_preserves_other_rows_data() {
        return [{tag:"install", action:"install"}, {tag:"update", action:"update"}]
    }
    function test_clear_one_failure_preserves_other_rows(data) {
        backend.jobs = [Object.assign({}, job, {active:false, failed:true, action:data.action}),
            Object.assign({}, job, {index:8, active:false, failed:true}),
            Object.assign({}, job, {index:12}),
            Object.assign({}, job, {index:15, active:false})]
        const rows = findChild(stack().currentItem, "downloadJobs")
        const survivor = rows.itemAtIndex(1)
        const clear = findChild(card(), "clearFailedDownloadButton")
        verify(clear.visible)
        compare(clear.text, "Clear")
        compare(clear.icon.name, findChild(stack().currentItem, "clearDownloadHistoryButton").icon.name)
        verify(!findChild(rows.itemAtIndex(2), "clearFailedDownloadButton").visible)
        verify(!findChild(rows.itemAtIndex(3), "clearFailedDownloadButton").visible)
        waitForPolish(stack().currentItem)
        waitForRendering(clear)
        mouseClick(clear)
        compare(backend.clearedIndex, 3)
        compare(backend.jobs.map(job => job.index).join(","), "8,12,15")
        compare(rows.itemAtIndex(0), survivor)
        waitForPolish(stack().currentItem)
        waitForRendering(survivor)
        mouseClick(findChild(survivor, "clearFailedDownloadButton"))
        compare(backend.clearedIndex, 8)
        compare(backend.jobs.map(job => job.index).join(","), "12,15")
    }
    function test_repo_success_has_no_complete_or_open() {
        backend.jobs = [{index: 3, action: "source", id: "", name: "Repository", active: false, status: "Complete", operations: []}]
        verify(!findChild(card(), "openDownloadButton").visible)
        verify(!findChild(card(), "downloadJobStatus").visible)
        verify(visibleText(card()).indexOf("Complete") < 0)
    }
    function test_queued_and_cancelling_status() {
        backend.jobs = [Object.assign({}, job, {queued: true, status: "Queued"})]
        compare(findChild(card(), "downloadJobStatus").text, "Pending…")
        verify(findChild(card(), "downloadJobStatus").visible)
        verify(!findChild(card(), "downloadJobProgress").visible)
        verify(!findChild(card(), "overallInstallProgress").visible)
        backend.jobs = [Object.assign({}, job, {cancelling: true, status: "Complete"})]
        compare(findChild(card(), "downloadJobStatus").text, "Cancelling…")
        verify(visibleText(card()).indexOf("Complete") < 0)
        backend.jobs = [Object.assign({}, job, {active: false, cancelled: true})]
        compare(findChild(stack().currentItem, "downloadJobs").count, 0)
    }
}
