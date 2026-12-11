import QtQuick
import QtTest
import "../../qml/VersionDisplay.js" as Versions
TestCase {
    name:"VersionDisplay"
    function test_only_complete_changes_have_arrows_data(){
        const rows=[{tag:"update",oldVersion:"1.0",newVersion:"2.0",arrows:true,count:2},
            {tag:"addition",oldVersion:"",newVersion:"2.0",arrows:false,count:1},
            {tag:"refresh",oldVersion:"2.0",newVersion:"2.0",arrows:false,count:1,refreshLabel:true},
            {tag:"explicit-refresh",oldVersion:"",newVersion:"2.0",refresh:true,arrows:false,count:1,refreshLabel:true},
            {tag:"missing",oldVersion:"",newVersion:"",arrows:false,count:0}]
        return rows.reduce((all,row)=>all.concat([Object.assign({},row,{tag:row.tag+"-light",dark:false}),Object.assign({},row,{tag:row.tag+"-dark",dark:true})]),[])
    }
    function test_only_complete_changes_have_arrows(data){
        const text=Versions.markup(data,data.dark,Qt.color(data.dark ? "#25292b" : "#fafafa"),Qt.color(data.dark ? "white" : "black"),"Refresh",false)
        compare(text.indexOf("→")>=0,data.arrows)
        compare(text.split("<font color=").length-1,data.count)
        compare(text.indexOf("(Refresh)")>=0,!!data.refreshLabel)
    }
}
