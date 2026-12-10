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
    property int cardWaits: 0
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
            if(main.step===10) {
                const view=probe.findChild(main,"updatesList")
                const card=view ? view.itemAtIndex(0) : null
                if(!card)return
                main.check(card.modelData.extensionGroup,"localized extension card")
                const title=probe.findChild(card,"updateAppName")
                main.check(title.text===qsTranslate("AppCenter","App Extensions"),"extension card title localized")
                main.check(!title.truncated,"extension card title fits")
                const button=probe.findChild(card,"viewExtensionsListButton")
                const label=probe.findChild(button,"fluffButtonLabel")
                main.check(button.text===qsTranslate("AppCenter","View extensions list"),"extension button localized")
                main.check(label.contentWidth<=label.width+1,"extension button wraps")
                main.check(card.cardContentHeight<=card.height+1,"extension card bounds")
                main.openExtensions(false);main.step=11;return
            }
            if(main.step===11) {
                const dialog=probe.findChild(main,"extensionsDialog")
                if(!dialog.opened) return
                main.check(dialog.header.text===qsTranslate("AppCenter","App Extensions"),"extension title localized")
                main.check(dialog.header.contentWidth<=dialog.header.width-dialog.header.leftPadding-dialog.header.rightPadding+1,"extension title fits")
                main.check(dialog.x>=0 && dialog.x+dialog.width<=main.width+1,"extension dialog bounds")
                const titles=probe.findChild(dialog,"permissionColumns")
                main.check(!!titles,"shared extension list loaded")
                probe.grabImage(main.contentItem).save("/tmp/appcenter-localization-smoke/"+(main.failed ? "failed-" : "passed-")+main.catalogCode+".png")
                stop();Qt.exit(main.failed ? 1 : 0);return
            }
            if(main.step===0) {
                main.check(qsTranslate("AppCenter","App Center")===main.expectedTitle,"catalog selection")
                main.check(main.rtl===main.expectedRtl,"layout direction")
                main.check(qsTranslate("CancelJobDialog","Cancel installing %1")===main.expectedCancel,"cancel title translation")
                main.check(qsTranslate("CancelJobDialog","Do you want to cancel the installation of %1?")===main.expectedQuestion,"cancel question translation")
                main.requestCancelJob(0)
            } else if(main.step===1) {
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
                dialog.reject()
                main.backend.jobs=[]
                main.backend.installedApps=[{id:"org.example.Sober",name:"Sober",developer:"VinegarHQ & Sober contributors",icon:"",installation:"system",
                    installedRef:"app/org.example.Sober/x86_64/stable",installedBranch:"stable",installedVersion:"1.8.0",installedSize:"16.93 MiB",
                    installedOrigin:"flathub",installedDate:"05/12/2026 23:53",updatedDate:"05/12/2026 23:53"}]
                main.showCatalog();main.selectedCategory="Installed"
            } else {
                const view=probe.findChild(main,"installedList")
                const card=view ? view.itemAtIndex(0) : null
                if(!card && main.cardWaits++<12) return
                main.check(!!card,"installed metadata card loaded")
                if(card && main.step===2) {
                    card.font.pixelSize=16
                    main.step++
                    return
                }
                if(card) {
                    for(const name of ["installedSourceValue","installedDateValue","installedUpdatedDateValue"]) {
                        const label=probe.findChild(card,name)
                        main.check(label.lineCount===1 && label.contentWidth<=label.width+1,"whole metadata value: "+name)
                    }
                    for(const name of ["installedVersionCaption","installedSizeCaption","installedSourceCaption","installedDateCaption","installedUpdatedDateCaption"]) {
                        const label=probe.findChild(card,name)
                        main.check(label.visible && label.width>0 && label.contentWidth>0 && label.contentWidth<=label.width+1,"metadata caption fits: "+name)
                    }
                    main.check(card.width===main.appCardWidth,"compact card width")
                    main.check(card.cardContentHeight<=card.height+1,"metadata card height")
                }
                console.warn(main.failed ? "LOCALIZATION_RESULT_FAIL" : "LOCALIZATION_PASS",main.catalogCode)
                probe.grabImage(main.contentItem).save("/tmp/appcenter-localization-smoke/"+(main.failed ? "failed-" : "passed-")+main.catalogCode+".png")
                main.extensionPreviewRows=[{name:"org.freedesktop.Platform.GL.nvidia-580-105-08",oldVersion:"30602ef3e3b4",newVersion:"c51c1b58aab9",downloadBytes:123456789},
                    {name:"org.gnome.Platform.Locale",oldVersion:"49.1",newVersion:"49.1",downloadBytes:56789}]
                main.showUpdates()
                main.backend.updates={state:"ready",groupExtensions:true,items:[],extensions:[]}
                main.step=10;return
            }
            main.step++
        }
    }
}
