import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter
TestCase {
    name:"StartupQueue"
    when:main.visible
    property var app: ({id:"org.example.Startup",name:"Startup test",remote:"fixture",sourceUrl:"file:///tmp/fixture",flatpakRef:"app/org.example.Startup/x86_64/stable",sources:[],screenshots:[]})
    QtObject {
        id:mock
        property var jobs:[]
        property var updates:({state:"idle"})
        property var installedApps:[]
        property var review:({})
        property var installSizes:({})
        property bool installedLoading:true
        property bool sourcesBusy:true
        property bool busy:true
        property int iconRevision:0
        property string installedError:""
        property string requested:""
        function requestInstallInfo(app){}
        function installApp(app){requested="install";jobs=[Object.assign({},app,{index:0,action:"install",active:true,queued:true,waitingStartup:true,operations:[]})]}
        function checkForUpdates(){requested="check";updates={state:"checking",waitingStartup:true,progress:0}}
        function cancelUpdateCheck(){requested="cancel-check";updates={state:"cancelled"}}
        function discardUpdateCheck(){}
    }
    AppCenter.Main {id:main;backend:mock;visible:true;catalog:[app]}
    function init(){failOnWarning(/(Binding loop|TypeError|ReferenceError|Cannot assign)/);mock.jobs=[];mock.updates={state:"idle"};mock.requested="";main.showCatalog();tryCompare(findChild(main,"navigationStack"),"busy",false)}
    function test_install_click_loads_in_queue_then_becomes_pending(){
        main.openApp(app);const stack=findChild(main,"navigationStack");tryCompare(stack,"busy",false)
        const install=findChild(stack.currentItem,"installAppButton")
        verify(install.enabled);mouseClick(install);compare(mock.requested,"install")
        verify(findChild(stack.currentItem,"startupJobLoadingText").visible)
        verify(!findChild(stack.currentItem,"appJobStatus").visible)
        main.showDownloads();tryCompare(stack,"busy",false)
        verify(findChild(stack.currentItem,"startupJobSpinner").running)
        compare(findChild(stack.currentItem,"downloadJobStatus").text,"")
        verify(!findChild(stack.currentItem,"downloadJobProgress").visible)
        mock.jobs=[Object.assign({},mock.jobs[0],{waitingStartup:false})]
        verify(!findChild(stack.currentItem,"startupJobLoadingText").visible)
        verify(findChild(stack.currentItem,"downloadJobStatus").text.indexOf("Pending")>=0)
    }
    function test_check_updates_is_clickable_during_startup(){
        main.showUpdates();const stack=findChild(main,"navigationStack");tryCompare(stack,"busy",false)
        const button=findChild(stack.currentItem,"updateActionButton")
        verify(button.enabled);mouseClick(button);compare(mock.requested,"check")
        compare(button.text,"Cancel");verify(button.enabled)
        mouseClick(button);compare(mock.requested,"cancel-check")
    }
}
