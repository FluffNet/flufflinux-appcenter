import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter
AppCenter.Main {
    id: main
    visible: true; width: 720; height: 520
    backend: mock
    catalogStats: null; catalogPreferences: null
    property string expectedTitle: ""
    property string expectedMessage: ""
    property string proofPath: ""
    property bool light: false
    palette: light ? lightColors : darkColors
    Palette { id:lightColors; window:"#fafafa";windowText:"#202326";text:"#202326";buttonText:"#202326";placeholderText:"#646464" }
    Palette { id:darkColors; window:"#202326";windowText:"#fafafa";text:"#fafafa";buttonText:"#fafafa";placeholderText:"#aaaaaa" }
    QtObject {
        id: mock
        property var jobs: [{index:0,id:"org.example.App",name:"Test",action:"update",queueBatch:7,active:true,queued:false},
            {index:1,id:"org.example.Runtime",name:"Test runtime",action:"update",flatpakRef:"runtime/org.example.Runtime/x86_64/stable",extension:true,queueBatch:7,active:true,queued:true}]
        property var updates: ({groupExtensions:true})
        property var installedApps: []
        property var review: ({})
        property bool installedLoading: false
        property bool busy: false
        property int iconRevision: 0
        function cancelDownloads(batch) {}
    }
    TestCase { id: probe; when: false }
    Component.onCompleted: { showDownloads(); start.start() }
    function fail(message) { console.error("CANCEL_LOCALE_FAIL",message);Qt.exit(2) }
    Timer { id:start;interval:200;onTriggered:{ main.requestCancelDownloads();check.start() } }
    Timer {
        id:check;interval:250
        onTriggered:{
            const dialog=probe.findChild(main,"cancelJobDialog")
            const message=probe.findChild(dialog,"cancelJobMessage")
            if(!dialog.opened || dialog.title!==main.expectedTitle || message.text!==main.expectedMessage){main.fail("translation or confirmation missing: "+dialog.title);return}
            if(message.contentWidth>message.width+1 || message.contentHeight>message.height+1){main.fail("message clipped");return}
            const page=probe.findChild(main,"navigationStack").currentItem
            const title=probe.findChild(page,"downloadsTitle")
            if(Math.abs(title.mapToItem(page,title.width/2,0).x-page.width/2)>1){main.fail("Queue title not centered");return}
            const cancel=probe.findChild(page,"cancelAllDownloadsButton")
            const point=cancel.mapToItem(page,0,0)
            if(point.x<0 || point.x+cancel.width>page.width+1){main.fail("Cancel All outside toolbar");return}
            if(main.proofPath){
                probe.grabImage(main.contentItem).save(main.proofPath)
                Qt.exit(0)
            }else Qt.exit(0)
        }
    }
    Timer { interval:5000;running:true;onTriggered:Qt.exit(3) }
}
