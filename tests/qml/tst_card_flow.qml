import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as AppCenter

TestCase {
    name: "CardFlow"
    when: window.visible
    ApplicationWindow {
        id: window
        width: 850; height: 600; visible: true
        AppCenter.CardFlowView {
            id: view
            anchors.fill: parent
            widthFor: function(model) { return model.modelData.w }
            delegate: Rectangle {
                readonly property var data: parent && parent.cardModel ? parent.cardModel.modelData : ({h:170})
                readonly property real cardContentHeight: data.h
            }
        }
    }
    function test_virtualized_independent_widths_data() { return [{tag:"ltr",rtl:false},{tag:"rtl",rtl:true}] }
    function test_virtualized_independent_widths(data) {
        failOnWarning(/(ReferenceError|TypeError|Binding loop|Cannot assign)/)
        view.LayoutMirroring.enabled=data.rtl
        view.model=Array.from({length:200},(_,i)=>({w:i%2 ? 390 : 260,h:i%3 ? 190 : 220}))
        tryVerify(()=>view.itemAtIndex(0) && view.itemAtIndex(1))
        wait(50)
        compare(view.itemAtIndex(0).width,260)
        compare(view.itemAtIndex(1).width,390)
        compare(view.itemAtIndex(0).height,view.itemAtIndex(1).height)
        const a=view.itemAtIndex(0).mapToItem(view.contentItem,0,0)
        const b=view.itemAtIndex(1).mapToItem(view.contentItem,0,0)
        verify(data.rtl ? b.x+390<=a.x : a.x+260<=b.x)
        let loaded=0
        for(let i=0;i<200;i++) if(view.itemAtIndex(i)) loaded++
        verify(loaded<25)
        view.positionViewAtEnd()
        tryVerify(()=>view.itemAtIndex(199)!==null)
        tryVerify(()=>view.itemAtIndex(0)===null)
        view.positionViewAtBeginning()
        tryVerify(()=>view.itemAtIndex(0)!==null)
        view.model=[]
        tryCompare(view,"count",0)
        view.LayoutMirroring.enabled=false
    }
}
