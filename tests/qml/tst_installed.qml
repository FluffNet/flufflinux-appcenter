import QtQuick
import QtTest
import "../../qml" as AppCenter

TestCase {
    name: "Installed"
    when: main.visible
    AppCenter.Main { id: main; visible: true }
    function test_all_metadata_fits_data() {
        return [{tag:"narrow-ltr",width:720,rtl:false},{tag:"narrow-rtl",width:720,rtl:true},
                {tag:"wide-ltr",width:1180,rtl:false},{tag:"wide-rtl",width:1180,rtl:true}]
    }
    function test_all_metadata_fits(data) {
        main.width=data.width
        main.contentItem.LayoutMirroring.enabled=data.rtl
        try {
            main.showCatalog()
            const stack=findChild(main,"navigationStack")
            tryCompare(stack,"busy",false)
            main.selectedCategory="Installed"
            main.installedApps=[{id:"org.mozilla.firefox",name:"Firefox",developer:"Mozilla",icon:"",installation:"system",
                installedVersion:"162.0.123456789012345678901234567890",installedSize:"335.76 MiB",
                installedOrigin:"flathub-source-with-a-long-repository-name",installedDate:"28 November 2026 19:07",updatedDate:"09 December 2026 11:20"}]
            const view=findChild(stack.currentItem,"installedList")
            tryVerify(()=>view.itemAtIndex(0)!==null)
            const card=view.itemAtIndex(0)
            tryVerify(()=>card.height>=card.cardContentHeight)
            waitForPolish(card);wait(30)
            for(const name of ["installedVersionValue","installedSourceValue","installedDateCaption","installedDateValue","installedUpdatedDateCaption","installedUpdatedDateValue","uninstallButton"]) {
                const field=findChild(card,name),point=field.mapToItem(card,0,0)
                verify(field.visible,name+" is visible")
                verify(point.x>=0 && point.x+field.width<=card.width+1,name+" fits horizontally")
                verify(point.y>=0 && point.y+field.height<=card.height+1,name+" fits vertically")
                if(field.contentWidth!==undefined) verify(field.contentWidth<=field.width+1,name+" wraps within its width")
            }
        } finally {
            main.installedApps=[];main.selectedCategory="All Apps"
            main.contentItem.LayoutMirroring.enabled=false
        }
    }
    function test_installed_scroll_round_trip_data() {
        return [{tag:"ltr",rtl:false},{tag:"rtl",rtl:true}]
    }
    function test_installed_scroll_round_trip(data) {
        const previousHeight=main.height, previousWidth=main.width
        main.showCatalog()
        const stack=findChild(main,"navigationStack")
        tryCompare(stack,"busy",false)
        main.contentItem.LayoutMirroring.enabled=data.rtl
        main.width=1536; main.height=790
        main.selectedCategory="Installed"
        const view=findChild(stack.currentItem,"installedList")
        const apps=[]
        for(let i=0;i<48;i++) apps.push({
            id:"org.example.Card"+i, name:"App "+i, developer:"Author", icon:"",
            installedVersion:"8.1.1", installedSize:"2.01 MiB", installation:"user",
            installedOrigin:"flathub", installedDate:"29/10/2026 12:07", updatedDate:"19/12/2026 16:22"
        })
        try {
            main.installedApps=apps
            tryVerify(()=>view.itemAtIndex(0) && view.itemAtIndex(0).height===Math.ceil(view.itemAtIndex(0).cardContentHeight))
            wait(150)
            const height=view.cardsHeight, extent=view.contentHeight
            // A transient increase can evict another delegate and strand its
            // unpolished height in the grid even if the first card recovers.
            const heights=[]
            const recordHeight=()=>heights.push(view.cardsHeight)
            view.cardsHeightChanged.connect(recordHeight)
            try {
                for(let i=0;i<4;i++) {
                    view.positionViewAtEnd()
                    tryVerify(()=>view.itemAtIndex(47) && !view.itemAtIndex(0))
                    wait(120)
                    compare(view.cardsHeight,height)
                    compare(view.contentHeight,extent)
                    view.positionViewAtBeginning()
                    tryVerify(()=>view.itemAtIndex(0) && !view.itemAtIndex(47))
                    wait(120)
                    compare(view.cardsHeight,height)
                    compare(view.contentHeight,extent)
                    compare(view.contentY,0)
                }
            } finally {
                view.cardsHeightChanged.disconnect(recordHeight)
            }
            compare(heights.length,0,"Unexpected heights " + heights.join(", "))
        } finally {
            main.installedApps=[]; main.selectedCategory="All Apps"
            main.contentItem.LayoutMirroring.enabled=false
            main.height=previousHeight; main.width=previousWidth
        }
    }
    function test_wheel_recreates_installed_rows() {
        const oldWidth=main.width, oldHeight=main.height, oldFont=main.font
        main.showCatalog()
        const stack=findChild(main,"navigationStack")
        tryCompare(stack,"busy",false)
        main.width=1536; main.height=790
        main.font=Qt.font({family:"DejaVu Sans",pixelSize:15})
        main.selectedCategory="Installed"
        const view=findChild(stack.currentItem,"installedList")
        const apps=[]
        for(let i=0;i<14;i++) apps.push({
            id:"org.example.Test"+i,name:"App "+(100+i),developer:"Test",icon:"",
            installedVersion:"8.1.1",installedSize:"2.01 MiB",installedOrigin:"flathub",
            installation:"user",installedDate:"29/10/2026 12:07",updatedDate:"19/12/2026 16:22"
        })
        const heights=[]
        const record=()=>heights.push(view.cardsHeight)
        try {
            main.installedApps=apps
            tryVerify(()=>view.itemAtIndex(0) && view.contentHeight>view.height)
            wait(250)
            view.cardsHeightChanged.connect(record)
            for(let i=0;i<4;i++) {
                mouseWheel(view,100,100,0,-1800)
                tryVerify(()=>view.atYEnd && !view.itemAtIndex(0))
                mouseWheel(view,100,100,0,1800)
                tryVerify(()=>view.atYBeginning && view.itemAtIndex(0))
                wait(120)
            }
            compare(heights.length,0,"Height changed during wheel scrolling: "+heights.join(", "))
        } finally {
            view.cardsHeightChanged.disconnect(record)
            main.installedApps=[]; main.selectedCategory="All Apps"
            main.width=oldWidth; main.height=oldHeight; main.font=oldFont
        }
    }
    function test_shrink_after_long_metadata() {
        main.showCatalog()
        const stack=findChild(main,"navigationStack")
        tryCompare(stack,"busy",false)
        main.selectedCategory="Installed"
        const view=findChild(stack.currentItem,"installedList")
        const app={id:"org.example.App", name:"AnyDesk", developer:"AnyDesk Software GmbH", icon:"",
            installation:"user", installedVersion:"8.1.1", installedSize:"2.01 MiB", installedOrigin:"flathub",
            installedDate:"29/10/2026 12:07", updatedDate:"19/12/2026 16:22"}
        try {
            main.installedApps=[Object.assign({},app,{installedOrigin:"long-source-".repeat(12)})]
            tryVerify(()=>view.itemAtIndex(0) && view.itemAtIndex(0).height>350)
            const tall=main.installedCardHeight
            main.installedApps=[app]
            tryVerify(()=>view.itemAtIndex(0) && view.itemAtIndex(0).app.installedOrigin==="flathub")
            const card=view.itemAtIndex(0)
            waitForPolish(card)
            tryVerify(()=>card.height<tall && card.height===Math.ceil(Math.max(170,card.cardContentHeight)))
        } finally {
            main.installedApps=[];main.selectedCategory="All Apps"
        }
    }
    function test_missing_dates_keep_matching_card_heights() {
        main.showCatalog()
        const stack=findChild(main,"navigationStack")
        tryCompare(stack,"busy",false)
        main.width=1180;main.selectedCategory="Installed"
        const base={name:"App",developer:"Author",icon:"",installation:"user",installedVersion:"1.0",installedSize:"125 MiB",installedOrigin:"flathub"}
        main.installedApps=[Object.assign({},base,{id:"org.example.WithDates",name:"A",installedDate:"28/11/2026 19:07",updatedDate:"09/12/2026 11:20"}),Object.assign({},base,{id:"org.example.NoDates",name:"B"})]
        const view=findChild(stack.currentItem,"installedList")
        tryVerify(()=>view.itemAtIndex(0) && view.itemAtIndex(1))
        const a=view.itemAtIndex(0),b=view.itemAtIndex(1)
        tryVerify(()=>a.height>=a.cardContentHeight)
        waitForPolish(a)
        tryCompare(a, "height", Math.ceil(Math.max(170, a.cardContentHeight, b.cardContentHeight)))
        compare(a.height,b.height)
        verify(!findChild(b,"installedDateValue").visible)
        verify(!findChild(b,"installedUpdatedDateValue").visible)
        main.installedApps=[];main.selectedCategory="All Apps"
    }
    function test_detailed_list_error_is_plain_and_fits_narrow_page() {
        const previousWidth = main.width, previousHeight = main.height
        try {
            main.width = 720; main.height = 520
            main.showCatalog()
            const stack = findChild(main, "navigationStack")
            tryCompare(stack, "busy", false)
            main.selectedCategory = "Installed"
            main.installedLoading = false
            main.installedError = "App Center could not read the installed-app list: line 2 has 6 fields; expected 7-9. Entry: <b>org.example.Broken</b>\nThis is a list-reading error, not an update failure. No apps were removed by this check. Run flatpak list --app to inspect the installed apps."
            const label = findChild(stack.currentItem, "catalogEmptyMessage")
            waitForPolish(stack.currentItem)
            verify(label.visible)
            compare(label.textFormat, Text.PlainText)
            verify(label.font.bold)
            verify(label.contentWidth <= label.width + 1)
            verify(label.height <= label.parent.height)
        } finally {
            main.installedError = ""
            main.selectedCategory = "All Apps"
            main.width = previousWidth; main.height = previousHeight
        }
    }
    function test_compact_vertical_padding_data() {
        return [{tag:"wide", width:1180, version:"156.0.1", date:"24/09/2026 12:39"},
                {tag:"narrow-wrapped", width:720, version:"2026.09.28.1234567890.1234567890.1234567890", date:"24 September 2026 12:39"}]
    }
    function test_compact_vertical_padding(data) {
        const previousWidth = main.width
        const stack = findChild(main, "navigationStack")
        try {
            main.width = data.width
            main.showCatalog(); tryCompare(stack, "busy", false)
            main.selectedCategory = "Installed"
            main.installedApps = [{id:"org.mozilla.firefox", name:"Firefox", developer:"Mozilla", icon:"",
                installedVersion:data.version, installedSize:"321.08 MiB", installedOrigin:"flathub",
                installation:"system", updatedDate:data.date}]
            const list = findChild(stack.currentItem, "installedList")
            tryVerify(function() { return list.itemAtIndex(0) !== null })
            const row = list.itemAtIndex(0)
            waitForPolish(row)
            compare(row.topPadding, 12); compare(row.bottomPadding, 12)
            compare(row.leftPadding, 16); compare(row.rightPadding, 16)
            tryVerify(()=>row.height===Math.ceil(Math.max(170, row.contentItem.implicitHeight + 24)))
            const last = findChild(row, "installedUpdatedDateValue")
            verify(last.visible)
            verify(last.mapToItem(row, 0, last.height).y <= row.height - row.bottomPadding + 1)
            const button = findChild(row, "uninstallButton")
            compare(button.width, 44); compare(button.height, 44)
            verify(button.mapToItem(row, 0, 0).y >= row.topPadding)
            verify(button.mapToItem(row, 0, button.height).y <= row.height - row.bottomPadding)
        } finally {
            main.width = previousWidth
            main.installedApps = []
            main.selectedCategory = "All Apps"
        }
    }
    function test_installation_date_only_when_recorded() {
        const app = {id: "org.example.Dated", name: "Dated app", icon: "", summary: "", description: "",
            category: "", license: "", homepage: "https://example.org", developer: "", screenshots: [],
            installedSize: "10 MB", installedVersion: "1.0", installation: "user",
            installedBranch: "stable", installedArch: "x86_64"}
        const stack = findChild(main, "navigationStack")
        main.showCatalog(); tryCompare(stack, "busy", false)
        main.selectedCategory = "Installed"
        main.installedApps = [app]
        const list = findChild(stack.currentItem, "installedList")
        tryVerify(function() { return list.itemAtIndex(0) !== null })
        verify(!findChild(list.itemAtIndex(0), "installedDateCaption").visible)
        verify(!findChild(list.itemAtIndex(0), "installedDateValue").visible)
        for (const updatedDate of [undefined, null, ""]) {
            main.installedApps = [Object.assign({}, app, {updatedDate:updatedDate})]
            tryVerify(function() { return list.itemAtIndex(0) !== null })
            verify(!findChild(list.itemAtIndex(0), "installedUpdatedDateCaption").visible)
            verify(!findChild(list.itemAtIndex(0), "installedUpdatedDateValue").visible)
            compare(findChild(list.itemAtIndex(0), "installedUpdatedDateValue").text, "")
        }
        main.openApp(app); tryCompare(stack, "busy", false)
        verify(!findChild(stack.currentItem, "appInstalledDateCaption").visible)
        verify(!findChild(stack.currentItem, "appInstalledDateValue").visible)
        verify(!findChild(stack.currentItem, "appUpdatedDateCaption").visible)
        verify(!findChild(stack.currentItem, "appUpdatedDateValue").visible)
        main.installedApps = [Object.assign({}, app, {installedDate: "16 September 2026", updatedDate: "23 September 2026"})]
        compare(findChild(stack.currentItem, "appInstalledDateValue").text, "16 September 2026")
        verify(findChild(stack.currentItem, "appInstalledDateCaption").visible)
        verify(findChild(stack.currentItem, "appInstalledDateValue").visible)
        compare(findChild(stack.currentItem, "appUpdatedDateValue").text, "23 September 2026")
        verify(findChild(stack.currentItem, "appUpdatedDateCaption").visible)
        verify(findChild(stack.currentItem, "appUpdatedDateValue").visible)
        waitForPolish(stack.currentItem)
        const website = findChild(stack.currentItem, "appWebsiteLink")
        const updated = findChild(stack.currentItem, "appUpdatedDateValue")
        tryVerify(function() { return updated.mapToItem(stack.currentItem, 0, 0).y >= website.mapToItem(stack.currentItem, 0, website.height).y }, 5000,
               "Last updated follows Website in the details grid")
        main.showCatalog(); tryCompare(stack, "busy", false)
        tryVerify(function() { return list.itemAtIndex(0) !== null })
        const date = findChild(list.itemAtIndex(0), "installedDateValue")
        verify(date.visible && date.font.bold)
        compare(date.text, "16 September 2026")
        compare(findChild(list.itemAtIndex(0), "installedUpdatedDateValue").text, "23 September 2026")
        verify(findChild(list.itemAtIndex(0), "installedUpdatedDateCaption").visible)
        verify(findChild(list.itemAtIndex(0), "installedUpdatedDateValue").visible)
        const formerlyInstalled = main.installedApps[0]
        main.openApp(formerlyInstalled); tryCompare(stack, "busy", false)
        main.installedApps = [app]
        verify(!findChild(stack.currentItem, "appUpdatedDateCaption").visible)
        verify(!findChild(stack.currentItem, "appUpdatedDateValue").visible)
        main.showCatalog(); tryCompare(stack, "busy", false)
        main.installedApps = []
        compare(main.detailsFor(formerlyInstalled).installedDate, undefined)
        compare(main.detailsFor(formerlyInstalled).updatedDate, undefined)
        main.selectedCategory = "All Apps"
    }
    function test_installed_navigation_and_information() {
        main.installedApps = [{id: "org.example.Offline", name: "Offline app", icon: "",
            summary: "An installed app without catalog metadata", description: "Installed locally",
            category: "", license: "", homepage: "", developer: "", screenshots: [],
            installedSize: "125 MB", installedOrigin: "local", installation: "user",
            installedBranch: "stable", installedArch: "x86_64"}]
        const stack = findChild(main, "navigationStack")
        const catalog = stack.currentItem
        main.searchText = "unrelated"
        waitForRendering(catalog)
        mouseClick(findChild(catalog, "installedButton"))
        compare(stack.depth, 1)
        tryCompare(main, "searchText", "")
        compare(main.selectedCategory, "Installed")
        const list = findChild(catalog, "installedList")
        tryCompare(list, "count", 1)
        verify(list.visible)
        verify(findChild(catalog, "searchField").visible)
        tryVerify(function() { return list.itemAtIndex(0) !== null })
        const row = list.itemAtIndex(0)
        compare(findChild(row, "uninstallButton").enabled, false)
        mouseClick(row, 90, 30)
        tryCompare(stack, "busy", false)
        compare(stack.depth, 2)
        compare(main.selectedApp.id, "org.example.Offline")
        main.showCatalog()
        tryCompare(stack, "busy", false)
        compare(stack.currentItem, catalog)
        compare(main.selectedCategory, "Installed")
        verify(list.visible)
        catalog.openCategory("All Apps")
        verify(!list.visible)
    }
}
