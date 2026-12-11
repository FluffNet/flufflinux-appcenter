import QtQuick
import QtTest
import "../../qml" as AppCenter
TestCase {
    name: "ProgressWrapping"
    when: main.visible
    property var window: main
    AppCenter.Main { id:main; backend:null; visible:true }
    Component { id:progressComponent; AppCenter.InstallationProgress {} }
    function init() { failOnWarning(/(Binding loop|TypeError|ReferenceError|Cannot assign)/) }
    function test_speed_moves_as_a_whole_data() {
        return [{tag:"compact",width:256,rtl:false,received:"600.52 MiB",total:"687.52 MiB",speed:"1.46 MiB/s"},
            {tag:"rtl",width:256,rtl:true,received:"600.52 MiB",total:"687.52 MiB",speed:"1.46 MiB/s"},
            {tag:"decimal-comma",width:256,rtl:false,received:"600,52 MiB",total:"687,52 MiB",speed:"1,46 MiB/s"},
            {tag:"wide",width:800,rtl:false,received:"600.52 MiB",total:"687.52 MiB",speed:"1.46 MiB/s"}]
    }
    function test_speed_moves_as_a_whole(data) {
        main.contentItem.LayoutMirroring.enabled=data.rtl
        const progress=createTemporaryObject(progressComponent,main.contentItem,{width:data.width,
            job:{active:true,queued:false,operations:[{}],hasDownload:true,downloadedSize:data.received,
                 downloadTotalSize:data.total,downloadSpeed:data.speed,progress:0.87}})
        verify(progress!==null)
        const label=findChild(progress,"downloadBytesLabel")
        label.font.pixelSize=16
        findChild(progress,"overallPercentageLabel").font.pixelSize=16
        waitForPolish(progress);waitForRendering(progress);wait(30)
        const speed="("+data.speed+")"
        if(data.width<800) {
            verify(label.text.endsWith("\n"+speed))
            compare(label.lineCount,2,"speed and units must stay on the same line")
        } else {
            compare(label.text.indexOf("\n"),-1)
            compare(label.lineCount,1)
        }
        verify(label.contentWidth<=label.width+1)
        const percentage=findChild(progress,"overallPercentageLabel")
        verify(label.x+label.width<=percentage.x || percentage.x+percentage.width<=label.x)
        // Resize without changing the job: the speed must return to one line.
        progress.width=800;waitForPolish(progress)
        compare(label.lineCount,1);verify(label.text.indexOf("\n")<0)
        main.contentItem.LayoutMirroring.enabled=false
    }
}
