//! Notification, batch and sleep-inhibition policy. KDE widgets only display
//! these commands; no decision depends on a notification remaining visible.
use super::{flag, number, progress, text};
use crate::i18n::{format as tr_format, translate as tr};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap};
#[derive(Default)]
pub struct Background {
    pub enabled: bool,
    pub closed: bool,
    proxies: BTreeMap<u64, bool>,
    batch: u64,
    batch_jobs: BTreeMap<u64, Value>,
    reported: bool,
}
fn name(job: &Value) -> &str {
    job.get("name")
        .and_then(Value::as_str)
        .unwrap_or_else(|| text(job, "id"))
}
fn numbered(job: &Value) -> String {
    if number(job, "queueTotal") > 1 {
        tr_format(
            "%1/%2: %3",
            &[
                &number(job, "queuePosition").to_string(),
                &number(job, "queueTotal").to_string(),
                name(job),
            ],
        )
    } else {
        name(job).into()
    }
}
fn verb(job: &Value, completed: bool) -> &'static str {
    match (text(job, "action"), completed) {
        ("uninstall", false) => "Removing %1",
        ("update", false) => "Updating %1",
        (_, false) => "Installing %1",
        ("uninstall", true) => "%1 removed",
        ("update", true) => "%1 updated",
        (_, true) => "%1 installed",
    }
}
fn html(value: &str) -> String {
    value
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&#39;")
}
fn presentation(job: &Value) -> Value {
    let indeterminate = flag(job, "progressIndeterminate");
    let downloading =
        flag(job, "hasDownload") && !flag(job, "downloadComplete") && job["phase"] == "download";
    json!({"title":tr_format(verb(job,false), &[&numbered(job)]),"completionTitle":tr_format(verb(job,true), &[&numbered(job)]),
        "message":if downloading{tr_format("%1 / %2 (%3)", &[text(job,"downloadedSize"),text(job,"downloadTotalSize"),text(job,"downloadSpeed")])}else{crate::i18n::job_status(text(job,"status"))},
        "totalBytes":if indeterminate{0}else{number(job,"downloadTotalBytes")},"receivedBytes":if indeterminate{0}else{number(job,"receivedBytes")},"speed":if indeterminate{0}else{number(job,"downloadSpeedBytes")},
        "percent":if indeterminate{0}else{progress::percentage(job["progress"].as_f64().unwrap_or(0.0))},"indeterminate":indeterminate,"failed":flag(job,"failed"),"error":text(job,"error")})
}
impl Background {
    pub fn synchronize(
        &mut self,
        jobs: &[Value],
        review: &Value,
        work_pending: bool,
    ) -> Vec<Value> {
        if !self.enabled {
            return vec![];
        }
        let mut commands = vec![];
        let by_index: HashMap<_, _> = jobs.iter().map(|job| (number(job, "index"), job)).collect();
        let active: Vec<_> = jobs.iter().filter(|job| flag(job, "active")).collect();
        let transactions = active
            .iter()
            .any(|job| job["action"] != "uninstall" || flag(job, "removalConfirmed"));
        let batch = active
            .iter()
            .map(|job| number(job, "queueBatch"))
            .max()
            .unwrap_or(0);
        if batch != 0 && batch != self.batch {
            self.batch = batch;
            self.batch_jobs.clear();
            self.reported = false;
        }
        for job in jobs {
            if self.batch != 0 && number(job, "queueBatch") == self.batch {
                // Completion summaries need no plans, permission metadata or
                // per-operation progress. Do not retain another full queue.
                self.batch_jobs.insert(
                    number(job, "index"),
                    json!({
                        "id":job["id"], "name":job["name"], "action":job["action"],
                        "active":flag(job,"active"), "failed":flag(job,"failed"),
                        "cancelled":flag(job,"cancelled")
                    }),
                );
            }
        }
        let mut finished = !self.reported && !self.batch_jobs.is_empty();
        for (index, job) in &mut self.batch_jobs {
            if flag(job, "active") && !by_index.contains_key(index) {
                job["active"] = false.into();
                job["cancelled"] = true.into();
            }
            if flag(job, "active") {
                finished = false;
            }
        }
        commands.push(json!({"kind":"power","active":transactions}));
        for (index, registered) in self.proxies.clone() {
            let job = by_index.get(&index).copied();
            if job.is_none_or(|job| !flag(job, "active")) {
                let discard = !registered
                    || job.is_none_or(|job| flag(job, "cancelled"))
                    || self.batch_jobs.len() > 1;
                commands.push(json!({"kind":"finish","index":index,"discard":discard,"data":job.map(presentation)}));
                self.proxies.remove(&index);
            } else if registered && !self.closed {
                commands.push(json!({"kind":"detach","index":index}));
                self.proxies.insert(index, false);
            }
        }
        for job in active.iter().filter(|job| !flag(job, "queued")) {
            let index = number(job, "index");
            if let std::collections::btree_map::Entry::Vacant(entry) = self.proxies.entry(index) {
                entry.insert(false);
                commands.push(json!({"kind":"create","index":index}));
            }
            if self.closed && !self.proxies[&index] {
                commands.push(json!({"kind":"register","index":index}));
                self.proxies.insert(index, true);
            }
            commands.push(json!({"kind":"update","index":index,"data":presentation(job)}));
        }
        commands.push(json!({"kind":"idle","active":self.closed&&!work_pending}));
        let confirmation = review.as_object().is_some_and(|review| !review.is_empty());
        commands.push(json!({"kind":"tray","visible":self.closed&&!active.is_empty(),"message":if confirmation{tr("Confirmation needed - open App Center to continue")}else{tr_format("App operations in progress: %1", &[&active.len().to_string()])}}));
        if finished {
            self.reported = true;
            if self.closed && self.batch_jobs.len() > 1 {
                let failed = self.batch_jobs.values().any(|job| flag(job, "failed"));
                let mut lines = vec![];
                for job in self.batch_jobs.values() {
                    let result = if flag(job, "cancelled") {
                        "Cancelled"
                    } else if flag(job, "failed") {
                        "Failed"
                    } else {
                        match text(job, "action") {
                            "uninstall" => "Removed",
                            "update" => "Updated",
                            _ => "Installed",
                        }
                    };
                    lines.push(html(&tr_format(
                        "%1. %2 - %3",
                        &[&(lines.len() + 1).to_string(), name(job), &tr(result)],
                    )));
                }
                commands.push(json!({"kind":"summary","title":tr(if failed{"App queue finished with errors"}else{"App queue complete"}),"body":lines.join("\n"),"timeout":5000}));
            }
            self.batch_jobs.clear();
            self.batch = 0;
        }
        commands
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    fn job(index: u64) -> Value {
        json!({"index":index,"id":format!("a.b.App{index}"),"name":"<App>","action":"install","active":true,"queued":false,"queueBatch":1,"queuePosition":index+1,"queueTotal":2})
    }
    #[test]
    fn native_progress_matches_byte_fraction_and_clears_unknown_deployment_percent() {
        let mut job = job(0);
        job["progress"] = (54.0 / 200.0).into();
        job["downloadTotalBytes"] = 200.into();
        job["receivedBytes"] = 54.into();
        let downloading = presentation(&job);
        assert_eq!(downloading["percent"], 27);
        assert_eq!(downloading["receivedBytes"], 54);
        job["progressIndeterminate"] = true.into();
        job["status"] = "Installing…".into();
        let installing = presentation(&job);
        assert_eq!(installing["percent"], 0);
        assert_eq!(installing["totalBytes"], 0);
        assert_eq!(installing["receivedBytes"], 0);
        assert_eq!(installing["message"], "Installing…");
    }
    #[test]
    fn reopen_detaches_and_reclose_reregisters_without_restarting_jobs() {
        let mut state = Background {
            enabled: true,
            ..Default::default()
        };
        let jobs = [job(0)];
        let first = state.synchronize(&jobs, &json!({}), true);
        assert!(first.iter().any(|c| c["kind"] == "create"));
        assert!(!first.iter().any(|c| c["kind"] == "register"));
        state.closed = true;
        let closed = state.synchronize(&jobs, &json!({}), true);
        assert!(closed.iter().any(|c| c["kind"] == "register"));
        state.closed = false;
        assert!(state
            .synchronize(&jobs, &json!({}), true)
            .iter()
            .any(|c| c["kind"] == "detach"));
        state.closed = true;
        let again = state.synchronize(&jobs, &json!({}), true);
        assert!(again.iter().any(|c| c["kind"] == "register"));
        assert!(!again.iter().any(|c| c["kind"] == "create"));
    }
    #[test]
    fn summaries_keep_cancelled_items_escape_markup_and_are_emitted_once() {
        let mut state = Background {
            enabled: true,
            closed: true,
            ..Default::default()
        };
        let mut complete = job(0);
        state.synchronize(&[complete.clone(), job(1)], &json!({}), true);
        complete["active"] = false.into();
        let commands = state.synchronize(&[complete.clone()], &json!({}), false);
        let summary = commands.iter().find(|c| c["kind"] == "summary").unwrap();
        assert_eq!(
            summary["body"],
            "1. &lt;App&gt; - Installed\n2. &lt;App&gt; - Cancelled"
        );
        assert_eq!(summary["timeout"], 5000);
        assert!(!state
            .synchronize(&[complete], &json!({}), false)
            .iter()
            .any(|c| c["kind"] == "summary"));
    }
    #[test]
    fn unconfirmed_removal_does_not_inhibit_sleep() {
        let mut state = Background {
            enabled: true,
            ..Default::default()
        };
        let mut removal = job(0);
        removal["action"] = "uninstall".into();
        removal["queued"] = true.into();
        let commands = state.synchronize(&[removal], &json!({}), true);
        assert!(commands
            .iter()
            .any(|c| c["kind"] == "power" && c["active"] == false));
    }
}
