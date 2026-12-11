// Real backend and Flatpak workers, restricted to the caller's private installation.
import QtQuick
import QtTest
import "../../qml" as AppCenter
AppCenter.Main {
 id: main
 width:1180;height:800
 catalogStats:null;catalogPreferences:null
 property int stage:0
 property int ticks:0
 property bool failed:false
 property int appCount:30
 TestCase {id:probe;when:false}
 function check(ok,message){if(!ok){failed=true;console.error("EXTENSION_QUEUE_FAIL",message)}}
 Timer {
  interval:100;running:true;repeat:true
  onTriggered:{
   if(++main.ticks>2400){Qt.exit(9);return}
   if(main.stage===0){
    if(main.backend.installedLoading || main.backend.busy || main.catalogLoading)return
    main.showUpdates();main.backend.checkForUpdates();main.stage=1
   }else if(main.stage===1){
    if(main.extensionState.state==="checking")return
    if(main.extensionState.state!=="ready"){main.check(false,JSON.stringify(main.extensionState));Qt.exit(2);return}
    main.check(main.updateItems.filter(row=>!main.isExtension(row)).length===main.appCount,"scanned app count")
    main.check(main.updateExtensions.length===4,"all four extension updates included")
    main.backend.selectAllUpdates(false)
    const app=main.updateItems.find(row=>!main.isExtension(row))
    main.backend.selectUpdate(app.key,true);main.stage=2
   }else if(main.stage===2){
    if(main.updateItems.filter(row=>row.selected && !main.isExtension(row)).length!==1)return
    main.check(main.updateExtensions.length===1,"individual app selects only its runtime")
    main.backend.selectAllUpdates(true);main.stage=3
   }else if(main.stage===3){
    if(main.updateExtensions.length!==4)return
    main.backend.installSelectedUpdates();main.showDownloads();main.stage=4
   }else if(main.stage===4){
    if(!main.backendJobs.length)return
    main.check(main.downloadQueue.displayJobs.length===main.appCount,"extensions excluded from visible jobs")
    main.check(!!main.extensionProgress && main.extensionProgress.total===4,"extension denominator includes all four runtimes")
    main.check(main.downloadQueue.batchJobs.every(job=>!main.isExtension(job)),"global progress excludes extension jobs")
    main.check(main.downloadQueue.activeCount===main.backendJobs.filter(job=>job.active && !main.isExtension(job)).length,"global active count includes apps only")
    const view=probe.findChild(main,"downloadJobs")
    if(view) view.contentY=(main.ticks%10<5) ? 0 : Math.max(0,view.contentHeight-view.height)
    if(main.backendJobs.some(job=>job.failed)){main.check(false,JSON.stringify(main.backendJobs.filter(job=>job.failed)));Qt.exit(3);return}
    if(main.backendJobs.some(job=>job.active))return
    main.check(main.backendJobs.filter(job=>job.extension).length===1,"only independent runtime got an internal job")
    main.check(main.backendJobs.filter(job=>!job.extension).every(job=>job.queueTotal===main.appCount),"visible queue denominator")
    main.check(main.extensionProgress.completed===4,"all four extensions completed")
    main.check(main.updateItems.length===0,"completed update rows removed")
    main.check(main.updateExtensionCard===null,"no leftover informational update card")
    main.check(!!main.queueExtensionCard,"queue retains extension history")
    if(view)view.positionViewAtEnd()
    main.stage=5
   }else if(main.stage===5){
    const view=probe.findChild(main,"downloadJobs")
    const card=view.itemAtIndex(view.count-1)
    if(!card)return
    main.check(card.modelData.extensionGroup,"last card informational")
    main.check(!probe.findChild(card,"cancelDownloadButton").visible,"no extension cancel")
    main.check(!probe.findChild(card,"downloadJobProgress").visible,"no extension progress")
    main.check(probe.findChild(card,"downloadJobStatus").text==="","no extension queue number")
    probe.grabImage(main.contentItem).save("/tmp/extensions-real-queue-"+(main.failed ? "failed" : "passed")+".png")
    Qt.exit(main.failed ? 4 : 0)
   }
  }
 }
}
