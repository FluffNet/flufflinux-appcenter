import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Shared touch-friendly actions for app details and Downloads.
Button {
    focusPolicy: Qt.TabFocus
    PointerFocusHandler {}
    id: control
    property bool downloadArrow: false
    property bool blendWithCard: false
    property color cardSurface: window.surfaceColor
    readonly property bool queueActionIcon: icon.name === "view-refresh" || icon.name === "edit-clear-history"
    hoverEnabled: true
    Layout.fillWidth: true
    Layout.minimumWidth: 176
    Layout.minimumHeight: 56
    leftPadding: 16; rightPadding: 16
    topPadding: 12; bottomPadding: 12
    font.pixelSize: 18
    icon.width: 24; icon.height: 24
    background: FluffButtonBackground {
        implicitWidth: 176; implicitHeight: 56
        idleColor: control.blendWithCard ? Qt.tint(control.cardSurface,Qt.rgba(window.textColor.r,window.textColor.g,window.textColor.b,0.012)) : window.raisedSurfaceColor
        activeColor: control.blendWithCard ? Qt.tint(control.cardSurface,Qt.rgba(window.textColor.r,window.textColor.g,window.textColor.b,0.05)) : window.hoverColor
        idleBorderColor: control.blendWithCard ? Qt.tint(control.cardSurface,Qt.rgba(window.textColor.r,window.textColor.g,window.textColor.b,0.16)) : window.borderColor
    }
    contentItem: Item {
        implicitWidth: buttonContent.implicitWidth
        implicitHeight: buttonContent.implicitHeight
        opacity: control.enabled ? 1 : 0.45
        RowLayout {
            id: buttonContent
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width)
            spacing: 10
            DownloadArrow {
                objectName: "installDownloadArrow"
                visible: control.downloadArrow
                Layout.preferredWidth: 24; Layout.preferredHeight: 24
                color: window.darkMode ? "#65d88b" : "#16823e"
            }
            Image {
                objectName: "appActionIcon"
                visible: !control.downloadArrow && !control.queueActionIcon && control.icon.name !== "media-playback-start"
                Layout.preferredWidth: 24; Layout.preferredHeight: 24
                sourceSize: Qt.size(24, 24)
                source: !visible ? "" : control.icon.source.toString().length > 0 ? control.icon.source : window.iconSource(control.icon.name)
                fillMode: Image.PreserveAspectFit
            }
            Kirigami.Icon {
                objectName: "queueActionIcon"
                visible: !control.downloadArrow && control.queueActionIcon
                Layout.preferredWidth: 24; Layout.preferredHeight: 24
                source: visible ? control.icon.name : ""
                isMask: true
                color: window.textColor
                Accessible.ignored: true
            }
            Kirigami.Icon {
                objectName: "openActionIcon"
                visible: !control.downloadArrow && control.icon.name === "media-playback-start"
                Layout.preferredWidth: 24; Layout.preferredHeight: 24
                source: "media-playback-start"
                isMask: true
                color: window.textColor
                readonly property bool mirror: control.mirrored
                transform: Scale { origin.x: 12; origin.y: 12; xScale: control.mirrored ? -1 : 1 }
                Accessible.ignored: true
            }
            Label {
                objectName: "appActionLabel"
                text: control.text
                font: control.font
                color: window.textColor
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}
