import QtQuick
import QtQuick.Controls

ToolButton {
    id: control
    hoverEnabled: true
    objectName: "downloadsButton"
    focusPolicy: Qt.TabFocus
    PointerFocusHandler {}
    width: Math.max(146, implicitWidth); height: 48
    text: qsTr("Queue")
    display: AbstractButton.TextBesideIcon
    spacing: 10
    leftPadding: 14; rightPadding: 14
    palette.buttonText: window.textColor
    readonly property bool unreadResult: window.downloadQueue.allActiveCount === 0
                                        && !window.downloadQueue.completionSeen
    visible: window.downloadQueue.buttonVisible
    contentItem: Item {
        implicitWidth: row.implicitWidth
        implicitHeight: row.implicitHeight
        Row {
            id: row
            objectName: "queueButtonContent"
            anchors.centerIn: parent
            spacing: control.spacing
            DownloadArrow {
                width: 24; height: 24
                anchors.verticalCenter: parent.verticalCenter
                color: window.textColor
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font: control.font
                color: window.textColor
            }
        }
    }
    topPadding: 8; bottomPadding: 8
    Accessible.name: window.downloadQueue.allActiveCount === 0
        ? (window.downloadQueue.hasError ? qsTr("Queue finished with errors") : qsTr("Queue complete"))
        : window.downloadQueue.activeCount === 0 ? qsTranslate("AppCenter", "App Extensions")
        : window.downloadQueue.runningCount === 0 ? qsTr("Queue: %1 queued").arg(window.downloadQueue.displayActiveCount)
        : qsTr("Queue: %1 active, %2% complete")
        .arg(window.downloadQueue.displayActiveCount).arg(Math.round(window.downloadQueue.progress * 100))
    ToolTip.visible: hovered
    ToolTip.text: qsTr("Queue")
    onClicked: window.showDownloads()
    background: Rectangle {
        radius: window.cornerRadius
        border.width: control.visualFocus ? 2 : 1
        color: control.hovered ? window.hoverColor : window.raisedSurfaceColor
        border.color: control.visualFocus ? window.accentColor : window.borderColor
        Rectangle {
            objectName: "queueButtonProgress"
            visible: window.downloadQueue.runningCount > 0
            x: 6; y: parent.height - 7
            width: parent.width - 12; height: 3; radius: 1.5
            color: window.borderColor
            Rectangle {
                anchors.left: parent.left
                width: parent.width * window.downloadQueue.progress
                height: parent.height; radius: 1.5
                color: window.accentColor
            }
        }
    }
    Rectangle {
        visible: window.downloadQueue.displayActiveCount > 0 || control.unreadResult
        anchors.right: parent.right; anchors.rightMargin: -5
        anchors.top: parent.top; anchors.topMargin: -5
        width: Math.max(22, countLabel.implicitWidth + 10); height: 22; radius: 11
        color: control.unreadResult && !window.downloadQueue.hasError ? "#18763a" : window.accentColor
        Label {
            id: countLabel
            anchors.centerIn: parent
            text: control.unreadResult ? (window.downloadQueue.hasError ? "×" : "✓")
                                      : window.downloadQueue.displayActiveCount
            color: control.unreadResult && !window.downloadQueue.hasError ? "white" : window.accentForegroundColor
            font.pixelSize: 12; font.bold: true
        }
    }
}
