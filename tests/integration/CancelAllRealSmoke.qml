import QtQuick
import QtTest
import "../../qml" as AppCenter

AppCenter.Main {
    id: main
    visible: true
    width: 900; height: 760
    catalogStats: null; catalogPreferences: null
    property string scenario: "accept"
    property string expectedTitle: "Cancel All"
    property string expectedMessage: "Cancel all running and queued tasks?"
    Component.onCompleted: console.log("CANCEL_ALL_REAL_BOOT", scenario)
    property int stage: 0
    property int ticks: 0
    property int completedBeforeCancel: 0
    property int batch: -1
    property bool sawRunning: false
    property bool sawPending: false
    TestCase { id: probe; when: false }
    function check(ok, message) {
        if (!ok) { console.error("CANCEL_ALL_REAL_FAIL", scenario, stage, message); Qt.exit(2) }
        return ok
    }
    function beginRecovery() { backend.checkForUpdates(); stage = 6 }
    Timer {
        interval: 20; repeat: true; running: true
        onTriggered: {
            if (++main.ticks > 6000) { console.error("CANCEL_ALL_REAL_TIMEOUT", main.stage); Qt.exit(3); return }
            const jobs = main.backendJobs
            const apps = jobs.filter(job => !main.isExtension(job))
            const dialog = probe.findChild(main, "cancelJobDialog")
            if (main.stage === 0) {
                if (main.installedLoading || main.catalogLoading || main.backend.busy) return
                main.showUpdates(); main.backend.checkForUpdates(); main.stage = 1
            } else if (main.stage === 1) {
                if (main.extensionState.state === "checking") return
                if (!main.check(main.extensionState.state === "ready", JSON.stringify(main.extensionState))) return
                main.backend.selectAllUpdates(true); main.backend.installSelectedUpdates(); main.showDownloads(); main.stage = 2
            } else if (main.stage === 2) {
                if (!jobs.length) return
                const completed = apps.filter(job => !job.active && !job.failed).length
                const running = jobs.some(job => job.active && !job.queued)
                const pending = jobs.some(job => job.active && job.queued)
                if (main.scenario === "extensions") {
                    if (apps.some(job => job.active) || !main.extensionProgress || !main.extensionProgress.started || !main.extensionProgress.active) return
                } else if (!completed || !running || !pending) return
                main.completedBeforeCancel = completed
                main.sawRunning = running; main.sawPending = pending
                main.batch = main.downloadQueue.currentBatch
                main.requestCancelDownloads(); main.stage = 3
            } else if (main.stage === 3) {
                if (!dialog.opened) return
                if (!main.check(dialog.title === main.expectedTitle, "localized title: " + dialog.title)) return
                if (!main.check(probe.findChild(dialog, "cancelJobMessage").text === main.expectedMessage, "localized confirmation")) return
                if (main.scenario === "reject") { dialog.reject(); main.stage = 8 }
                else { dialog.accept(); main.stage = 4 }
            } else if (main.stage === 4) {
                if (main.backend.busy || jobs.some(job => job.active)) return
                if (!main.check(!jobs.some(job => job.failed), "Cancel must not create Failed history")) return
                if (!main.check(apps.filter(job => !job.active && !job.failed).length >= main.completedBeforeCancel, "completed app history retained")) return
                if (!main.check(!main.extensionProgress || !main.extensionProgress.active, "extension work stopped")) return
                console.log("CANCEL_ALL_REAL_CANCELLED", JSON.stringify({scenario:main.scenario,completed:main.completedBeforeCancel,running:main.sawRunning,pending:main.sawPending,batch:main.batch}))
                settle.restart(); main.stage = 5
            } else if (main.stage === 6) {
                if (main.extensionState.state === "checking") return
                if (!main.check(main.extensionState.state === "ready", "recovery scan: " + JSON.stringify(main.extensionState))) return
                if (main.updateItems.length) { main.backend.selectAllUpdates(true); main.backend.installSelectedUpdates(); main.stage = 7 }
                else main.stage = 7
            } else if (main.stage === 7 || main.stage === 8) {
                if (main.backend.busy || jobs.some(job => job.active)) return
                if (!main.check(!jobs.some(job => job.failed), "recovery/reject finished without errors")) return
                console.log("CANCEL_ALL_REAL_PASS", main.scenario)
                Qt.exit(0)
            }
        }
    }
    Timer { id: settle; interval: 500; onTriggered: { if (main.check(!main.backendJobs.some(job=>job.active), "buffered events cannot revive cancellation")) main.beginRecovery() } }
}
