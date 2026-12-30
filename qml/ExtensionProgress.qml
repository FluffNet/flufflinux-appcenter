import QtQuick
import QtQuick.Layouts
import "Bidi.js" as Bidi

ColumnLayout {
    id: group
    property var job: window.extensionProgress
    property bool inlineCancel: true
    readonly property bool canCancel: !!job && (job.started === true || job.queued !== true)
    visible: !!job && job.active === true
    spacing: 8
    FluffButton {
        objectName: group.inlineCancel ? "cancelExtensionUpdatesButton" : ""
        visible: group.inlineCancel && group.canCancel
        text: qsTranslate("AppCenter", "Cancel"); icon.name: "dialog-cancel"
        Layout.alignment: Qt.AlignHCenter
        onClicked: window.requestCancelExtensions(group.job.queueBatch)
    }
    StartupJobLoading { Layout.fillWidth: true; job: group.job }
    PageStatusLabel {
        objectName: "extensionCompletedCount"
        visible: !group.job || !group.job.waitingStartup
        Layout.fillWidth: true
        horizontalAlignment: group.job && group.job.queued ? Text.AlignHCenter : Text.AlignLeft
        text: !group.job ? "" : (group.job.queued ? qsTranslate("AppCenter","Pending…")+" " : "")
            + Bidi.format("%1",[Number(group.job.completed).toLocaleString(Qt.locale(),'f',0)+"/"+Number(group.job.total).toLocaleString(Qt.locale(),'f',0)],window.rtl)
    }
    InstallationProgress {
        objectName: "extensionInstallProgress"
        Layout.fillWidth: true
        job: group.job
    }
}
