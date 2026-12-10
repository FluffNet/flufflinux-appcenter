// App extensions use the same list layout as permission changes.
import QtQuick
import QtQuick.Controls
import "VersionDisplay.js" as VersionDisplay
AppPermissionsDialog {
    id: dialog
    objectName: "extensionsDialog"
    property var rows: []
    function versions(row) {
        if(row.operationAction === "uninstall") return qsTranslate("AppCenter", "Action: Remove")
        return VersionDisplay.markup(row, window.darkMode, window.surfaceColor,
            window.textColor, qsTranslate("AppCenter", "Refresh"), false)
    }
    backend: ({appPermissions:{state:"ready",groups:rows.map(row=>({title:row.name,
        icon:"package-x-generic",fullColorIcon:true,description:qsTranslate("AppCenter","Size: %1").arg(window.formatDownloadBytes(row.downloadBytes)),
        versionMarkup:dialog.versions(row),job:row.job || null,details:[]}))}})
    header: Label {
        objectName: "extensionsTitle"
        text: qsTranslate("AppCenter", "App Extensions")
        color:window.textColor;font.pixelSize:23;font.bold:true
        leftPadding:20;rightPadding:20;topPadding:20;bottomPadding:8
    }
}
