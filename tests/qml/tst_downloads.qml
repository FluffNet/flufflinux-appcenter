import QtQuick
import QtTest
import "../../qml" as AppCenter

TestCase {
    name: "Downloads"
    when: main.visible
    AppCenter.Main { id: main; visible: true }
    function job(name, progress, active, failed) {
        return {index: name === "VLC" ? 1 : 0, name: name, progress: progress, active: active, failed: failed,
                status: active ? "Installing" : failed ? "Failed" : "Complete", operations: []}
    }
    SignalSpy { id: membershipSpy; target: main.downloadQueue; signalName: "membershipChanged" }
    function test_progress_does_not_reconcile_membership() {
        const queue = main.downloadQueue
        queue.jobs = [job("Firefox", 0, true, false), job("VLC", 0, true, false)]
        membershipSpy.clear()
        for (let tick = 0; tick < 100; ++tick)
            queue.jobs = [job("Firefox", tick / 100, true, false), job("VLC", 0, true, false)]
        compare(membershipSpy.count, 0)
        queue.jobs = [job("VLC", 0, true, false), job("Firefox", 1, false, false)]
        compare(membershipSpy.count, 1)
        queue.jobs = []
        compare(membershipSpy.count, 2)
    }
    function test_app_icons_in_downloads_data() {
        return [{tag: "downloading", active: true, failed: false},
                {tag: "completed", active: false, failed: false},
                {tag: "failed", active: false, failed: true}]
    }
    function test_app_icons_in_downloads(data) {
        const queue = main.downloadQueue
        const stack = findChild(main, "navigationStack")
        const artwork = Qt.resolvedUrl("../../assets/flufflinux-appcenter.svg").toString()
        queue.jobs = [Object.assign(job("Test App", 0.5, data.active, data.failed), {icon: artwork})]
        main.showDownloads()
        tryCompare(stack, "busy", false)
        const row = findChild(stack.currentItem, "downloadJobs").itemAtIndex(0)
        const icon = findChild(row, "downloadAppIcon")
        const title = findChild(row, "downloadAppName")
        const textColumn = findChild(row, "downloadAppText")
        tryCompare(icon, "status", Image.Ready)
        compare(icon.source.toString(), main.iconSource(artwork))
        compare(icon.width, 56)
        compare(icon.height, 56)
        compare(icon.fillMode, Image.PreserveAspectFit)
        const iconPosition = icon.mapToItem(row, 0, 0)
        const titlePosition = title.mapToItem(row, 0, 0)
        const textPosition = textColumn.mapToItem(row, 0, 0)
        verify(iconPosition.x + icon.width < titlePosition.x, "Icon must sit beside, not over, the title")
        verify(Math.abs(iconPosition.y + icon.height / 2 - textPosition.y - textColumn.height / 2) < 1,
               "Icon must be centered beside the title, publisher and action group")
        // Invalid local artwork gets a themed fallback, then a new source
        // recovers automatically rather than keeping the previous error.
        queue.jobs = [Object.assign(job("Missing", 0, data.active, data.failed), {icon: "file:///nonexistent/appcenter-test-icon.png"})]
        const missing = findChild(findChild(stack.currentItem, "downloadJobs").itemAtIndex(0), "downloadAppIcon")
        tryCompare(missing, "loadFailed", true)
        compare(missing.source.toString(), main.iconSource("application-x-executable"))
        queue.jobs = [Object.assign(job("Recovered", 1, false, false), {icon: artwork})]
        tryCompare(findChild(findChild(stack.currentItem, "downloadJobs").itemAtIndex(0), "downloadAppIcon"), "status", Image.Ready)
        main.goBack(); tryCompare(stack, "busy", false)
        queue.jobs = []
    }
    function test_queue_navigation_and_completion() {
        const queue = main.downloadQueue
        const stack = findChild(main, "navigationStack")
        const catalog = stack.currentItem
        const button = findChild(catalog, "downloadsButton")
        compare(button.visible, false)
        queue.jobs = [job("Firefox", 0, true, false), job("VLC", 0, true, false)]
        compare(queue.activeCount, 2)
        compare(button.visible, true)
        mouseClick(button)
        tryCompare(stack, "busy", false)
        compare(stack.currentItem.objectName, "downloadsPage")
        queue.jobs = [job("Firefox", 1, false, false), job("VLC", 0.6, true, false)]
        compare(queue.activeCount, 1)
        compare(queue.progress, 0.8)
        main.goBack()
        tryCompare(stack, "busy", false)
        compare(stack.currentItem, catalog)
        queue.jobs = [job("Firefox", 1, false, false), job("VLC", 1, false, false)]
        compare(queue.activeCount, 0)
        compare(queue.progress, 1)
        compare(button.visible, true)
        main.showDownloads()
        tryCompare(stack, "busy", false)
        main.goBack()
        tryCompare(stack, "busy", false)
        compare(button.visible, true)
        compare(button.unreadResult, false)
        compare(queue.jobs.length, 2)
        compare(button.text, "Queue")
        queue.jobs = [job("VLC", 0.3, false, true)]
        compare(queue.hasError, true)
        compare(queue.activeCount, 0)
        compare(button.visible, true)
    }
    function test_queue_button_centers_its_arrow_and_label() {
        main.showCatalog()
        const stack = findChild(main, "navigationStack")
        tryCompare(stack, "busy", false)
        const button = findChild(stack.currentItem, "downloadsButton")
        const content = findChild(button, "queueButtonContent")
        for (const active of [true, false]) {
            main.downloadQueue.jobs = [job("Firefox", 0.5, active, false)]
            waitForPolish(button)
            const center = content.mapToItem(button, content.width / 2, content.height / 2)
            fuzzyCompare(center.x, button.width / 2, 1)
            fuzzyCompare(center.y, button.height / 2, 1)
        }
        main.downloadQueue.jobs = []
    }
    function test_only_queued_hides_header_progress() {
        main.showCatalog()
        const stack = findChild(main, "navigationStack")
        tryCompare(stack, "busy", false)
        const queue = main.downloadQueue
        const button = findChild(stack.currentItem, "downloadsButton")
        const bar = findChild(button, "queueButtonProgress")
        const waiting = Object.assign(job("Waiting", 0.4, true, false), {queued:true})
        queue.jobs = [waiting]
        compare(queue.activeCount, 1); compare(queue.runningCount, 0)
        verify(button.visible); verify(!bar.visible)
        compare(button.Accessible.name, "Queue: 1 queued")
        queue.jobs = [waiting, job("Running", 0.5, true, false)]
        compare(queue.activeCount, 2); compare(queue.runningCount, 1); verify(bar.visible)
        queue.jobs = [Object.assign({}, waiting, {queued:false})]
        compare(queue.runningCount, 1); verify(bar.visible)
        queue.jobs = [Object.assign({}, waiting, {active:false, queued:false})]
        compare(queue.runningCount, 0); verify(!bar.visible)
        queue.jobs = []
        verify(!button.visible && !bar.visible)
    }
    function test_queue_progress_keeps_completed_work_and_ignores_old_batches() {
        const queue = main.downloadQueue
        const first = Object.assign(job("Firefox",0.9,true,false),{queueBatch:2})
        const second = Object.assign(job("VLC",0,true,false),{queueBatch:2,queued:true})
        const history = Object.assign(job("Old",1,false,false),{queueBatch:1,index:99})
        queue.jobs = [history,first,second]
        compare(queue.progress,0.45)
        queue.jobs = [history,Object.assign({},first,{active:false,progress:1}),second]
        compare(queue.progress,0.5, "Completing a job must not reset the header to zero")
        queue.jobs = [history,Object.assign({},first,{active:false,progress:1}),Object.assign({},second,{queued:false,progress:0.5})]
        compare(queue.progress,0.75)
        queue.jobs = [Object.assign({},first,{active:false}),Object.assign({},second,{active:false})]
        compare(queue.progress,1)
        queue.jobs = []
    }
}
