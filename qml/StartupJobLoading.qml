import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    property var job: null
    visible: !!job && job.active === true && job.waitingStartup === true
    spacing: 8
    Item { Layout.fillWidth: true }
    LoadingSpinner {
        objectName: "startupJobSpinner"
        running: parent.visible
        color: window.textColor
        Layout.preferredWidth: 24; Layout.preferredHeight: 24
    }
    Label {
        objectName: "startupJobLoadingText"
        text: qsTranslate("AppCenter", "Loading...")
        color: window.textColor
        wrapMode: Text.Wrap
        Layout.maximumWidth: Math.max(60, parent.width - 48)
    }
    Item { Layout.fillWidth: true }
}
