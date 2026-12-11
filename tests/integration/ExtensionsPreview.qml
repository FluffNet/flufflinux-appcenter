// Uses real App Center navigation, Updates cards, Queue cards and permission-list layout.
// All backend data is simulated; no real operations run.
import QtQuick
import QtTest
FiftyUpdatesPreview {
    id: preview
    property var allExtensions: []
    TestCase { id: capture; when:false }
    Timer {
        interval:600;running:true
        onTriggered:{
            const rows=preview.sampleRows().slice(0,12)
            preview.allExtensions=rows.filter(row=>row.runtime)
            preview.extensionPreviewRows=preview.allExtensions
            const sharedPlan=preview.extensionPreviewRows.reduce((ops,row)=>ops.concat(row.plan || []),[])
            const apps=rows.filter(row=>!row.runtime).map((row,index)=>Object.assign({},row,{
                plan:(row.plan || []).concat(preview.allExtensions[0].plan, preview.allExtensions[index % preview.allExtensions.length].plan)
            }))
            const group=Object.assign({},preview.extensionPreviewRows[0],{
                key:"user:extensions-preview",id:"org.example.ExtensionsPreview",name:preview.rtl ? "תוספי יישומים" : "App Extensions",
                developer:"",publisher:"",icon:"package-x-generic",oldVersion:"",newVersion:"",extensionGroup:true,
                flatpakRef:"runtime/org.example.ExtensionsPreview/x86_64/stable",
                downloadBytes:preview.extensionPreviewRows.reduce((sum,row)=>sum+row.downloadBytes,0),
                selected:false, plan:sharedPlan, permissions:{state:"unchanged"}
            })
            preview.extensionPreviewCard=Object.assign({},group,{index:-1000001,active:false,operations:[],downloadBytes:group.downloadBytes})
            preview.backend.jobs=[];preview.backend.busy=false
            preview.showUpdates()
            preview.backend.updates={state:"ready",items:apps.concat([group])}
        }
    }
    Timer {
        interval:100;running:true;repeat:true
        onTriggered:{
            const items=preview.backend.updates.items || []
            if(items.length && items.every(row=>row.extensionGroup) && preview.backend.jobs.length && !preview.backend.jobs.some(job=>job.active || job.failed)) {
                preview.extensionPreviewCard=null;preview.extensionPreviewRows=[]
                preview.backend.updates=Object.assign({},preview.backend.updates,{items:[]})
                return
            }
            const selected=items.filter(row=>!row.extensionGroup && row.selected)
            const needed=new Set(selected.reduce((ops,row)=>ops.concat(row.plan || []),[]).map(op=>op.ref))
            const extensions=preview.allExtensions.filter(row=>(row.plan || []).some(op=>needed.has(op.ref)))
            const bytes=extensions.reduce((sum,row)=>sum+row.downloadBytes,0)
            if(items.some(row=>row.extensionGroup && (row.selected || row.downloadBytes!==bytes))) {
                preview.extensionPreviewRows=extensions
                preview.extensionPreviewCard=Object.assign({},preview.extensionPreviewCard,{downloadBytes:bytes})
                preview.backend.updates=Object.assign({},preview.backend.updates,{items:items.map(row=>row.extensionGroup ? Object.assign({},row,{selected:false,downloadBytes:bytes}) : row)})
            }

        }
    }
    Timer {interval:1800;running:true;onTriggered:capture.grabImage(preview.contentItem).save("/tmp/extensions-real-updates.png")}
    Timer {interval:3000;running:true;onTriggered:capture.grabImage(preview.contentItem).save("/tmp/extensions-real-details.png")}
}
