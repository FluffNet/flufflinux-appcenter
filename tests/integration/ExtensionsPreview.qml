// Six apps followed by three independent extension updates. All operations are simulated.
import QtQuick
import QtTest
import "../../qml" as AppCenter
AppCenter.Main {
    id: preview
    width:1180;height:800;visible:true
    title:"App Center - six simulated apps"
    catalogPreferences:null;catalogStats:null
    networkStatus:({state:"online",ready:true})
    property int batch:0
    property var templates: makeRows()
    catalog: templates.filter(row=>!row.runtime)
    backend: mock
    extensionProgressOverride: {
        const jobs=mock.jobs.filter(job=>job.extension)
        if(!jobs.length)return null
        const live=jobs.find(job=>job.active && !job.queued)
        const total=jobs.length
        const complete=jobs.filter(job=>!job.active && !job.cancelled).length
        const active=jobs.some(job=>job.active)
        const fraction=active ? Math.min(0.99,jobs.reduce((sum,job)=>sum+job.receivedBytes,0)/(total*125*1048576)) : 1
        return {queueBatch:batch,completed:complete,total:total,queueTotal:0,active:active,queued:active && !jobs.some(job=>!job.queued),started:jobs.some(job=>!job.queued),
            progress:fraction,progressPercent:Math.floor(fraction*100),operations:[{}],phase:live ? live.phase : "download",
            hasDownload:true,downloadComplete:active && jobs.filter(job=>job.active).every(job=>job.downloadComplete),
            progressIndeterminate:!!live && live.phase==="install",
            downloadedSize:formatDownloadBytes(jobs.reduce((sum,job)=>sum+job.receivedBytes,0)),
            downloadTotalSize:formatDownloadBytes(total*125*1048576),downloadSpeed:"8.00 MiB/s"}
    }
    function makeRows() {
        const names=[["Firefox","Mozilla","org.mozilla.firefox","firefox"],["Blender","Blender Foundation","org.blender.Blender","blender"],
            ["OBS Studio","OBS Project","com.obsproject.Studio","com.obsproject.Studio"],["VLC","VideoLAN","org.videolan.VLC","vlc"],
            ["PrusaSlicer","Prusa Research a.s.","com.prusa3d.PrusaSlicer","com.prusa3d.PrusaSlicer"],["Telegram","Telegram FZ-LLC","org.telegram.desktop","telegram"]]
        const rows=names.map((a,i)=>({id:a[2],name:a[0],developer:a[1],publisher:a[1],icon:a[3],runtime:false,
            flatpakRef:"app/"+a[2]+"/x86_64/stable",installation:"user",remote:"flathub",key:"user:"+a[2],
            oldVersion:"1."+i,newVersion:"2."+i,oldCommit:"old",commit:"new",selected:true,downloadBytes:125*1048576,
            plan:[{ref:"app/"+a[2]+"/x86_64/stable",commit:"new",downloadBytes:125*1048576}],
            permissions:i===1 ? {state:"changed",groups:[{title:"Network",icon:"network-wireless",description:"",added:["Network access"],removed:[]}]} : {state:"unchanged"}}))
        for(const id of ["org.gnome.Platform","org.gnome.Platform.Locale","org.freedesktop.Platform.GL.nvidia-580-105-08"])
            rows.push({id:id,name:id,icon:"package-x-generic",runtime:true,flatpakRef:"runtime/"+id+"/x86_64/stable",installation:"user",remote:"flathub",key:"user:"+id,
                oldVersion:"49.1",newVersion:"49.2",oldCommit:"old",commit:"new",selected:true,downloadBytes:125*1048576,
                plan:[{ref:"runtime/"+id+"/x86_64/stable",commit:"new",downloadBytes:125*1048576}],permissions:{state:"unchanged"}})
        return rows
    }
    function reset() {
        if(mock.busy)return
        mock.jobs=[]
        mock.updates={state:"ready",groupExtensions:true,items:templates.map(row=>Object.assign({},row)),extensions:templates.filter(row=>row.runtime)}
        showUpdates()
    }
    QtObject {
        id:mock
        property var jobs:[]
        property var updates:({state:"idle",items:[]})
        property var review:({})
        property bool busy:false
        property bool installedLoading:false
        property bool catalogLoading:false
        property bool sourcesBusy:false
        property string installedError:""
        property int iconRevision:0
        property var installSizes:({})
        property var installedApps:preview.templates.filter(row=>!row.runtime).map(row=>Object.assign({},row,{installedRef:row.flatpakRef,installedBranch:"stable"}))
        function requestInstallInfo(app) {}
        function discardUpdateCheck() {}
        function checkForUpdates(){preview.reset()}
        function selectUpdate(key,selected){
            const items=updates.items.map(row=>row.key===key && !row.runtime ? Object.assign({},row,{selected:selected}) : row)
            const all=items.filter(row=>!row.runtime).every(row=>row.selected)
            const next=items.map(row=>row.runtime ? Object.assign({},row,{selected:all}) : row)
            updates=Object.assign({},updates,{items:next,extensions:next.filter(row=>row.runtime)})
        }
        function selectAllUpdates(selected){
            const next=updates.items.map(row=>Object.assign({},row,{selected:selected}))
            updates=Object.assign({},updates,{items:next,extensions:next.filter(row=>row.runtime)})
        }
        function installSelectedUpdates(){
            if(busy)return
            preview.batch++
            const rows=updates.items.filter(row=>row.selected)
            const apps=rows.filter(row=>!row.runtime).length
            jobs=rows.map((row,index)=>Object.assign({},row,{index:index,action:"update",active:true,queued:index>0,extension:row.runtime,
                queueBatch:preview.batch,queuePosition:row.runtime ? 0 : index+1,queueTotal:row.runtime ? 0 : apps,
                status:"Pending…",progress:0,receivedBytes:0,downloadedSize:"0 MiB",downloadTotalSize:"125.00 MiB",downloadSpeed:"8.00 MiB/s",hasDownload:true,
                phase:"download",operations:row.plan,scanPlan:row.plan}))
            busy=jobs.length>0;transfer.start()
        }
        function cancelJob(index){jobs=jobs.map(job=>job.index===index ? Object.assign({},job,{active:false,cancelled:true}) : job)}
        function cancelExtensionUpdates(batch){jobs=jobs.map(job=>job.extension && job.queueBatch===batch && job.active ? Object.assign({},job,{active:false,cancelled:true}) : job)}
        function clearDownloadHistory(){jobs=jobs.filter(job=>job.active)}
        function clearFinishedJob(index){jobs=jobs.filter(job=>job.index!==index || job.active)}
        function launchApp(app) {}
    }
    Timer {
        id:transfer;interval:250;repeat:true
        onTriggered:{
            const jobs=mock.jobs.map(job=>Object.assign({},job))
            const job=jobs.find(job=>job.active)
            if(!job){stop();mock.busy=false;return}
            job.queued=false;job.progress=Math.min(1,job.progress+(job.extension ? 0.1 : 0.25))
            job.receivedBytes=Math.min(125*1048576,Math.floor(job.progress/0.8*125*1048576))
            job.downloadedSize=preview.formatDownloadBytes(job.receivedBytes)
            job.downloadComplete=job.progress>=0.8;job.phase=job.downloadComplete ? "install" : "download"
            if(job.progress>=1){
                job.active=false
                mock.updates=Object.assign({},mock.updates,{items:mock.updates.items.filter(row=>row.key!==job.key)})
            }
            mock.jobs=jobs
        }
    }
    Component.onCompleted:Qt.callLater(reset)
}
