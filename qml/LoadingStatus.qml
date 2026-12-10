import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: status
    property string text: ""
    property string detail: ""
    property real value: 0
    property string statusObjectName: "loadingStatusText"
    property string spinnerObjectName: "loadingStatusSpinner"
    property string percentageObjectName: "loadingStatusPercentage"
    property string progressObjectName: "loadingStatusProgress"
    property string detailObjectName: "loadingStatusDetail"
    FontInfo { id: baseFont; font: window.font }
    spacing: 15
    RowLayout {
        Layout.fillWidth: true; spacing: 12.5
        LoadingSpinner {
            objectName: status.spinnerObjectName
            running: status.visible; color: window.textColor
            Layout.preferredWidth: 30; Layout.preferredHeight: 30
        }
        PageStatusLabel {
            objectName: status.statusObjectName
            text: status.text; font.pointSize: baseFont.pointSize * 1.25
            textFormat: Text.PlainText; wrapMode: Text.Wrap
            Layout.fillWidth: true; Layout.minimumWidth: 0
        }
        PageStatusLabel {
            objectName: status.percentageObjectName
            text: qsTranslate("AppCenter", "%1%").arg(Math.floor(progress.value))
            font.pointSize: baseFont.pointSize * 1.25
            Layout.minimumWidth: 60; horizontalAlignment: Text.AlignRight
        }
    }
    FluffProgressBar {
        id: progress
        objectName: status.progressObjectName
        Layout.fillWidth: true
        Layout.preferredHeight: 10; Layout.minimumHeight: 10; Layout.maximumHeight: 10
        from: 0; to: 100; value: Math.max(0, Math.min(100, status.value))
        Accessible.name: status.text
    }
    Label {
        objectName: status.detailObjectName
        visible: status.detail.length > 0
        text: status.detail; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
        font.pointSize: baseFont.pointSize * 1.25
        Layout.fillWidth: true; Layout.minimumWidth: 0; color: window.mutedTextColor
    }
}
