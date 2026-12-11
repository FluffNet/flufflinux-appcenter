//! Extension selection follows the solver plans of selected applications.
use super::*;
use std::collections::HashSet;

pub(super) fn is_extension(row: &Value) -> bool {
    text(row, "flatpakRef").starts_with("runtime/")
}
fn identity(scope: &str, reference: &str) -> String { format!("{scope}:{reference}") }
pub(super) fn select(items: &mut [Value]) {
    let apps: Vec<_> = items.iter().filter(|row| !is_extension(row)).collect();
    // With no applications, Update All still updates installed extensions.
    let all = apps.iter().all(|row| flag(row, "selected"));
    let required: HashSet<_> = apps.iter().filter(|row| flag(row, "selected"))
        .flat_map(|row| rows(&row["plan"]).iter().map(|op|
            identity(text(row,"installation"),text(op,"ref"))))
        .collect();
    for row in items.iter_mut().filter(|row| is_extension(row)) {
        row["selected"] = (all || required.contains(&identity(text(row,"installation"),text(row,"flatpakRef")))).into();
    }
}
pub(super) fn snapshot(items: &[Value]) -> Value {
    let mut result: Vec<Value> = items.iter().filter(|row| is_extension(row)).map(|row| {
        let mut copy=row.clone();
        // An extension row's total plan may contain other shared extensions.
        // Its displayed size describes only this extension; totals use plans.
        if let Some(op)=rows(&row["plan"]).iter().find(|op| op["ref"]==row["flatpakRef"]) {
            copy["downloadBytes"]=op["downloadBytes"].clone();
        }
        copy
    }).collect();
    let mut present: HashSet<_> = result.iter().map(|row| identity(text(row,"installation"),text(row,"flatpakRef"))).collect();
    for app in items.iter().filter(|row| !is_extension(row) && flag(row,"selected")) {
        for op in rows(&app["plan"]).iter().filter(|op| text(op,"ref").starts_with("runtime/")) {
            let reference=text(op,"ref");
            let key=identity(text(app,"installation"),reference);
            if present.insert(key.clone()) {
                let id=reference.split('/').nth(1).unwrap_or(reference);
                result.push(json!({"key":key,"id":id,"name":id,"installation":app["installation"],"flatpakRef":reference,
                    "runtime":true,"selected":true,"ownerKeys":[app["key"]],"operationAction":op["action"],
                    "downloadBytes":op["downloadBytes"],"oldVersion":text(op,"installedCommit").chars().take(12).collect::<String>(),
                    "newVersion":text(op,"commit").chars().take(12).collect::<String>()}));
            } else if let Some(row)=result.iter_mut().find(|row| text(row,"key")==key && row["ownerKeys"].is_array()) {
                row["ownerKeys"].as_array_mut().unwrap().push(app["key"].clone());
            }
        }
    }
    result.into()
}
pub(super) fn requests(items: &[Value]) -> Vec<Value> {
    let mut selected=items.to_vec();
    select(&mut selected);
    let mut result: Vec<_>=selected.iter().filter(|row| flag(row,"selected") && !is_extension(row)).cloned().collect();
    let covered: HashSet<_>=result.iter().flat_map(|row| rows(&row["plan"]).iter()
        .map(|op| identity(text(row,"installation"),text(op,"ref")))).collect();
    for row in selected.iter().filter(|row| flag(row,"selected") && is_extension(row)) {
        if !covered.contains(&identity(text(row,"installation"),text(row,"flatpakRef"))) {
            let mut request=row.clone();request["extension"]=true.into();result.push(request);
        }
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    fn app(scope:&str,selected:bool)->Value { json!({"key":scope,"flatpakRef":"app/org.example.App/x86_64/stable","installation":scope,"selected":selected,
        "plan":[{"ref":"runtime/org.example.Shared/x86_64/stable","commit":"a","downloadBytes":100}]}) }
    fn ext(scope:&str,id:&str)->Value {json!({"key":format!("{scope}:{id}"),"flatpakRef":format!("runtime/org.example.{id}/x86_64/stable"),"installation":scope,"selected":true,"plan":[]})}
    #[test] fn ownership_is_scoped_and_selecting_all_includes_independent_extensions(){
        let mut items=vec![app("user",true),app("system",false),ext("user","Shared"),ext("system","Shared"),ext("user","Other")];
        select(&mut items); assert!(flag(&items[2],"selected")); assert!(!flag(&items[3],"selected"));assert!(!flag(&items[4],"selected"));
        let chosen=requests(&items);assert_eq!(chosen.len(),1);
        items[1]["selected"]=true.into();select(&mut items);assert!(items.iter().all(|row|flag(row,"selected")));
        let chosen=requests(&items);assert_eq!(chosen.len(),3);assert!(flag(&chosen[2],"extension"));
        items[0]["selected"]=false.into();items[1]["selected"]=false.into();select(&mut items);assert!(items.iter().all(|row|!flag(row,"selected")));
    }
    #[test] fn newly_required_shared_runtime_is_listed_once_with_its_owners(){
        let items=vec![app("user",true),{let mut other=app("user",true);other["key"]="second".into();other}];
        let value=snapshot(&items);assert_eq!(rows(&value).len(),1);assert_eq!(rows(&value[0]["ownerKeys"]).len(),2);
        assert_eq!(value[0]["downloadBytes"],100);
    }
    #[test] fn extension_only_updates_remain_executable(){let items=vec![ext("user","Only")];assert_eq!(requests(&items).len(),1);assert!(flag(&requests(&items)[0],"extension"));}
    #[test] fn snapshot_uses_own_size_instead_of_full_plan(){let row=json!({"flatpakRef":"runtime/org.example.One/x86_64/stable","downloadBytes":300,"plan":[{"ref":"runtime/org.example.One/x86_64/stable","downloadBytes":100},{"ref":"runtime/org.example.Other/x86_64/stable","downloadBytes":200}]});assert_eq!(snapshot(&[row])[0]["downloadBytes"],100);}
}
