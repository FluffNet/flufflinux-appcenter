// Safe interactive example: all jobs and app records are simulated.
import QtQuick
import QtTest

FiftyUpdatesPreview {
    id: preview
    autoAudit: false
    property int captureStep: 0
    TestCase { id: screenshot; when: false }
    Timer {
        interval: 800; repeat: true; running: true
        onTriggered: {
            if (preview.captureStep === 0) {
                preview.backend.jobs=[]
                preview.showUpdates()
                preview.backend.updates={state:"ready",items:preview.sampleRows()}
                Qt.callLater(function() {
                    const view=screenshot.findChild(preview,"updatesList")
                    if (view) { view.forceLayout();view.contentY=0 }
                })
            } else if (preview.captureStep === 1) {
                screenshot.grabImage(preview.contentItem).save("/tmp/compact-updates.png")
                preview.backend.installSelectedUpdates()
            } else if (preview.captureStep === 2) {
                screenshot.grabImage(preview.contentItem).save("/tmp/compact-update-progress.png")
                preview.backend.jobs=preview.backend.jobs.map(job=>Object.assign({},job,{active:false,queued:false,progress:1}))
                preview.backend.busy=false
                preview.showDownloads()
            } else if (preview.captureStep === 3) {
                screenshot.grabImage(preview.contentItem).save("/tmp/compact-completed-queue.png")
                preview.showCatalog();preview.selectedCategory="Installed"
            } else {
                screenshot.grabImage(preview.contentItem).save("/tmp/compact-installed.png")
                preview.showDownloads()
                stop()
            }
            preview.captureStep++
        }
    }
}
