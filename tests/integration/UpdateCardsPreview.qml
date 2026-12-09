// Interactive layout example. All jobs and scan results are simulated.
import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter

AppCenter.Main {
    id: main
    width: 1180; height: 800; visible: true
    title: "App Center - update layout preview"
    catalogPreferences: null
    catalogStats: null
    networkStatus: ({state:"online",ready:true})
    backend: mock
    TestCase { id: capture; when: false }
    Timer {
        interval: 5000; running: true
        onTriggered: capture.grabImage(main.contentItem).save("/tmp/appcenter-update-cards-preview.png")
    }
    function sampleRows() {
        const apps = [["Firefox","Mozilla","firefox"],["Blender","Blender Foundation","blender"],
            ["OBS Studio","OBS Project","com.obsproject.Studio"],["VLC","VideoLAN","vlc"],
            ["PrusaSlicer","Prusa Research a.s.","com.prusa3d.PrusaSlicer"],
            ["KDE Application Platform","","package-x-generic"]]
        return apps.map((app,i) => ({key:"user:"+i,id:app[0],name:app[0],publisher:app[1],developer:app[1],
            icon:app[2],installation:"user",remote:"flathub",runtime:i===5,selected:true,
            oldVersion:"1.0",newVersion:"2.0",downloadBytes:(i+1)*25000000,
            flatpakRef:(i===5 ? "runtime/" : "app/")+app[0]+"/x86_64/stable",
            permissions:i===1 ? {state:"changed",groups:[{id:"network",title:"Network Access",icon:"network-wireless",added:["Internet access"],removed:[]}]} : {state:"unchanged",groups:[]},
            plan:[{ref:app[0],commit:"preview",downloadBytes:(i+1)*25000000}]}))
    }
    QtObject {
        id: mock
        property var catalog: []
        property bool catalogLoading: false
        property var installedApps: []
        property bool installedLoading: false
        property string installedError: ""
        property int iconRevision: 0
        property var jobs: []
        property var review: ({})
        property bool busy: false
        property var updates: ({state:"idle",items:[]})
        function requestInstallInfo(app) {}
        function checkForUpdates() { busy=true; updates={state:"checking",items:[],progress:0}; scan.start() }
        function cancelUpdateCheck() { scan.stop();busy=false;updates={state:"cancelled",items:[]} }
        function discardUpdateCheck() { if (jobs.some(j=>j.active)) return; cancelUpdateCheck();updates={state:"idle",items:[]} }
        function selectUpdate(key,selected) { updates=Object.assign({},updates,{items:updates.items.map(r=>r.key===key?Object.assign({},r,{selected}):r)}) }
        function selectAllUpdates(selected) { updates=Object.assign({},updates,{items:updates.items.map(r=>Object.assign({},r,{selected}))}) }
        function installSelectedUpdates() {
            jobs=updates.items.filter(r=>r.selected).map((r,i)=>({key:r.key,name:r.name,id:r.id,icon:r.icon,
                action:"update",active:true,queued:i>0,status:"Queued…",progress:0,operations:r.plan,scanPlan:r.plan,
                hasDownload:true,downloadedSize:"0 MiB",downloadTotalSize:"125 MiB",downloadSpeed:"8 MiB/s",
                queuePosition:i+1,queueTotal:updates.items.filter(r=>r.selected).length}))
            busy=true; transfer.start()
        }
    }
    Timer {
        id: scan; interval:100; repeat:true
        onTriggered: {
            const p=Number(mock.updates.progress||0)+10
            if (p>=100) { stop();mock.busy=false;mock.updates={state:"ready",items:main.sampleRows()} }
            else mock.updates={state:"checking",items:[],progress:p,target:"flathub",phase:"source"}
        }
    }
    Timer {
        id: transfer; interval:500; repeat:true
        onTriggered: {
            const next=mock.jobs.map(j=>Object.assign({},j))
            const i=next.findIndex(j=>j.active)
            if(i<0) { stop();mock.busy=false;return }
            const j=next[i];j.queued=false;j.status="Installing…";j.progress=Math.min(1,j.progress+0.01)
            j.downloadedSize=Math.floor(j.progress/0.8*125)+" MiB"
            j.downloadComplete=j.progress>=0.8;j.phase=j.downloadComplete ? "install" : "download"
            if(j.progress>=1) { j.active=false;j.status="Done";mock.updates=Object.assign({},mock.updates,{items:mock.updates.items.filter(r=>r.key!==j.key)}) }
            mock.jobs=next
        }
    }
    Timer { interval: 2500; running: true; onTriggered: mock.installSelectedUpdates() }
    Component.onCompleted: Qt.callLater(function() { main.showUpdates();mock.updates={state:"ready",items:main.sampleRows()} })
}
