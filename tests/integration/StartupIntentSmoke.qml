import QtQuick
import QtTest
import "../../qml" as AppCenter
AppCenter.Main {
    id:main
    visible:true
    catalogStats:null;catalogPreferences:null
    property var testApp:({})
    property string scenario:"install"
    property bool accepted:false
    property int ticks:0
    function fail(text){console.error("STARTUP_INTENT_FAIL",scenario,text);Qt.exit(2)}
    Component.onCompleted:{
        if(scenario==="check"){
            backend.checkForUpdates()
            if(backend.updateStatus.state!=="checking" || backend.updateStatus.waitingStartup!==true){fail("Check must immediately enter its loading state");return}
            if(backend.jobs.length){fail("An update check is not an install queue entry");return}
            showUpdates()
        }else{
            backend.installApp(testApp);backend.installApp(testApp)
            const job=backend.jobs.find(job=>job.id===testApp.id)
            if(!job || !job.waitingStartup || !job.queued || backend.jobs.length!==1){fail("Install click must create one loading queue entry before inventory is ready");return}
            if(scenario==="cancel")backend.cancelJob(job.index)
            showDownloads()
        }
        accepted=true;console.log("STARTUP_INTENT_ACCEPTED",scenario)
    }
    Timer {
        interval:50;running:true;repeat:true
        onTriggered:{
            if(++main.ticks>800){main.fail("timeout");return}
            if(!main.accepted || main.installedLoading || main.catalogLoading || main.backend.busy)return
            if(main.scenario==="check"){
                if(main.backend.updateStatus.state!=="ready")return
                if(!main.updateItems.some(app=>app.id===main.testApp.id)){main.fail("Deferred scan did not finish");return}
            }else{
                const installed=main.installedApps.some(app=>app.id===main.testApp.id)
                const job=main.backendJobs.find(job=>job.id===main.testApp.id)
                if(main.scenario==="cancel"){
                    if(installed || main.backendJobs.some(job=>job.active)){main.fail("Cancelled startup request ran later");return}
                }else{
                    if(!installed || !job || job.active || job.failed){main.fail("Queued install did not finish");return}
                    if(main.scenario==="already" && (job.operations || []).length){main.fail("Already-installed app was reinstalled");return}
                }
            }
            console.log("STARTUP_INTENT_PASS",main.scenario);Qt.exit(0)
        }
    }
}
