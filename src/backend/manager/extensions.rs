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
/// A small display snapshot travels with each job, independently of later scans.
pub(super) fn history(request: &Value, known: &[Value]) -> Value {
    let scope=text(request,"installation");
    let mut seen=HashSet::new();
    rows(&request["plan"]).iter().filter_map(|op| {
        let reference=text(op,"ref");
        if !reference.starts_with("runtime/") || !seen.insert(reference) { return None }
        let own=is_extension(request) && text(request,"flatpakRef")==reference;
        let source=if own { Some(request) } else {
            known.iter().find(|row| text(row,"installation")==scope && text(row,"flatpakRef")==reference)
        };
        let mut row=json!({});
        if let Some(source)=source {
            for key in ["name","oldVersion","newVersion","oldCommit","refresh"] {
                if let Some(value)=source.get(key) { row[key]=value.clone() }
            }
        }
        let id=reference.split('/').nth(1).unwrap_or(reference);
        row["key"]=identity(scope,reference).into();row["id"]=id.into();
        if text(&row,"name").is_empty(){row["name"]=id.into()}
        row["installation"]=scope.into();row["flatpakRef"]=reference.into();
        row["operationAction"]=op["action"].clone();row["commit"]=op["commit"].clone();
        row["downloadBytes"]=op["downloadBytes"].clone();
        if text(&row,"oldVersion").is_empty() {
            let old=if !text(op,"installedCommit").is_empty(){text(op,"installedCommit")}else{text(&row,"oldCommit")};
            row["oldVersion"]=old.chars().take(12).collect::<String>().into();
        }
        if text(&row,"newVersion").is_empty() || source.is_some_and(|source| !text(source,"commit").is_empty() && source["commit"]!=op["commit"]) {
            row["newVersion"]=text(op,"commit").chars().take(12).collect::<String>().into();
        }
        Some(row)
    }).collect::<Vec<_>>().into()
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

/// Only independently queued runtime jobs belong to this progress group.
/// Dependencies inside application transactions remain on their owning cards.
pub(super) fn job_is_extension(job: &Value) -> bool {
    flag(job,"extension") || (job["action"]=="update" && is_extension(job))
}
// Count distinct extensions across the whole batch, including dependencies
// already deployed by application transactions. A runtime may occur in several
// app plans but must contribute only once to the displayed total.
pub(super) fn counts(jobs: &[Value], batch: u64) -> (u64,u64) {
    let mut extensions=std::collections::HashMap::<String,bool>::new();
    for (index,job) in jobs.iter().enumerate().filter(|(_,job)| job["action"]=="update" && number(job,"queueBatch")==batch && !flag(job,"cancelled")) {
        let done=!flag(job,"active") && !flag(job,"failed");
        let scope=text(job,"installation");
        let mut add=|reference:&str| {
            if reference.starts_with("runtime/") {
                extensions.entry(identity(scope,reference)).and_modify(|value| *value|=done).or_insert(done);
            }
        };
        for row in rows(&job["extensionVersions"]) { add(text(row,"flatpakRef")); }
        for key in ["operations","plan","scanPlan"] {
            for op in rows(&job[key]) { add(text(op,"ref")); }
        }
        if job_is_extension(job) {
            let reference=text(job,"flatpakRef");
            if reference.starts_with("runtime/") { add(reference); }
            else { extensions.insert(format!("{scope}:job:{index}"),done); }
        }
    }
    (extensions.values().filter(|done| **done).count() as u64,extensions.len() as u64)
}
pub(super) fn progress(jobs: &[Value]) -> Value {
    let jobs_all=jobs;
    let extension = |job: &&Value| job_is_extension(job);
    let Some(batch) = jobs.iter().filter(extension).map(|job| number(job,"queueBatch")).max() else { return Value::Null };
    let jobs: Vec<_> = jobs.iter().filter(extension).filter(|job| number(job,"queueBatch")==batch && !flag(job,"cancelled")).collect();
    if jobs.is_empty() { return Value::Null }
    let completed=jobs.iter().filter(|job| !flag(job,"active") && !flag(job,"failed")).count();
    let active=jobs.iter().filter(|job| flag(job,"active")).count();
    let running=jobs.iter().find(|job| flag(job,"active") && !flag(job,"queued"));
    let work_fraction=jobs.iter().map(|job| {
        if !flag(job,"active") && !flag(job,"failed") { 1.0 }
        else if flag(job,"queued") { 0.0 }
        else { job["progress"].as_f64().unwrap_or(0.0).clamp(0.0,0.99) }
    }).sum::<f64>()/jobs.len() as f64;
    let received=jobs.iter().fold(0u64,|sum,job|sum.saturating_add(number(job,"receivedBytes")));
    let total=jobs.iter().fold(0u64,|sum,job|sum.saturating_add(job.get("downloadTotalBytes").and_then(Value::as_u64).unwrap_or(number(job,"downloadBytes"))));
    let fraction=if completed==jobs.len() { 1.0 } else if total>0 { (received as f64/total as f64).clamp(0.0,0.99) } else { work_fraction };
    let started=jobs.iter().any(|job| !flag(job,"queued"));
    let current=running.copied().unwrap_or(&Value::Null).clone();
    let (batch_completed,batch_total)=counts(jobs_all,batch);
    json!({"queueBatch":batch,"completed":batch_completed,"total":batch_total,"queueTotal":0,
        "active":active>0,"waitingStartup":jobs.iter().any(|job|flag(job,"active") && flag(job,"waitingStartup")),"queued":active>0 && !started,"started":started,"progress":fraction,
        "progressPercent":(fraction*100.0).floor() as u64,
        "operations":[{}],"phase":current["phase"],"progressIndeterminate":flag(&current,"progressIndeterminate"),
        "hasDownload":total>0,"downloadComplete":active>0 && jobs.iter().filter(|job| flag(job,"active")).all(|job| flag(job,"downloadComplete")),
        "downloadedSize":bytes(received),"downloadTotalSize":bytes(total.max(received)),
        "downloadSpeed":current.get("downloadSpeed").cloned().unwrap_or_else(||progress::DownloadRate::display(0.0).into())})
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn queue_history_keeps_scoped_versions_without_full_plans(){
        let reference="runtime/org.example.Shared/x86_64/stable";
        let request=json!({"installation":"user","flatpakRef":"app/org.example.App/x86_64/stable", "plan":[{"ref":reference,"commit":"new","action":"update","downloadBytes":100}]});
        let known=vec![json!({"installation":"system","flatpakRef":reference,"oldVersion":"wrong","newVersion":"wrong"}),
            json!({"installation":"user","flatpakRef":reference,"commit":"new","oldVersion":"1.0","newVersion":"2.0","plan":[{"large":"not retained"}]})];
        let history=history(&request,&known);
        assert_eq!(history[0]["oldVersion"],"1.0");assert_eq!(history[0]["newVersion"],"2.0");
        assert_eq!(history[0]["downloadBytes"],100);assert!(history[0].get("plan").is_none());
    }
    #[test] fn group_progress_excludes_apps_and_preserves_completed_count(){
        let jobs=vec![json!({"action":"update","flatpakRef":"app/org.example.App/x86_64/stable","queueBatch":2,"active":true}),
            json!({"action":"update","extension":true,"queueBatch":2,"active":false}),
            json!({"action":"update","extension":true,"queueBatch":2,"active":true,"queued":false,"progress":0.5,"receivedBytes":50,"downloadTotalBytes":100}),
            json!({"action":"update","extension":true,"queueBatch":2,"active":true,"queued":true,"downloadBytes":100})];
        let group=progress(&jobs);assert_eq!(group["completed"],1);assert_eq!(group["total"],3);
        assert_eq!(group["progress"],0.25);assert_eq!(group["queueTotal"],0);assert!(flag(&group,"active"));
        assert!(!flag(&group,"queued"));
        let mut finished=jobs.clone();finished[2]["active"]=false.into();finished[3]["active"]=false.into();
        assert_eq!(progress(&finished)["progress"],1.0);assert!(!flag(&progress(&finished),"active"));
        finished[3]["failed"]=true.into();assert!(progress(&finished)["progress"].as_f64().unwrap()<1.0);
    }
    #[test] fn extension_count_includes_app_owned_runtimes_and_deduplicates_shared_refs(){
        let mut jobs=vec![
            json!({"action":"update","queueBatch":9,"installation":"user","active":false,"extensionVersions":[{"flatpakRef":"runtime/a.b.One/x86_64/stable"},{"flatpakRef":"runtime/a.b.Two/x86_64/stable"}]}),
            json!({"action":"update","queueBatch":9,"installation":"user","active":false,"extensionVersions":[{"flatpakRef":"runtime/a.b.One/x86_64/stable"}]}),
            json!({"action":"update","queueBatch":9,"installation":"user","extension":true,"flatpakRef":"runtime/a.b.Three/x86_64/stable","active":true,"queued":false}),
            json!({"action":"update","queueBatch":9,"installation":"user","extension":true,"flatpakRef":"runtime/a.b.Four/x86_64/stable","active":true,"queued":true})];
        assert_eq!(counts(&jobs,9),(2,4));assert_eq!(progress(&jobs)["total"],4);
        jobs[2]["active"]=false.into();
        assert_eq!(counts(&jobs,9),(3,4));assert_eq!(progress(&jobs)["completed"],3);
        jobs[3]["active"]=false.into();assert_eq!(counts(&jobs,9),(4,4));
        jobs[3]["installation"]="system".into();jobs[3]["flatpakRef"]="runtime/a.b.One/x86_64/stable".into();
        assert_eq!(counts(&jobs,9),(4,4),"same ref in different scopes is separate");
    }
    #[test] fn extension_cancel_is_scoped_to_the_confirmed_batch(){
        let mut manager=Manager::new(vec![]);
        manager.jobs=vec![json!({"index":0,"action":"update","flatpakRef":"app/org.example.App/x86_64/stable","queueBatch":1,"active":true}),
            json!({"index":1,"action":"update","flatpakRef":"runtime/org.example.One/x86_64/stable","queueBatch":1,"active":true}),
            json!({"index":2,"action":"update","flatpakRef":"runtime/org.example.Done/x86_64/stable","queueBatch":1,"active":false}),
            json!({"index":3,"action":"update","flatpakRef":"runtime/org.example.Later/x86_64/stable","queueBatch":2,"active":true})];
        manager.requests=manager.jobs.clone();
        manager.dispatch("cancelExtensionUpdates",&json!([1]));
        assert!(flag(&manager.jobs[0],"active"));assert!(!flag(&manager.jobs[1],"active"));
        assert!(!flag(&manager.jobs[2],"cancelled"));assert!(flag(&manager.jobs[3],"active"));
    }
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
