// Run with the real application's translator and an isolated runtime directory.
// Every app record and operation is simulated; no installation is performed.
import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter

AppCenter.Main {
    id: main
    width: 720; height: 620; visible: true
    property string catalogCode: "en"
    property string expectedTitle: "App Center"
    property string expectedCancel: "Cancel installing %1"
    property string expectedQuestion: "Do you want to cancel the installation of %1?"
    property bool expectedRtl: false
    property int step: 0
    property bool failed: false
    property int openingWaits: 0
    catalogPreferences: null
    catalogStats: null
    networkStatus: ({state:"online",ready:true})
    backend: QtObject {
        property var installedApps: []
        property bool installedLoading: false
        property string installedError: ""
        property bool catalogLoading: false
        property int iconRevision: 0
        property bool busy: false
        property var review: ({})
        property var jobs: [{index:0,id:"org.telegram.desktop",name:"Telegram Desktop - A long application name for localization checks",action:"install",active:true,queued:true}]
        property var updates: ({state:"idle",items:[]})
        function cancelJob(index) { main.failed=true }
    }
    TestCase { id: probe; when: false }
    function check(condition,message) {
        if (!condition) { failed=true;console.error("LOCALIZATION_FAIL",catalogCode,message) }
    }
    Timer {
        interval: 350; repeat: true; running: true
        onTriggered: {
            if(main.step===0) {
                main.check(qsTranslate("AppCenter","App Center")===main.expectedTitle,"catalog selection")
                main.check(main.rtl===main.expectedRtl,"layout direction")
                main.check(qsTranslate("CancelJobDialog","Cancel installing %1")===main.expectedCancel,"cancel title translation")
                main.check(qsTranslate("CancelJobDialog","Do you want to cancel the installation of %1?")===main.expectedQuestion,"cancel question translation")
                main.requestCancelJob(0)
            } else {
                const dialog=probe.findChild(main,"cancelJobDialog")
                // Font fallback can delay the first frame in an uncached script.
                // Measure after KDE's enter animation, not partway through it.
                if (!dialog.opened && main.openingWaits++<12) return
                const message=probe.findChild(dialog,"cancelJobMessage")
                main.check(dialog.opened,"dialog opened")
                main.check(message.contentWidth<=message.width+1,"question wraps")
                main.check(dialog.header.contentWidth<=dialog.header.width-dialog.header.leftPadding-dialog.header.rightPadding+1,"title wraps")
                const point={x:dialog.x,y:dialog.y}
                main.check(point.x>=-1 && point.x+dialog.width<=main.width+1,"dialog horizontal bounds")
                main.check(point.y>=-1 && point.y+dialog.height<=main.height+1,"dialog vertical bounds")
                for(const name of ["confirmCancelJobButton","rejectCancelJobButton"]) {
                    const button=probe.findChild(dialog,name)
                    const label=probe.findChild(button,"fluffButtonLabel")
                    main.check(button.visible && label.contentWidth<=label.width+1,"button fits: "+name)
                }
                main.check(message.text.indexOf("Telegram Desktop")>=0,"app name preserved")
                console.warn(main.failed ? "LOCALIZATION_RESULT_FAIL" : "LOCALIZATION_PASS",main.catalogCode)
                probe.grabImage(main.contentItem).save("/tmp/appcenter-localization-smoke/"+(main.failed ? "failed-" : "passed-")+main.catalogCode+".png")
                stop();Qt.exit(main.failed ? 1 : 0)
            }
            main.step++
        }
    }
}
