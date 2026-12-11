import QtQuick
import QtTest
import "../../qml" as AppCenter
AppCenter.Main {
 id:main
 catalogStats:null;catalogPreferences:null
 property int stage:0
 property int ticks:0
 property bool failed:false
 TestCase {id:probe;when:false}
 function check(ok,message){if(!ok){failed=true;console.error("EXTENSION_ONLY_FAIL",message)}}
 Timer {
  interval:100;running:true;repeat:true
  onTriggered:{
   if(++main.ticks>600){Qt.exit(9);return}
   if(main.stage===0){
    if(main.backend.installedLoading || main.backend.busy || main.catalogLoading)return
    main.showUpdates();main.backend.checkForUpdates();main.stage=1
   }else if(main.stage===1){
    if(main.extensionState.state==="checking")return
    main.check(main.updateItems.length===1 && main.isExtension(main.updateItems[0]),"runtime-only scan")
    main.check(!!main.updateExtensionCard,"runtime-only card present")
    const button=probe.findChild(main,"updateActionButton")
    main.check(button.enabled,"runtime-only Update All enabled")
    main.check(!probe.findChild(main,"selectAllUpdates").visible,"no app selection checkbox")
    main.backend.installSelectedUpdates();main.showDownloads();main.stage=2
   }else if(main.stage===2){
    if(!main.backendJobs.length || main.backendJobs.some(job=>job.active))return
    main.check(main.backendJobs.every(job=>!job.failed),"runtime-only update succeeded")
    main.check(main.downloadQueue.displayJobs.length===0,"runtime excluded from queue count")
    main.check(main.backendJobs[0].queueTotal===1 && main.backendJobs[0].queuePosition===1,"extension notification uses its own completion count")
    main.check(main.updateItems.length===0 && main.updateExtensionCard===null,"no leftover update card")
    main.check(!!main.queueExtensionCard,"informational queue history retained")
    Qt.exit(main.failed ? 4 : 0)
   }
  }
 }
}
