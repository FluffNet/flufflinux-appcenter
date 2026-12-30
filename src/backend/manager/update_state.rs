use super::*;
impl Manager {
    pub(super) fn discard_updates(&mut self) {
        if self.jobs.iter().any(|job| job["action"] == "update" && flag(job, "active")) {
            return;
        }
        self.cancel_updates();
        self.merge("updates", json!({"state":"idle","items":[],"status":"","error":"",
            "skipped":[],"progress":0,"target":"","phase":""}));
    }
    pub(super) fn check_updates(&mut self) {
        if self.stopping || self.properties["updates"]["state"]=="checking" { return; }
        self.merge("updates",json!({"state":"checking","waitingStartup":true,"groupExtensions":true,"extensions":[],"progress":0,"phase":"inventory","target":"","items":[],"error":"","skipped":[],"status":"Checking for app updates…"}));
        self.start_pending_update_check();
    }
    pub(super) fn start_pending_update_check(&mut self) {
        if self.stopping || self.properties["updates"]["state"]!="checking" || !flag(&self.properties["updates"],"waitingStartup")
            || self.busy() || self.catalog_work_pending() { return; }
        self.merge("updates",json!({"waitingStartup":false}));
        self.update_sources_changed = false;
        self.worker(
            "updates",
            "--updates-worker",
            json!({"restoreSystemFlathub":true}),
            180000,
            16 * 1024 * 1024,
            true,
            json!({"result":false}),
        );
    }
    pub(super) fn cancel_updates(&mut self) {
        if self.properties["updates"]["state"] != "checking" {
            return;
        }
        self.merge("updates", json!({"state":"cancelled","waitingStartup":false,"items":[]}));
        self.transport("updates", "kill", json!({}));
    }
    pub(super) fn select_update(&mut self, key: Option<&str>, selected: bool) {
        if self.properties["updates"]["state"] != "ready" || self.busy() {
            return;
        }
        let mut items = rows(&self.properties["updateItems"]).to_vec();
        for row in &mut items {
            if !extensions::is_extension(row) && key.is_none_or(|key| text(row, "key") == key) {
                row["selected"] = selected.into();
            }
        }
        extensions::select(&mut items);
        let mut patch=json!({"items":items});
        if items.iter().any(extensions::is_extension) || self.properties["updates"]["extensions"].is_array() {
            patch["extensions"]=extensions::snapshot(&items);
        }
        self.merge("updates", patch);
    }
    pub(super) fn install_updates(&mut self) {
        if self.properties["updates"]["state"] != "ready" || self.stopping {
            return;
        }
        let selected = extensions::requests(rows(&self.properties["updateItems"]));
        for mut row in selected {
            row["action"] = "update".into();
            row["waitingStartup"] = self.catalog_work_pending().into();
            self.enqueue_request(row);
        }
        self.publish_jobs();
        self.start_next();
    }
    pub(super) fn update_message(&mut self, message: &Value) {
        if self.properties["updates"]["state"] != "checking" {
            return;
        }
        match text(message, "type") {
            "scan-progress" => {
                if let Some(percent) = message["progress"].as_u64() {
                    let percent = percent.min(99).max(number(&self.properties["updates"], "progress"));
                    self.merge("updates", json!({"progress":percent,
                        "phase":message["phase"],"target":message["target"]}));
                }
            }
            "status" => self.merge("updates", json!({"status":message["message"]})),
            "sources" => {
                self.update_sources_changed = true;
                self.set("repositories", message["sources"].clone());
            }
            "updates" => {
                self.tasks.get_mut("updates").unwrap().context["result"] = true.into();
                let mut items = rows(&message["updates"]).to_vec();
                for row in &mut items {
                    row["icon"] = self.metadata(text(row, "id"))["icon"].clone();
                    row["selected"] = true.into();
                }
                items.sort_by(|a, b| {
                    flag(a, "runtime").cmp(&flag(b, "runtime")).then_with(|| {
                        glib::CollationKey::from(text(a, "name"))
                            .cmp(&glib::CollationKey::from(text(b, "name")))
                    })
                });
                let errors = rows(&message["errors"])
                    .iter()
                    .filter_map(Value::as_str)
                    .collect::<Vec<_>>()
                    .join("\n");
                self.merge("updates",json!({"groupExtensions":true,"extensions":extensions::snapshot(&items),"items":items,"error":errors,"skipped":message["skipped"],"lastChecked":date_label(text(message,"checkedAt"))}));
            }
            _ => {}
        }
    }
    pub(super) fn updates_finished(&mut self, result: bool, event: &Value) {
        // The result marker is captured before the transport removes its task.
        if self.properties["updates"]["state"] == "checking" {
            if success(event) && result {
                self.merge("updates", json!({"state":"ready","progress":100,"phase":"complete","target":""}));
            } else {
                self.merge("updates",json!({"state":"error","items":[],"error":if flag(event,"timedOut"){"Checking for app updates timed out. Try again."}else{"Could not finish checking for app updates. Try again."}}));
            }
        }
        if self.update_sources_changed {
            self.update_sources_changed = false;
            self.reload_catalog(false);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn update_check_waits_for_catalog_then_starts_once(){
        let mut manager=Manager::new(vec![]);manager.catalog.pending=true;
        manager.check_updates();manager.check_updates();
        assert_eq!(manager.properties["updates"]["state"],"checking");assert!(flag(&manager.properties["updates"],"waitingStartup"));
        assert!(!manager.tasks.contains_key("updates"));manager.catalog.pending=false;
        manager.start_pending_update_check();let serial=manager.tasks["updates"].serial;
        manager.start_pending_update_check();assert_eq!(manager.tasks["updates"].serial,serial);
    }
    #[test] fn cancelling_deferred_update_check_prevents_later_start(){
        let mut manager=Manager::new(vec![]);manager.catalog.pending=true;manager.check_updates();manager.cancel_updates();
        manager.catalog.pending=false;manager.start_pending_update_check();assert!(!manager.tasks.contains_key("updates"));
        assert_eq!(manager.properties["updates"]["state"],"cancelled");
    }
    #[test]
    fn leaving_unused_scan_discards_results_but_keeps_a_started_batch() {
        let mut manager = Manager::new(vec![]);
        manager.merge("updates", json!({"state":"ready","items":[{"key":"one"}]}));
        manager.discard_updates();
        assert_eq!(manager.properties["updates"]["state"], "idle");
        assert!(rows(&manager.properties["updateItems"]).is_empty());
        manager.merge("updates", json!({"state":"ready","items":[{"key":"one"}]}));
        manager.jobs = vec![json!({"action":"update","active":true,"queued":true})];
        manager.discard_updates();
        assert_eq!(manager.properties["updates"]["state"], "ready");
        assert_eq!(rows(&manager.properties["updateItems"]).len(), 1);
    }

    #[test]
    fn scan_progress_is_monotonic_and_only_a_finished_result_reaches_one_hundred() {
        let mut manager = Manager::new(vec![]);
        manager.check_updates();
        assert_eq!(manager.properties["updates"]["progress"], 0);
        for (input, expected) in [(12, 12), (8, 12), (100, 99), (999, 99)] {
            manager.update_message(&json!({"type":"scan-progress","progress":input,
                "phase":"metadata","target":"flathub"}));
            assert_eq!(manager.properties["updates"]["progress"], expected);
            assert!(rows(&manager.properties["updateItems"]).is_empty());
        }
        manager.updates_finished(false, &json!({"timedOut":true,"code":1}));
        assert_eq!(manager.properties["updates"]["state"], "error");
        assert_eq!(manager.properties["updates"]["progress"], 99);
        manager.tasks.remove("updates");
        manager.check_updates();
        assert_eq!(manager.properties["updates"]["progress"], 0);
        manager.update_message(&json!({"type":"scan-progress","progress":47,"phase":"plan","target":"App"}));
        manager.cancel_updates();
        manager.update_message(&json!({"type":"scan-progress","progress":90}));
        assert_eq!(manager.properties["updates"]["progress"], 47);
        manager.tasks.remove("updates");
        manager.check_updates();
        manager.updates_finished(true, &json!({"code":0}));
        assert_eq!(manager.properties["updates"]["state"], "ready");
        assert_eq!(manager.properties["updates"]["progress"], 100);
    }

    #[test]
    fn status_merge_preserves_update_items_and_skips_unchanged_notifications() {
        let mut manager = Manager::new(vec![]);
        let items = json!([{"id":"org.example.App","plan":[{"downloadBytes":1000}]}]);
        manager.merge(
            "updates",
            json!({"state":"ready","items":items,"lastUpdated":"today"}),
        );
        manager.initial();
        // The unchanged items allocation must survive both a no-op and a
        // status-only update, instead of deep-cloning the entire property.
        let original = manager.properties["updateItems"]
            .as_array()
            .unwrap()
            .as_ptr();
        manager.merge("updates", json!({"lastUpdated":"today"}));
        assert!(!manager.dirty.contains_key("updates"));
        manager.merge("updates", json!({"lastUpdated":"tomorrow"}));
        assert_eq!(
            manager.properties["updateItems"]
                .as_array()
                .unwrap()
                .as_ptr(),
            original
        );
        assert!(manager.dirty["updates"].get("items").is_none());
        assert!(!manager.dirty.contains_key("updateItems"));
        assert_eq!(manager.dirty["updates"]["lastUpdated"], "tomorrow");
    }

    #[test]
    fn update_selection_and_removal_only_transport_changed_rows() {
        let mut manager = Manager::new(vec![]);
        manager.merge(
            "updates",
            json!({"state":"ready","items":[
                {"key":"user:one","selected":true,"plan":[{"ref":"one"}]},
                {"key":"system:two","selected":true,"plan":[{"ref":"two"}]}
            ]}),
        );
        manager.initial();
        let reply = manager.dispatch("selectUpdate", &json!(["user:one", false]));
        assert!(reply["state"].get("updates").is_none());
        assert!(reply["state"].get("updateItems").is_none());
        assert_eq!(reply["rows"]["updateItems"].as_object().unwrap().len(), 1);
        assert_eq!(reply["rows"]["updateItems"]["0"]["selected"], false);
        manager.merge(
            "updates",
            json!({"items":[manager.properties["updateItems"][1]]}),
        );
        let reply = manager.finish_envelope(Value::Null);
        assert!(reply["state"].get("updateItems").is_none());
        assert_eq!(reply["rows"]["updateItems"], json!({"removed":[0]}));
        assert_eq!(manager.properties["updateItems"][0]["key"], "system:two");
        // A second edit in one envelope must not mix old and new row indices.
        manager.merge("updates", json!({"items":[]}));
        manager.merge("updates", json!({"items":[{"key":"user:new"}]}));
        let reply = manager.initial();
        assert!(reply["rows"].get("updateItems").is_none());
        assert_eq!(reply["state"]["updateItems"][0]["key"], "user:new");
    }

    #[test]
    fn repeated_large_batches_release_requests_tasks_and_cleared_history() {
        let mut manager = Manager::new(vec![]);
        manager.initial();
        for batch in 0..5 {
            let items: Vec<_> = (0..200)
                .map(|index| {
                    json!({
                        "id":format!("org.example.App{index}"),"key":format!("user:{index}"),
                        "installation":"user","selected":true,
                        "plan":[{"ref":format!("app/org.example.App{index}/x86_64/stable"),
                            "commit":"a".repeat(64),"downloadBytes":1000}]
                    })
                })
                .collect();
            manager.merge("updates", json!({"state":"ready","items":items}));
            manager.dispatch("installSelectedUpdates", &json!([]));
            // Desktop subprocesses are simulated, never run by this state test.
            manager.tasks.insert("desktop".into(), Task::default());
            for index in 0..200 {
                let serial = manager.tasks["install"].serial;
                for progress in [0.1, 0.5, 0.9] {
                    let line = json!({"type":"operation","ref":format!("app/org.example.App{index}/x86_64/stable"),
                        "progress":progress,"phase":"download","downloadProgress":progress,"receivedBytes":500}).to_string();
                    manager.dispatch(
                        "event",
                        &json!([{"kind":"line","role":"install","serial":serial,"line":line}]),
                    );
                }
                let result = match index % 4 {
                    0 => json!({"type":"result","success":true}),
                    1 => json!({"type":"result","success":false,"cancelled":true}),
                    _ => json!({"type":"result","success":false,"error":"fixture failure"}),
                };
                // Every fourth job simulates an abrupt worker death, no result.
                if index % 4 != 3 {
                    manager.dispatch("event", &json!([{"kind":"line","role":"install","serial":serial,"line":result.to_string()}]));
                }
                manager.dispatch(
                    "event",
                    &json!([{"kind":"finished","role":"install","serial":serial,"code":1}]),
                );
                manager.dispatch("startNext", &json!([]));
                assert!(manager.requests[index].is_null());
                assert!(
                    manager.tasks.len() <= 2,
                    "worker tasks grew in batch {batch}"
                );
            }
            assert!(!manager.jobs.iter().any(|job| flag(job, "active")));
            manager.dispatch("clearDownloadHistory", &json!([]));
            assert!(manager.jobs.is_empty() && manager.requests.is_empty());
            assert!(manager.retry_requests.is_empty());
            assert!(rows(&manager.properties["jobs"]).is_empty());
            assert!(manager.reviews.is_empty());
            manager.tasks.clear();
            manager.desktop_again = false;
        }
    }

    #[test]
    fn catalog_rebuild_waits_for_the_whole_queue_including_new_items_and_worker_exit() {
        let mut manager = Manager::new(vec![]);
        manager.initial();
        manager.catalog_after_queue = true;
        manager.jobs = vec![json!({"active":true})];
        manager.refresh_after_queue();
        assert!(!manager.tasks.contains_key("catalog"));
        manager.jobs.push(json!({"active":true}));
        manager.jobs[0]["active"] = false.into();
        manager.refresh_after_queue();
        assert!(!manager.tasks.contains_key("catalog"));
        manager.jobs[1]["active"] = false.into();
        manager.tasks.insert("install".into(), Task::default());
        manager.refresh_after_queue();
        assert!(!manager.tasks.contains_key("catalog"));
        manager.tasks.remove("install");
        manager.refresh_after_queue();
        assert!(manager.tasks.contains_key("catalog"));
        assert!(!manager.catalog_after_queue);
        let serial = manager.serial;
        manager.refresh_after_queue();
        assert_eq!(manager.serial, serial);
    }

    #[test]
    fn two_hundred_updates_publish_one_complete_batch_and_start_one_worker() {
        let mut manager = Manager::new(vec![]);
        manager.initial();
        let plan: Vec<_> = (0..12)
            .map(|index| {
                json!({
                    "ref":format!("runtime/org.example.Runtime{index}/x86_64/stable"),
                    "commit":"0123456789abcdef".repeat(4), "downloadBytes":100_000_000
                })
            })
            .collect();
        let items: Vec<_> = (0..200)
            .map(|index| {
                json!({
                    "id":format!("org.example.App{index}"), "key":format!("user:{index}"),
                    "installation":"user", "selected":true, "plan":plan
                })
            })
            .collect();
        manager.merge("updates", json!({"state":"ready","items":items}));
        let start = Instant::now();
        let reply = manager.dispatch("installSelectedUpdates", &json!([]));
        eprintln!("QUEUE_BATCH 200 updates: {:?}", start.elapsed());
        assert_eq!(rows(&reply["state"]["jobs"]).len(), 200);
        assert_eq!(manager.requests.len(), 200);
        assert_eq!(manager.jobs.len(), 200);
        for (index, job) in rows(&reply["state"]["jobs"]).iter().enumerate() {
            assert_eq!(number(job, "queuePosition"), index as u64 + 1);
            assert_eq!(number(job, "queueTotal"), 200);
            assert_eq!(flag(job, "queued"), index != 0);
        }
        assert_eq!(
            rows(&reply["commands"])
                .iter()
                .filter(|command| command["command"] == "start" && command["role"] == "install")
                .count(),
            1
        );
        // A second click while busy cannot enqueue the same selection again.
        manager.dispatch("installSelectedUpdates", &json!([]));
        assert_eq!(manager.jobs.len(), 200);
        let snapshot_bytes = reply.to_string().len();
        let serial = manager.tasks["install"].serial;
        let progress = manager.dispatch(
            "event",
            &json!([{"kind":"line","role":"install","serial":serial,
            "line":json!({"type":"status","status":"Downloading"}).to_string()}]),
        );
        assert!(progress["state"].get("jobs").is_none());
        assert_eq!(progress["rows"]["jobs"].as_object().unwrap().len(), 1);
        assert_eq!(progress["rows"]["jobs"]["0"]["status"], "Downloading");
        assert!(progress.to_string().len() * 40 < snapshot_bytes);
        // No-op status must not wake the QML queue or resend data.
        let unchanged = manager.dispatch(
            "event",
            &json!([{"kind":"line","role":"install","serial":serial,
            "line":json!({"type":"status","status":"Downloading"}).to_string()}]),
        );
        assert!(unchanged["rows"].get("jobs").is_none());
        // Removing a row switches to a complete snapshot with current indices.
        let removed = manager.dispatch("cancelJob", &json!([199]));
        assert_eq!(rows(&removed["state"]["jobs"]).len(), 199);
        assert!(removed["rows"].get("jobs").is_none());
    }
}
