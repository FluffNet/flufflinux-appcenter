// Interactive layout example. All jobs and scan results are simulated.
import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter

AppCenter.Main {
    id: main
    width: 1180; height: 800; visible: true
    title: "App Center - 50 simulated updates"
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
        const dependencies={2:"org.gnome.Platform",3:"org.gnome.Platform.Locale",
            5:"org.freedesktop.Platform.GL.nvidia-580-105-08",
            7:"com.github.unrud.VideoDownloader.Locale"}
        return Array.from({length:50}, (_,i) => { const app=apps[i%apps.length]
            const dependency=dependencies[i%10] || ""
            const id=dependency || app[0]+i
            const runtime=!!dependency || i%6===5
            const ref=(runtime ? "runtime/" : "app/")+id+"/x86_64/"+(dependency ? "49" : "stable")
            return ({key:"user:"+i,id:id,name:dependency || app[0]+(i>=6 ? " "+(Math.floor(i/6)+1) : ""),publisher:dependency ? "" : app[1],developer:dependency ? "" : app[1],
            icon:dependency ? "package-x-generic" : app[2],installation:"user",remote:"flathub",runtime:runtime,selected:true,
            oldVersion:i%7===0 ? "Revision 30602ef3e3b4" : "1."+i,newVersion:i%7===0 ? "Revision c51c1b58aab9" : i%4===0 ? "1."+i : "2."+i,downloadBytes:(i+1)*25000000,
            flatpakRef:ref,
            permissions:i%5===1 ? {state:"changed",groups:[{id:"network",title:"Network Access",icon:"network-wireless",added:["Internet access"],removed:[]}]} : {state:"unchanged",groups:[]},
            plan:[{ref:ref,commit:"preview",downloadBytes:(i+1)*25000000}]})})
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
            jobs=updates.items.filter(r=>r.selected && !r.extensionGroup).map((r,i)=>({index:i,key:r.key,name:r.name,id:r.id,icon:r.icon,developer:r.developer,installation:"user",
                action:"update",runtime:r.runtime,flatpakRef:r.flatpakRef,active:true,queued:i>0,status:"Queued…",progress:0,operations:r.plan,scanPlan:r.plan,
                hasDownload:true,downloadedSize:"0 MiB",downloadTotalSize:"125 MiB",downloadSpeed:"8 MiB/s",
                queuePosition:i+1,queueTotal:updates.items.filter(r=>r.selected && !r.extensionGroup).length}))
            busy=true; transfer.start()
        }
        function cancelJob(index) { jobs=jobs.map(j=>j.index===index ? Object.assign({},j,{active:false,cancelled:true}) : j) }
        function clearDownloadHistory() { jobs=jobs.filter(j=>j.active) }
        function clearFailedJob(index) { jobs=jobs.filter(j=>j.index!==index) }
        function clearFinishedJob(index) { jobs=jobs.filter(j=>j.index!==index || j.active) }
        function retryJob(index) { jobs=jobs.map(j=>j.index===index ? Object.assign({},j,{active:true,failed:false,queued:true}) : j);transfer.start() }
        function launchApp(app) { console.log("PREVIEW_OPEN",app.name) }
        function uninstallApp(app) {
            review={token:1,jobIndex:-1,removing:true,kind:"transaction",titleKey:"Uninstall %1?",
                messageKey:"If you proceed, %1 and its app data will be removed.",textArguments:[app.name],appId:app.id,operations:[]}
        }
        function answerReview(token,accept) {
            if(token!==review.token) return
            if(accept) installedApps=installedApps.filter(a=>a.id!==review.appId)
            review={}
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

    property int auditDirection: 1
    property bool autoAudit: false
    property int auditSteps: 0
    Timer {
        id: scrollAudit
        interval: 80; repeat: true; running: main.autoAudit
        onTriggered: {
            const view=capture.findChild(main,"updatesList")
            if(!view || view.count!==50 || view.height<=0) return
            const end=Math.max(0,view.contentHeight-view.height)
            view.contentY=Math.max(0,Math.min(end,view.contentY+main.auditDirection*180))
            if(main.auditSteps++===0) capture.grabImage(main.contentItem).save("/tmp/fifty-updates-top.png")
            if(main.auditDirection===1 && view.contentY>=end) {
                capture.grabImage(main.contentItem).save("/tmp/fifty-updates-bottom.png")
                main.auditDirection=-1
            } else if(main.auditDirection===-1 && view.contentY<=0) {
                capture.mouseWheel(view,view.width/2,view.height/2,0,-120)
                view.contentY=0
                console.log("FIFTY_PREVIEW_SCROLL_PASS",view.count,main.auditSteps)
                mock.installSelectedUpdates();main.showDownloads();navigationAudit.start()
                stop()
            }
            if(main.auditSteps>200) { console.error("FIFTY_PREVIEW_SCROLL_TIMEOUT");stop() }
        }
    }
    property int navigationAuditStep: 0
    Timer {
        id:navigationAudit;interval:600;repeat:true
        onTriggered: {
            if(main.navigationAuditStep===0) {
                const queue=capture.findChild(main,"downloadJobs")
                if(!queue || queue.count!==50) { console.error("FIFTY_QUEUE_FAIL");stop();return }
                queue.positionViewAtEnd();queue.forceLayout();queue.positionViewAtBeginning()
                capture.grabImage(main.contentItem).save("/tmp/fifty-queue-cards.png")
                console.log("FIFTY_QUEUE_PASS",queue.count)
                main.showCatalog();main.selectedCategory="Installed"
            } else {
                const installed=capture.findChild(main,"installedList")
                if(!installed || installed.count!==50) { console.error("FIFTY_INSTALLED_FAIL");stop();return }
                installed.positionViewAtEnd();installed.forceLayout();installed.positionViewAtBeginning()
                capture.grabImage(main.contentItem).save("/tmp/fifty-installed-cards.png")
                console.log("FIFTY_INSTALLED_PASS",installed.count)
                main.showDownloads()
                stop()
            }
            main.navigationAuditStep++
        }
    }
    Component.onCompleted: Qt.callLater(function() {
        main.palette.window="#202326";main.palette.windowText="#ffffff"
        main.palette.text="#ffffff";main.palette.buttonText="#ffffff"
        main.palette.base="#202326";main.palette.button="#292d30"
        main.palette.placeholderText="#adb8c2";main.palette.highlight="#820101"
        main.palette.link="#e87880"
        const apps=main.sampleRows().map(r=>Object.assign({},r,{installedRef:r.flatpakRef,installedBranch:"stable",
            installedVersion:r.oldVersion,installedSize:"125 MiB",installedOrigin:"flathub",
            installedDate:Number(r.key.split(":")[1])%3===0 ? "" : "28/11/2026 19:07",
            updatedDate:Number(r.key.split(":")[1])%4===0 ? "" : "09/12/2026 11:20",
            summary:"Preview application",description:"Simulated application for layout testing",screenshots:[],sources:[]}))
        main.catalog=apps;mock.installedApps=apps
        main.showUpdates();mock.updates={state:"ready",items:main.sampleRows()}
        if (!main.autoAudit) { mock.installSelectedUpdates();main.showDownloads() }
    })
}

