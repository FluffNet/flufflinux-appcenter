import QtQuick

Flickable {
    id: view
    property alias model: cards.model
    readonly property bool mirrored: LayoutMirroring.enabled
    property Component delegate
    property var widthFor: function(model) { return window.appCardWidth }
    readonly property int count: cards.count
    property bool installedCards: false
    property real cardsHeight: 170
    property real layoutHeight: 0
    property real spacing: 8
    contentWidth: width
    contentHeight: layoutHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    function itemAtIndex(index) { const slot=cards.itemAt(index); return slot ? slot.card : null }
    function positionViewAtBeginning() { contentY=0 }
    function positionViewAtEnd() { contentY=Math.max(0,contentHeight-height) }
    function positionViewAtIndex(index, mode) {
        const slot=cards.itemAt(index)
        if (slot) contentY=Math.max(0,Math.min(slot.y,contentHeight-height))
    }
    function forceLayout() {
        let height=0
        for(let i=0;i<cards.count;i++) { const slot=cards.itemAt(i); if(slot) height=Math.max(height,slot.measuredHeight) }
        if (installedCards) {
            if (height > 0) window.fitInstalledCardHeight(height)
        }
        else window.fitAppCardHeight(height)
        height=installedCards ? window.installedCardHeight : window.appCardHeight
        cardsHeight=height
        let x=0,y=0
        for(let i=0;i<cards.count;i++) {
            const slot=cards.itemAt(i)
            if(!slot) continue
            if(x>0 && x+slot.width>width) { x=0;y+=height+spacing }
            slot.x=mirrored ? width-x-slot.width : x;slot.y=y;slot.positioned=true
            x+=slot.width+spacing
        }
        layoutHeight=cards.count ? y+height : 0
    }
    onWidthChanged: layoutTimer.restart()
    onCountChanged: layoutTimer.restart()
    onMirroredChanged: layoutTimer.restart()
    Connections { target: window; function onAppCardHeightChanged() { layoutTimer.restart() } function onInstalledCardHeightChanged() { layoutTimer.restart() } }
    Timer { id: layoutTimer; interval:0; onTriggered:view.forceLayout() }
    PageWheelScroll { scrollTarget: view }
    Repeater {
        id: cards
        delegate: Item {
            id: slot
            required property var model
            readonly property var card: loader.item
            property real measuredHeight: view.installedCards ? 0 : 170
            property bool positioned:false
            width:Math.min(view.width,view.widthFor(model))
            height:view.cardsHeight
            onWidthChanged:layoutTimer.restart()
            onMeasuredHeightChanged:layoutTimer.restart()
            Timer {
                id:measureTimer;interval:0
                // A recreated Installed card can briefly report stacked metadata
                // before its columns have widths. A premature resize can unload
                // other cards and leave that temporary height cached offscreen.
                property real candidate: -1
                function schedule() {
                    candidate = -1
                    restart()
                }
                onTriggered: {
                    if (!loader.item || loader.width <= 0) return
                    const height = loader.item.cardContentHeight
                    if (view.installedCards && candidate !== height) {
                        candidate = height
                        restart()
                        return
                    }
                    slot.measuredHeight = height
                }
            }
            Loader {
                id:loader
                property var cardModel:slot.model
                anchors.fill:parent
                active:view.visible && slot.positioned && slot.y+slot.height>=view.contentY-200 && slot.y<=view.contentY+view.height+200
                sourceComponent:view.delegate
                onLoaded:measureTimer.schedule()
                Connections {
                    target:loader.item
                    function onCardContentHeightChanged() { measureTimer.schedule() }
                }
            }
        }
    }
}
