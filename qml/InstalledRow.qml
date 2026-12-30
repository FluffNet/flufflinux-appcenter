import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id: row
    focusPolicy: Qt.TabFocus
    PointerFocusHandler {}
    required property var app
    readonly property var job: typeof window.jobForApp === "function" ? window.jobForApp(app) : null
    readonly property bool removing: !!job && job.action === "uninstall" && job.active === true
    readonly property bool awaitingRemovalConfirmation: removing && job.removalConfirmed !== true
    readonly property bool removalPending: removing && job.removalConfirmed === true && job.queued === true
    readonly property bool removalFailed: !!job && job.action === "uninstall" && job.failed === true
    readonly property real cardContentHeight: Math.max(108, contentItem.implicitHeight + topPadding + bottomPadding)
    // Recreated delegates can still have zero-width columns before the next
    // render pass. Resolve the layout before publishing a shared height.
    function settleLayout() {
        contentItem.ensurePolished()
        metadataGrid.ensurePolished()
        contentItem.ensurePolished()
    }
    height: window.installedCardHeight
    padding: 16
    topPadding: 12
    bottomPadding: 12
    hoverEnabled: true
    // Use the same scalable glyph rendering as text inputs and other labels.
    component MetadataLabel: Label { renderType: Text.QtRendering; Layout.minimumWidth: 0; wrapMode: Text.Wrap }
    // Measure the unbroken value independently so wrapping cannot change the
    // grid's column decision and trigger a layout loop.
    component PartsValue: MetadataLabel {
        id: valueLabel
        property var parts: []
        readonly property real naturalWidth: valueMeasure.advanceWidth
        readonly property real widestPart: Math.max(firstMeasure.advanceWidth, secondMeasure.advanceWidth)
        TextMetrics { id: valueMeasure; font: valueLabel.font; text: valueLabel.parts.join(" ") }
        TextMetrics { id: firstMeasure; font: valueLabel.font; text: valueLabel.parts[0] || "" }
        TextMetrics { id: secondMeasure; font: valueLabel.font; text: valueLabel.parts[1] || "" }
        text: parts.join(naturalWidth > width + 0.5 ? "\n" : " ")
        textFormat: Text.PlainText
        color: window.textColor
        font.weight: Font.Bold
    }
    function dateParts(timestamp, display) {
        const date = new Date(timestamp || "")
        if (!isNaN(date.getTime())) {
            const locale = Qt.locale()
            return [Qt.formatDate(date, locale.dateFormat(Locale.ShortFormat)),
                    Qt.formatTime(date, locale.timeFormat(Locale.ShortFormat))]
        }
        // Older cached rows may contain only the formatted display value.
        const match = String(display || "").match(/^(\S+)\s+(.+)$/)
        return match ? [match[1], match[2]] : [String(display || "")]
    }
    Accessible.name: app.name + ", " + app.installedSize
    background: Rectangle {
        radius: window.cornerRadius
        color: row.hovered ? window.cardHoverColor : window.surfaceColor
        border.color: row.visualFocus ? window.accentColor : window.borderColor
        border.width: row.visualFocus ? 2 : 1
    }
    contentItem: ColumnLayout {
        spacing: 6
        RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: false
        spacing: 10
        AppIcon {
            Layout.preferredWidth: 40; Layout.preferredHeight: 40
            sourceSize: Qt.size(48, 48)
            icon: app.icon || ""
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5
            Label {
                Layout.fillWidth: true
                text: app.name; color: window.textColor
                font.pixelSize: 16; font.weight: Font.DemiBold
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14
                wrapMode: Text.Wrap; maximumLineCount: 2
                Layout.minimumWidth: 0
                elide: Text.ElideRight
            }
            AppPublisher { objectName: "installedAppPublisher"; app: row.app; Layout.fillWidth: true }
        }
        }
            GridLayout {
                id: metadataGrid
                objectName: "installedMetadataGrid"
                Layout.fillWidth: true
                Layout.fillHeight: false
                readonly property real captionWidth: Math.ceil(Math.max.apply(null,
                    [versionCaption,sizeCaption,sourceCaption]
                        .concat(row.app.installedDate ? [installedCaption] : [], row.app.updatedDate ? [updatedCaption] : [])
                        .map(label=>label.implicitWidth)))
                readonly property real valueWidth: Math.ceil(Math.max.apply(null,
                    [versionValue,sizeValue,sourceValue]
                        .concat(row.app.installedDate ? [installedValue] : [], row.app.updatedDate ? [updatedValue] : [])
                        .map(label=>label.widestPart !== undefined ? label.widestPart : label.implicitWidth)))
                readonly property bool stacked: captionWidth+columnSpacing+valueWidth+2>row.availableWidth
                columns: stacked ? 1 : 2
                columnSpacing: 8
                rowSpacing: stacked ? 1 : 2
                component Caption: MetadataLabel {
                    Layout.fillWidth: metadataGrid.stacked
                    Layout.minimumWidth: metadataGrid.stacked ? 0 : metadataGrid.captionWidth
                    Layout.preferredWidth: metadataGrid.stacked ? implicitWidth : metadataGrid.captionWidth
                    Layout.maximumWidth: metadataGrid.stacked ? Infinity : metadataGrid.captionWidth
                    color: window.mutedTextColor
                }
                Caption { id: versionCaption; objectName: "installedVersionCaption"; text: qsTr("Version:") }
                MetadataLabel {
                    id: versionValue
                    objectName: "installedVersionValue"
                    Layout.fillWidth: true
                    text: app.installedVersion || qsTr("Unavailable")
                    color: window.textColor
                    font.weight: Font.Bold
                }
                Caption { id: sizeCaption; objectName: "installedSizeCaption"; text: qsTr("Size:") }
                MetadataLabel {
                    id: sizeValue
                    objectName: "installedSizeValue"
                    Layout.fillWidth: true
                    text: app.installedSize || qsTr("Unavailable")
                    color: window.textColor
                    font.weight: Font.Bold
                }
                Caption { id: sourceCaption; objectName: "installedSourceCaption"; text: qsTr("Source:") }
                PartsValue {
                    id: sourceValue
                    objectName: "installedSourceValue"
                    Layout.fillWidth: true
                    parts: app.installedOrigin
                        ? [app.installedOrigin, "(" + (app.installation === "user" ? qsTr("User") : qsTr("System")) + ")"]
                        : [qsTr("Unavailable")]
                }
                Caption {
                    id: installedCaption
                    objectName: "installedDateCaption"
                    visible: !!app.installedDate
                    text: qsTr("Installed on:"); color: window.mutedTextColor
                }
                PartsValue {
                    id: installedValue
                    objectName: "installedDateValue"
                    visible: !!app.installedDate
                    Layout.fillWidth: true
                    parts: row.dateParts(app.installedAt, app.installedDate)
                    color: window.textColor; font.weight: Font.Bold
                }
                Caption {
                    id: updatedCaption
                    objectName: "installedUpdatedDateCaption"
                    visible: !!app.updatedDate
                    text: qsTr("Last updated:"); color: window.mutedTextColor
                }
                PartsValue {
                    id: updatedValue
                    objectName: "installedUpdatedDateValue"
                    visible: !!app.updatedDate
                    Layout.fillWidth: true; parts: row.dateParts(app.updatedAt, app.updatedDate)
                    color: window.textColor; font.weight: Font.Bold
                }
            }
            Label {
                objectName: "installedRemovalStatus"
                Layout.fillWidth: true
                visible: row.removing || row.removalFailed
                text: row.awaitingRemovalConfirmation ? qsTr("Waiting for confirmation")
                      : row.removalPending ? qsTr("Pending…")
                      : row.removing && !row.removalFailed ? qsTr("Uninstalling…")
                      : row.job ? window.jobStatus(row.job) + (row.job.error ? "\n" + row.job.error : "") : ""
                textFormat: Text.PlainText; wrapMode: Text.Wrap
                color: row.removalFailed ? window.accentTextColor : window.mutedTextColor
            }
            FluffProgressBar {
                objectName: "installedRemovalProgress"
                Layout.fillWidth: true
                visible: row.removing && !row.awaitingRemovalConfirmation && !row.removalPending
                value: row.job ? row.job.progress : 0
                indeterminate: row.removing
                palette.highlight: window.accentColor
            }
        Item { Layout.fillHeight: true; Layout.minimumHeight: 0; implicitHeight: 0 }
        FluffToolButton {
            objectName: "uninstallButton"
            enabled: !!window.backend && !window.backend.sourcesBusy && !(row.job && row.job.active)
            Layout.preferredWidth: 44; Layout.preferredHeight: 44
            Layout.alignment: Qt.AlignRight
            Accessible.name: qsTr("Uninstall %1").arg(app.name)
            onClicked: window.uninstallApp(app)
            // Explicit image keeps the trash red in both Breeze palettes.
            contentItem: Image {
                source: "trash-red.svg"
                sourceSize: Qt.size(24, 24)
                fillMode: Image.PreserveAspectFit
            }
            background: FluffButtonBackground {
                idleColor: Qt.tint(row.background.color,Qt.rgba(window.textColor.r,window.textColor.g,window.textColor.b,0.012))
                activeColor: Qt.tint(row.background.color,Qt.rgba(window.textColor.r,window.textColor.g,window.textColor.b,0.05))
                // The ordinary card border disappears against the row's
                // hover tint. Keep this nested action distinct in both themes
                // without using the red keyboard-focus outline for hover.
                idleBorderColor: Qt.tint(row.background.color,
                    Qt.rgba(window.textColor.r, window.textColor.g, window.textColor.b, 0.16))
            }
        }
    }
}
