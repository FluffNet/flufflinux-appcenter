import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter

TestCase {
    name:"CancelConfirmation"
    when:main.visible
    AppCenter.Main { id:main;backend:backend;visible:true }
    QtObject {
        id:backend
        property var jobs:[]
        property var review:({})
        property var installedApps:[]
        property bool installedLoading:false
        property bool catalogLoading:false
        property string installedError:""
        property int iconRevision:0
        property bool busy:false
        property int calls:0
        property int cancelled:-1
        function cancelJob(index) { calls++;cancelled=index }
    }
    function dialog() { return findChild(main,"cancelJobDialog") }
    function init() {
        failOnWarning(/(ReferenceError|TypeError|Binding loop|Unable to assign)/)
        main.requestActivate();tryCompare(main,"active",true)
        dialog().close();main.width=720;main.height=520
        backend.jobs=[{index:7,id:"org.example.App",name:"App <name> with a long title",action:"update",active:true,queued:true}]
        backend.calls=0;backend.cancelled=-1
    }
    function cleanup() { dialog().close();backend.jobs=[];main.contentItem.LayoutMirroring.enabled=false }
    function test_yes_no_data() {
        return [{tag:"queued-ltr",queued:true,rtl:false},{tag:"running-ltr",queued:false,rtl:false},
            {tag:"queued-rtl",queued:true,rtl:true},{tag:"running-rtl",queued:false,rtl:true}]
    }
    function test_yes_no(data) {
        main.contentItem.LayoutMirroring.enabled=data.rtl
        backend.jobs=[Object.assign({},backend.jobs[0],{queued:data.queued})]
        main.requestCancelJob(7);tryCompare(dialog(),"opened",true)
        compare(backend.calls,0)
        verify(findChild(dialog(),"rejectCancelJobButton").activeFocus)
        verify(dialog().title.indexOf("<name>")>=0)
        const message=findChild(dialog(),"cancelJobMessage")
        compare(message.textFormat,Text.PlainText)
        verify(message.text.indexOf("<name>")>=0)
        verify(dialog().title.indexOf("Cancel updating ")===0)
        compare(findChild(dialog(),"confirmCancelJobButton").icon.name,"dialog-ok")
        compare(findChild(dialog(),"rejectCancelJobButton").icon.name,"dialog-cancel")
        mouseClick(findChild(dialog(),"rejectCancelJobButton"));tryCompare(dialog(),"visible",false)
        compare(backend.calls,0)
        main.requestCancelJob(7);tryCompare(dialog(),"opened",true)
        mouseClick(findChild(dialog(),"confirmCancelJobButton"))
        compare(backend.calls,1);compare(backend.cancelled,7)
    }
    function test_escape_does_not_cancel() {
        main.requestCancelJob(7);tryCompare(dialog(),"opened",true)
        keyClick(Qt.Key_Escape);tryCompare(dialog(),"visible",false)
        compare(backend.calls,0)
    }
    function test_action_titles_data() {
        return [{tag:"install",action:"install",title:"Cancel installing ",operation:"installation"},
            {tag:"update",action:"update",title:"Cancel updating ",operation:"update"},
            {tag:"uninstall",action:"uninstall",title:"Cancel removing ",operation:"removal"}]
    }
    function test_action_titles(data) {
        backend.jobs=[Object.assign({},backend.jobs[0],{action:data.action})]
        main.requestCancelJob(7);tryCompare(dialog(),"opened",true)
        verify(dialog().title.indexOf(data.title)===0)
        verify(dialog().title.indexOf("<name>")>=0)
        verify(!dialog().title.endsWith("?"))
        compare(findChild(dialog(),"cancelJobMessage").text,
            "Do you want to cancel the "+data.operation+" of "+backend.jobs[0].name+"?")
    }
    function test_long_app_name_wraps_data() {
        return [{tag:"ltr",rtl:false},{tag:"rtl",rtl:true}]
    }
    function test_long_app_name_wraps(data) {
        main.width=420
        main.contentItem.LayoutMirroring.enabled=data.rtl
        backend.jobs=[Object.assign({},backend.jobs[0],{name:"Telegram <Desktop> "+"Long application name ".repeat(6)})]
        main.requestCancelJob(7);tryCompare(dialog(),"opened",true)
        const message=findChild(dialog(),"cancelJobMessage")
        verify(message.text.indexOf("<Desktop>")>=0)
        verify(message.contentWidth<=message.width+1)
        verify(dialog().header.contentWidth<=dialog().header.width-dialog().header.leftPadding-dialog().header.rightPadding+1)
        verify(findChild(dialog(),"confirmCancelJobButton").visible)
        verify(findChild(dialog(),"rejectCancelJobButton").visible)
    }
    function test_completed_job_closes_confirmation() {
        main.requestCancelJob(7);tryCompare(dialog(),"opened",true)
        backend.jobs=[Object.assign({},backend.jobs[0],{active:false})]
        tryCompare(dialog(),"visible",false);compare(backend.calls,0)
    }
    function test_replaced_job_is_never_cancelled() {
        main.requestCancelJob(7);tryCompare(dialog(),"opened",true)
        backend.jobs=[Object.assign({},backend.jobs[0],{id:"org.example.Other"})]
        tryCompare(dialog(),"visible",false);compare(backend.calls,0)
    }
    function test_direct_backend_cancel_bypasses_dialog() {
        backend.cancelJob(7)
        compare(backend.calls,1);compare(backend.cancelled,7);verify(!dialog().visible)
    }
}
