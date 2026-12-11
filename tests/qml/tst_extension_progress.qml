import QtQuick
import QtTest
import "../../qml" as AppCenter
TestCase {
    name:"ExtensionProgress"
    when:main.visible
    property var window:main
    AppCenter.Main {id:main;backend:mock;visible:true}
    QtObject {
        id:mock
        property var jobs:[]
        property var updates:({})
        property var installedApps:[]
        property var review:({})
        property bool installedLoading:false
        property bool catalogLoading:false
        property bool busy:false
        property string installedError:""
        property int iconRevision:0
        property int cancelledBatch:0
        function cancelExtensionUpdates(batch){cancelledBatch=batch;main.extensionProgressOverride=Object.assign({},main.extensionProgressOverride,{active:false})}
    }
    Component {id:component;AppCenter.ExtensionProgress {width:256}}
    function init(){failOnWarning(/(Binding loop|TypeError|ReferenceError|Cannot assign)/);mock.cancelledBatch=0
        main.extensionProgressOverride={queueBatch:7,active:true,queued:false,completed:0,total:3,queueTotal:0,progress:0.25,
            operations:[{}],hasDownload:true,downloadedSize:"100 MiB",downloadTotalSize:"375 MiB",downloadSpeed:"8 MiB/s"}}
    function cleanup(){const dialog=findChild(main,"cancelJobDialog");dialog.close();tryCompare(dialog,"visible",false);main.extensionProgressOverride=null}
    function test_progress_and_queued_states(){
        const item=createTemporaryObject(component,main.contentItem)
        waitForPolish(item)
        compare(findChild(item,"extensionCompletedCount").text,"0/3")
        compare(findChild(item,"overallInstallProgress").value,0.25)
        verify(findChild(item,"cancelExtensionUpdatesButton").visible)
        verify(!findChild(item,"queuePositionLabel").visible)
        main.extensionProgressOverride=Object.assign({},main.extensionProgressOverride,{queued:true})
        verify(findChild(item,"extensionCompletedCount").text.indexOf("Pending…")===0)
        verify(!findChild(item,"extensionInstallProgress").visible)
        verify(!findChild(item,"cancelExtensionUpdatesButton").visible)
        main.extensionProgressOverride=Object.assign({},main.extensionProgressOverride,{started:true})
        verify(findChild(item,"cancelExtensionUpdatesButton").visible,"Cancel stays available between extension transactions once started")
    }
    function test_confirmation_and_rejection(){
        const dialog=findChild(main,"cancelJobDialog")
        main.requestCancelExtensions(7);tryCompare(dialog,"opened",true)
        verify(dialog.title.indexOf("App Extensions")>=0)
        mouseClick(findChild(dialog,"rejectCancelJobButton"));compare(mock.cancelledBatch,0)
        main.requestCancelExtensions(7);tryCompare(dialog,"opened",true)
        mouseClick(findChild(dialog,"confirmCancelJobButton"));compare(mock.cancelledBatch,7)
    }
    function test_no_confirmation_before_extension_start(){
        main.extensionProgressOverride=Object.assign({},main.extensionProgressOverride,{queued:true,started:false})
        main.requestCancelExtensions(7)
        verify(!findChild(main,"cancelJobDialog").visible)
    }
    function test_old_confirmation_cannot_cancel_a_new_batch(){
        const dialog=findChild(main,"cancelJobDialog")
        main.requestCancelExtensions(7);tryCompare(dialog,"opened",true)
        main.extensionProgressOverride=Object.assign({},main.extensionProgressOverride,{queueBatch:8})
        tryCompare(dialog,"visible",false);compare(mock.cancelledBatch,0)
    }
}
