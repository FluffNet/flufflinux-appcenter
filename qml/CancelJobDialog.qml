import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Bidi.js" as Bidi

Dialog {
    id: dialog
    objectName: "cancelJobDialog"
    property var requestedJob: null
    readonly property bool allDownloads: !!requestedJob && requestedJob.allDownloads === true
    readonly property var currentJob: {
        if (!requestedJob) return null
        if (allDownloads)
            return window.downloadQueue.jobs.find(job => job.active && !job.cancelling
                && Number(job.queueBatch || 0) === requestedJob.queueBatch) || null
        if (requestedJob.extensions)
            return window.extensionProgress && window.extensionProgress.queueBatch === requestedJob.queueBatch
                ? window.extensionProgress : null
        return window.backendJobs.find(job => job.index === requestedJob.index
            && job.id === requestedJob.id && job.action === requestedJob.action) || null
    }
    function requestDownloads() {
        if (!window.downloadQueue.allActiveCount) return
        requestedJob = {allDownloads: true, queueBatch: window.downloadQueue.currentBatch}
        open()
    }
    function requestExtensions(batch) {
        const progress=window.extensionProgress
        if(!progress || !progress.active || progress.queueBatch!==batch || (progress.queued && progress.started!==true)) return
        requestedJob={extensions:true,queueBatch:batch,action:"update",name:qsTranslate("AppCenter","App Extensions")}
        open()
    }
    function request(index) {
        const job=window.backendJobs.find(job=>job.index===index && job.active && !job.cancelling)
        if (!job) return
        requestedJob=Object.assign({},job)
        open()
    }
    onCurrentJobChanged: Qt.callLater(function() {
        if (visible && (!currentJob || !currentJob.active || currentJob.cancelling)) close()
    })
    onAccepted: {
        if (!window.backend || !currentJob || !currentJob.active || currentJob.cancelling) return
        if (allDownloads) window.backend.cancelDownloads(requestedJob.queueBatch)
        else if (requestedJob.extensions) window.backend.cancelExtensionUpdates(requestedJob.queueBatch)
        else window.backend.cancelJob(currentJob.index)
    }
    onClosed: requestedJob=null
    onOpened: rejectButton.forceActiveFocus(Qt.TabFocusReason)
    anchors.centerIn: parent
    width: Math.min(window.width-48,480)
    implicitHeight: titleMeasure.implicitHeight + 32 + messageMeasure.implicitHeight
        + footer.implicitHeight + topPadding + bottomPadding + 2 * spacing
    height: Math.min(window.height-48, implicitHeight)
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    padding: 20
    title: allDownloads ? qsTr("Cancel All")
        : Bidi.format(requestedJob && requestedJob.action === "install" ? qsTr("Cancel installing %1")
        : requestedJob && requestedJob.action === "uninstall" ? qsTr("Cancel removing %1")
        : qsTr("Cancel updating %1"),
        [requestedJob ? requestedJob.name || requestedJob.id : ""], mirrored)
    background: Rectangle { color:window.raisedSurfaceColor;radius:window.cornerRadius;border.color:window.borderColor }
    // Measure against the fixed popup width, independently of KDE's allocated
    // content height. Long wrapped text must not feed back into popup sizing.
    Text {
        id: titleMeasure
        visible: false; width: dialog.width-40
        text: dialog.title; textFormat: Text.PlainText; wrapMode: Text.Wrap
        font.pixelSize: 22
    }
    Text {
        id: messageMeasure
        visible: false; width: dialog.width-dialog.leftPadding-dialog.rightPadding
        text: message.text; textFormat: Text.PlainText; wrapMode: Text.Wrap
        font: message.font
    }
    header: Label {
        text:dialog.title;textFormat:Text.PlainText;wrapMode:Text.Wrap
        font.pixelSize:22;color:window.textColor
        leftPadding:20;rightPadding:20;topPadding:20;bottomPadding:12
    }
    contentItem: Label {
        id: message
        objectName: "cancelJobMessage"
        text: dialog.allDownloads ? qsTr("Cancel all running and queued tasks?")
            : Bidi.format(dialog.requestedJob && dialog.requestedJob.action === "install"
            ? qsTr("Do you want to cancel the installation of %1?")
            : dialog.requestedJob && dialog.requestedJob.action === "uninstall"
            ? qsTr("Do you want to cancel the removal of %1?")
            : qsTr("Do you want to cancel the update of %1?"),
            [dialog.requestedJob ? dialog.requestedJob.name || dialog.requestedJob.id : ""], dialog.mirrored)
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: window.textColor
    }
    footer: Item {
        implicitHeight:buttons.implicitHeight+24
        RowLayout {
            id:buttons
            anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top
            anchors.margins:16;spacing:8
            FluffButton {
                objectName:"confirmCancelJobButton"
                Layout.fillWidth:true;Layout.minimumWidth:0
                text:qsTr("Yes");icon.name:"dialog-ok"
                onClicked:dialog.accept()
            }
            FluffButton {
                id:rejectButton
                objectName:"rejectCancelJobButton"
                Layout.fillWidth:true;Layout.minimumWidth:0
                text:qsTr("No");icon.name:"dialog-cancel"
                onClicked:dialog.reject()
            }
        }
    }
}
