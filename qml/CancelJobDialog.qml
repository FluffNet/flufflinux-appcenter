import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Bidi.js" as Bidi

Dialog {
    id: dialog
    objectName: "cancelJobDialog"
    property var requestedJob: null
    readonly property var currentJob: requestedJob ? window.backendJobs.find(job => job.index === requestedJob.index
        && job.id === requestedJob.id && job.action === requestedJob.action) || null : null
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
        if (window.backend && currentJob && currentJob.active && !currentJob.cancelling)
            window.backend.cancelJob(currentJob.index)
    }
    onClosed: requestedJob=null
    onOpened: rejectButton.forceActiveFocus(Qt.TabFocusReason)
    anchors.centerIn: parent
    width: Math.min(window.width-48,480)
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    padding: 20
    title: Bidi.format(requestedJob && requestedJob.action === "install" ? qsTr("Cancel installing %1?")
        : requestedJob && requestedJob.action === "uninstall" ? qsTr("Cancel removing %1?")
        : qsTr("Cancel updating %1?"),
        [requestedJob ? requestedJob.name || requestedJob.id : ""], mirrored)
    background: Rectangle { color:window.raisedSurfaceColor;radius:window.cornerRadius;border.color:window.borderColor }
    header: Label {
        text:dialog.title;textFormat:Text.PlainText;wrapMode:Text.Wrap
        font.pixelSize:22;color:window.textColor
        leftPadding:20;rightPadding:20;topPadding:20;bottomPadding:12
    }
    contentItem: Label {
        objectName:"cancelJobMessage"
        text: qsTr("Completed changes will be kept.")
        textFormat:Text.PlainText;wrapMode:Text.Wrap;color:window.textColor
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
