use super::*;

use crate::i18n::job_status as localized_job_status;

// Keep full requests/operation state in Rust. QML needs only plan identities
// for matching updates and resolved transfer fields for shared download sizes.
// Never copy permission trees and arbitrary worker metadata on every tick.
fn display_job(job: &Value) -> Value {
    let mut shown: Map<String, Value> = job
        .as_object()
        .into_iter()
        .flatten()
        .filter(|(key, _)| !matches!(key.as_str(), "permissions" | "plan" | "operations"))
        .map(|(key, value)| (key.clone(), value.clone()))
        .collect();
    shown.insert("localizedStatus".into(), localized_job_status(text(job,"status")).into());
    for (key, fields) in [
        ("plan", &["ref", "commit"][..]),
        (
            "operations",
            &[
                "ref",
                "commit",
                "downloadBytes",
                "receivedBytes",
                "downloadProgress",
                "installedCommit",
                "action",
            ][..],
        ),
    ] {
        if let Some(operations) = job.get(key).and_then(Value::as_array) {
            shown.insert(
                key.into(),
                operations
                    .iter()
                    .map(|operation| {
                        Value::Object(
                            fields
                                .iter()
                                .filter_map(|field| {
                                    operation
                                        .get(*field)
                                        .map(|value| ((*field).into(), value.clone()))
                                })
                                .collect(),
                        )
                    })
                    .collect(),
            );
        }
    }
    shown.into()
}

impl Manager {
    pub(super) fn retry_job(&mut self, index: usize) {
        if self.stopping
            || self.tasks.contains_key("sources")
            || self.job_role(index).is_some()
            || !self.jobs.get(index).is_some_and(|job| {
                flag(job, "failed") && !flag(job, "active") && !flag(job, "hidden")
            })
        {
            return;
        }
        let Some(mut request) = self.retry_requests.get(&index).cloned() else {
            return;
        };
        if request["action"] == "update" {
            // An explicit Retry is a new request for this installed app through
            // its currently configured source. Do not retain obsolete commits
            // or require a full update scan after the user fixes that source.
            request["plan"] = json!([]);
            request.as_object_mut().unwrap().remove("sourceUrl");
        }
        if self.enqueue_request(request) {
            self.jobs[index]["hidden"] = true.into();
            self.retry_requests.remove(&index);
            self.release_finished_jobs();
            self.publish_jobs();
            self.start_next();
        }
    }
    fn remember_retry(&mut self, index: usize) {
        let request = &self.requests[index];
        if flag(request, "prepareOnly")
            || !matches!(text(request, "action"), "install" | "update" | "source")
            || !flag(&self.jobs[index], "failed")
        {
            return;
        }
        let mut compact = json!({});
        for key in [
            "action",
            "id",
            "key",
            "name",
            "developer",
            "icon",
            "installation",
            "flatpakRef",
            "targetRef",
            "remote",
            "sourceUrl",
            "source",
            "sourceReviewed",
            "addon",
            "extension",
            "extensionVersions",
            "oldVersion",
            "newVersion",
            "oldCommit",
            "commit",
            "scanPlan",
            "installedArch",
            "installedBranch",
        ] {
            if let Some(value) = request.get(key) {
                compact[key] = value.clone();
            }
        }
        if flag(request, "addon") {
            compact["parent"] = crate::backend::addons::compact_parent(&request["parent"]);
        }
        compact["plan"] = rows(&request["plan"])
            .iter()
            .map(|op| {
                let mut row = json!({});
                for key in [
                    "ref",
                    "action",
                    "commit",
                    "remote",
                    "sourceUrl",
                    "sourceKey",
                    "installedCommit",
                    "installedOrigin",
                ] {
                    if let Some(value) = op.get(key) {
                        row[key] = value.clone();
                    }
                }
                row
            })
            .collect::<Vec<_>>()
            .into();
        self.retry_requests.insert(index, compact);
        self.patch_job(index, json!({"canRetry":true}));
    }
    pub(super) fn publish_jobs(&mut self) {
        let mut totals = HashMap::new();
        let mut positions = HashMap::new();
        let mut visible = vec![];
        for job in &self.jobs {
            if !job.is_null() && !flag(job, "cancelled") && !flag(job, "prepareOnly") && !extensions::job_is_extension(job) {
                *totals.entry(number(job, "queueBatch")).or_insert(0u64) += 1;
            }
        }
        for item in &self.jobs {
            if item.is_null() || flag(item, "cancelled") || flag(item, "prepareOnly") {
                continue;
            }
            let batch = number(item, "queueBatch");
            let position = positions.entry(batch).or_insert(0u64);
            if !extensions::job_is_extension(item) { *position += 1; }
            if flag(item, "hidden") {
                continue;
            }
            let mut job = display_job(item);
            if extensions::job_is_extension(item) {
                let (completed,total)=extensions::counts(&self.jobs,batch);
                job["queuePosition"]=completed.into();job["queueTotal"]=total.into();
            } else {
                job["queuePosition"]=(*position).into();
                job["queueTotal"]=totals.get(&batch).copied().unwrap_or(0).into();
            }
            if !flag(&job, "addon") {
                job["icon"] = self
                    .catalog_app(text(&job, "id"))
                    .map(|app| app["icon"].clone())
                    .unwrap_or_else(|| job["id"].clone());
            }
            visible.push(job);
        }
        self.set_job_rows(visible);
        let status = self
            .jobs
            .iter()
            .find(|job| flag(job, "active") && flag(job, "prepareOnly"))
            .map(|job| {
                if flag(job, "queued") {
                    "Waiting to check software source…"
                } else if job["status"] == "Waiting for confirmation" {
                    "Waiting for source confirmation…"
                } else {
                    "Checking software source…"
                }
            })
            .unwrap_or("");
        self.set("sourceInputStatus", status.into());
    }
    fn patch_job(&mut self, index: usize, patch: Value) {
        let Some(job) = self.jobs.get_mut(index) else {
            return;
        };
        if patch.as_object().is_some_and(|fields| {
            fields
                .iter()
                .all(|(key, value)| job.get(key) == Some(value))
        }) {
            return;
        }
        let membership_changed = ["cancelled", "hidden", "prepareOnly", "queueBatch", "index"]
            .iter()
            .any(|key| patch.get(*key).is_some_and(|value| job[*key] != *value));
        merge(job, &patch);
        if !membership_changed
            && !flag(job, "prepareOnly")
            && !flag(job, "hidden")
            && !flag(job, "cancelled")
        {
            if let Some(row) = rows(&self.properties["jobs"])
                .iter()
                .position(|shown| number(shown, "index") == index as u64)
            {
                // Preserve presentation-only fields; only this row changed.
                // Cloning every other job here dominated allocation profiles.
                let mut shown = display_job(job);
                for key in ["queuePosition", "queueTotal"] {
                    shown[key] = self.properties["jobs"][row][key].clone();
                }
                if extensions::job_is_extension(&shown) {
                    let (completed,total)=extensions::counts(&self.jobs,number(&shown,"queueBatch"));
                    shown["queuePosition"]=completed.into();shown["queueTotal"]=total.into();
                }
                if !flag(&shown, "addon") {
                    shown["icon"] = if shown["id"] != self.properties["jobs"][row]["id"]
                        || flag(&self.properties["jobs"][row], "addon")
                    {
                        self.catalog_app(text(&shown, "id"))
                            .map(|app| app["icon"].clone())
                            .unwrap_or_else(|| shown["id"].clone())
                    } else {
                        self.properties["jobs"][row]["icon"].clone()
                    };
                }
                if self.properties["jobs"][row] == shown {
                    return;
                }
                self.properties["jobs"][row] = shown.clone();
                if let Some(snapshot) = self.dirty.get_mut("jobs") {
                    snapshot[row] = shown;
                } else {
                    self.row_changes.entry("jobs").or_insert_with(|| json!({}))[row.to_string()] =
                        shown;
                }
                return;
            }
        }
        self.publish_jobs();
    }
    pub(super) fn enqueue(&mut self, request: Value) {
        if self.enqueue_request(request) {
            self.publish_jobs();
            self.start_next();
        }
    }
    // Batch callers publish once, after all selections have been validated.
    // Do not rebuild/copy the growing queue for every selected update.
    pub(super) fn enqueue_request(&mut self, mut request: Value) -> bool {
        if request["action"] == "update" {
            let known=request.get("extensionVersions").filter(|value| value.is_array())
                .unwrap_or(&self.properties["updates"]["extensions"]);
            if !rows(&request["plan"]).is_empty() {
                request["extensionVersions"]=extensions::history(&request,rows(known));
            }
            // The resolved plan can shrink after earlier jobs deploy shared
            // runtimes. Keep the original scan identity separate so Updates
            // can still attach the live job and distinguish later scans.
            request["scanPlan"] = rows(request.get("scanPlan").unwrap_or(&request["plan"]))
                .iter()
                .map(|op| json!({"ref":op["ref"],"commit":op["commit"]}))
                .collect::<Vec<_>>()
                .into();
        }
        let id = app_id(&request).to_owned();
        if request["action"] != "update" {
            request["id"] = id.clone().into();
        }
        if self.jobs.iter().any(|job| {
            flag(job, "active")
                && ((!id.is_empty()
                    && app_id(job) == id
                    && (request["action"] != "update"
                        || job["action"] != "update"
                        || job["key"] == request["key"]))
                    || (id.is_empty() && job["source"] == request["source"]))
        }) {
            return false;
        }
        if !flag(&request, "prepareOnly") {
            self.replace_recovered(&request);
            request["recoveryId"] = format!(
                "{}:{}:{}",
                std::process::id(),
                chrono::Utc::now().timestamp_nanos_opt().unwrap_or_default(),
                self.jobs.len()
            )
            .into();
            if !self
                .jobs
                .iter()
                .any(|job| flag(job, "active") && !flag(job, "prepareOnly"))
            {
                self.batch += 1;
            }
            request["queueBatch"] = self.batch.into();
        }
        // Reuse released slots. Live indices remain stable for delegates,
        // worker replies and confirmation dialogs.
        let index = if flag(&request, "prepareOnly") {
            self.jobs
                .iter()
                .position(Value::is_null)
                .unwrap_or(self.jobs.len())
        } else {
            self.jobs.len()
        };
        let removing = request["action"] == "uninstall";
        merge(
            &mut request,
            &json!({"active":true,"failed":false,"progress":0,"queued":true,"status":"Queued","operations":[],"index":index}),
        );
        if removing {
            request["removalConfirmed"] = false.into();
        }
        if index == self.jobs.len() {
            self.requests.push(request.clone());
            self.jobs.push(request.clone());
        } else {
            self.requests[index] = request.clone();
            self.jobs[index] = request.clone();
        }
        if !flag(&request, "prepareOnly") {
            self.queue_changed();
        }
        if removing {
            let name = text(&request, "name");
            let message_key = if flag(&request, "addon") {
                "Only %1 will be removed. The parent app and its data will be kept."
            } else if request["installation"] != "user" {
                "If you proceed, %1 will be removed for all users, and its app data for this account will be deleted."
            } else {
                "If you proceed, %1 and its app data will be removed."
            };
            self.queue_review(json!({"localRemoval":true,"kind":"transaction","removing":true,"appId":id,"operations":[],"title":format!("Uninstall {name}?"),"titleKey":"Uninstall %1?","message":message_key.replace("%1",name),"messageKey":message_key,"textArguments":[name]}),index);
        }
        true
    }
    pub(super) fn start_next(&mut self) {
        if self.stopping
            || self.tasks.contains_key("sources")
            || self.tasks.contains_key("updates")
            || (self.catalog.background_refresh && self.tasks.contains_key("catalog"))
        {
            return;
        }
        for index in 0..self.jobs.len() {
            if flag(&self.jobs[index],"active") && flag(&self.jobs[index],"waitingStartup") {
                if self.catalog_work_pending() || (self.jobs[index]["action"]=="install" && flag(&self.properties,"installedLoading")) { continue; }
                // The installed inventory may have been unknown when clicked.
                // An app already present needs no duplicate transaction.
                if self.jobs[index]["action"]=="install" && rows(&self.properties["installedApps"]).iter().any(|app|app_id(app)==app_id(&self.jobs[index])) {
                    self.patch_job(index,json!({"waitingStartup":false,"active":false,"queued":false,"progress":1,"status":"Complete"}));
                    self.requests[index]=Value::Null;
                    self.queue_changed();
                    continue;
                }
                self.requests[index]["waitingStartup"]=false.into();
                self.patch_job(index,json!({"waitingStartup":false}));
            }
            let job = &self.jobs[index];
            if !flag(job, "active") {
                continue;
            }
            if !flag(job, "prepareOnly") && !self.queue_saved() {
                continue;
            }
            let removing = job["action"] == "uninstall";
            if removing && !flag(job, "removalConfirmed") {
                continue;
            }
            let role = if removing { "remove" } else { "install" };
            if self.tasks.contains_key(role) {
                continue;
            }
            if !removing {
                self.rate = Default::default();
                self.clock = Instant::now();
                self.command(json!({"command":"timer","action":"downloadTick","interval":500}));
            }
            self.patch_job(index,json!({"queued":false,"status":if removing{"Uninstalling…"}else{"Preparing…"},"downloadSpeed":progress::DownloadRate::display(0.0)}));
            self.worker(
                role,
                "--transaction-worker",
                self.requests[index].clone(),
                0,
                16 * 1024 * 1024,
                true,
                json!({"index":index,"result":false}),
            );
        }
        if self.source_refresh_pending && !self.busy() {
            self.source_refresh_pending = false;
            self.source_operation(json!({"operation":"refresh"}));
        }
    }
    fn queue_review(&mut self, mut review: Value, index: usize) {
        self.review_token += 1;
        review["workerToken"] = review["token"].clone();
        review["token"] = self.review_token.into();
        review["jobIndex"] = index.into();
        self.reviews.push_back(review);
        self.show_review();
    }
    pub(super) fn show_review(&mut self) {
        if self.stopping
            || self.properties["review"]
                .as_object()
                .is_some_and(|map| !map.is_empty())
        {
            return;
        }
        while let Some(review) = self.reviews.pop_front() {
            if self
                .jobs
                .get(number(&review, "jobIndex") as usize)
                .is_some_and(|job| flag(job, "active"))
            {
                self.set("review", review);
                return;
            }
        }
    }
    fn clear_reviews(&mut self, index: usize) {
        self.reviews
            .retain(|review| number(review, "jobIndex") as usize != index);
        if self.properties["review"].get("jobIndex").is_some()
            && number(&self.properties["review"], "jobIndex") as usize == index
        {
            self.set("review", json!({}));
        }
        self.defer("showNextReview");
    }
    fn job_role(&self, index: usize) -> Option<&'static str> {
        ["install", "remove"].into_iter().find(|role| {
            self.tasks
                .get(*role)
                .is_some_and(|task| number(&task.context, "index") as usize == index)
        })
    }
    pub(super) fn answer_review(&mut self, token: u64, accept: bool) {
        let review = self.properties["review"].clone();
        if token == 0 || number(&review, "token") != token {
            return;
        }
        let index = number(&review, "jobIndex") as usize;
        if index >= self.jobs.len() {
            return;
        }
        self.clear_reviews(index);
        if flag(&review, "localRemoval") {
            if accept {
                self.requests[index]["removalConfirmed"] = true.into();
                self.patch_job(index, json!({"removalConfirmed":true,"status":"Pending…"}));
                self.start_next();
            } else {
                self.patch_job(
                    index,
                    json!({"active":false,"queued":false,"cancelled":true,"status":""}),
                );
                self.queue_changed();
                self.release_finished_jobs();
            }
            return;
        }
        if let Some(role) = self.job_role(index) {
            let mut patch = json!({"status":if accept{"Working…"}else{"Cancelling…"}});
            if flag(&review, "removing") {
                patch["removalConfirmed"] = accept.into();
            }
            self.patch_job(index, patch);
            self.transport(role,"write",json!({"data":format!("{}\n",json!({"token":review["workerToken"],"accept":accept}))}));
        }
    }
    pub(super) fn cancel_job(&mut self, index: usize) {
        if !self.jobs.get(index).is_some_and(|job| flag(job, "active")) {
            return;
        }
        self.mark_cancelled(index);
        self.publish_jobs();
        if !flag(&self.jobs[index], "prepareOnly") {
            self.queue_changed();
        }
        self.release_finished_jobs();
    }
    pub(super) fn cancel_downloads(&mut self, batch: u64) {
        // Match the Queue page, including grouped extensions. Uninstalls and
        // local file previews can run alongside downloads in the same session.
        let mut changed = false;
        for index in 0..self.jobs.len() {
            let job = &self.jobs[index];
            if flag(job, "active")
                && !flag(job, "prepareOnly")
                && !flag(job, "hidden")
                && job["action"] != "uninstall"
                && job["queueBatch"] == batch
            {
                self.mark_cancelled(index);
                changed = true;
            }
        }
        // Publish and save once, even for large update batches.
        if changed {
            self.publish_jobs();
            self.queue_changed();
            self.release_finished_jobs();
        }
    }
    fn mark_cancelled(&mut self, index: usize) {
        let running = self.job_role(index);
        if let Some(role) = running {
            if role == "install" {
                self.command(json!({"command":"timer","action":"downloadTick","interval":0}));
            }
            self.transport(role, "write", json!({"data":"{\"cancel\":true}\n"}));
            self.transport(role, "close", json!({}));
            self.transport(role, "deadline", json!({"timeout":250}));
        }
        merge(&mut self.jobs[index], &json!({
            "active": false, "queued": false, "cancelled": true,
            "status": "", "cancelling": running.is_some()
        }));
        if running.is_some() || self.jobs[index]["action"] == "uninstall" {
            self.clear_reviews(index);
        }
    }
    pub(super) fn cancel_all(&mut self) {
        self.cancel_updates();
        self.pending_inputs.clear();
        for index in 0..self.jobs.len() {
            self.cancel_job(index);
        }
        self.transport("sources", "write", json!({"data":"{\"cancel\":true}\n"}));
        self.transport("sources", "close", json!({}));
        self.transport("sources", "deadline", json!({"timeout":1000}));
    }
    fn rate_values(&mut self, job: &Value) -> Value {
        let rate = self.rate.sample(
            self.clock.elapsed().as_millis() as u64,
            number(job, "receivedBytes"),
            job["phase"] == "download" && !flag(job, "downloadComplete"),
        );
        json!({"downloadSpeed":progress::DownloadRate::display(rate),"downloadSpeedBytes":rate})
    }
    pub(super) fn download_tick(&mut self) {
        if let Some(task) = self.tasks.get("install") {
            if flag(&task.context, "result") {
                return;
            }
            let index = number(&task.context, "index") as usize;
            let job = self.jobs[index].clone();
            let patch = self.rate_values(&job);
            if job["downloadSpeed"] != patch["downloadSpeed"] {
                self.patch_job(index, patch);
            }
        }
    }
    pub(super) fn job_message(&mut self, role: &str, message: &Value) {
        let Some(task) = self.tasks.get(role) else {
            return;
        };
        let index = number(&task.context, "index") as usize;
        if flag(&self.jobs[index], "cancelling")
            && !matches!(text(message, "type"), "result" | "updated")
        {
            return;
        }
        match text(message, "type") {
            "updated" => {
                if !flag(message, "historySaved") {
                    self.error("The app updated, but its last-update date could not be saved.");
                }
                // job_finished refreshes installed deployments after the
                // desktop caches, including partially successful transactions.
                // Do not also scan/republish the entire installed list for
                // every operation-done message just before that refresh.
            }
            "review" => {
                let mut patch = json!({"status":"Waiting for confirmation"});
                if !rows(&message["operations"]).is_empty() {
                    patch["operations"] = message["operations"].clone();
                }
                self.patch_job(index, patch);
                self.queue_review(message.clone(), index);
            }
            "identity" => {
                let id = text(message, "appId");
                if !id.is_empty() && !flag(&self.jobs[index], "addon") {
                    self.patch_job(index, json!({"id":id,"name":self.metadata(id)["name"]}));
                }
            }
            "plan" => {
                let operations = rows(&message["operations"]);
                let mut patch = progress::stages(operations, "preparing");
                patch["operations"] = message["operations"].clone();
                if self.jobs[index]["action"] == "update" {
                    self.requests[index]["plan"] = message["operations"].clone();
                    patch["plan"] = message["operations"].clone();
                    let known=self.jobs[index]["extensionVersions"].clone();
                    patch["extensionVersions"]=extensions::history(&self.requests[index],rows(&known));
                    if !text(message, "targetRef").is_empty() {
                        self.requests[index]["targetRef"] = message["targetRef"].clone();
                        patch["targetRef"] = message["targetRef"].clone();
                    }
                }
                self.patch_job(index, patch);
                if !flag(&self.jobs[index], "prepareOnly") {
                    self.queue_changed();
                }
                let id = text(message, "appId");
                let request = self.requests[index].clone();
                if flag(&request, "prepareOnly") && !id.is_empty() {
                    let mut prepared = request.clone();
                    for op in operations {
                        if text(op, "ref").starts_with("app/") {
                            prepared["flatpakRef"] = op["ref"].clone();
                            prepared["remote"] = op["remote"].clone();
                        }
                    }
                    let mut app = if app_id(&message["app"]) == id {
                        // A skipped operation (already installed) is absent from
                        // the download plan but still has resolved preview identity.
                        prepared["flatpakRef"] = message["app"]["flatpakRef"].clone();
                        prepared["remote"] = message["app"]["remote"].clone();
                        message["app"].clone()
                    } else {
                        self.metadata(id)
                    };
                    prepared["sourceUrl"] = app["sourceUrl"].clone();
                    prepared["previewPermissions"] = message["permissions"].clone();
                    let mut sizes = json!({});
                    for key in [
                        "state",
                        "appBytes",
                        "appSize",
                        "totalBytes",
                        "totalSize",
                        "sizeError",
                    ] {
                        if let Some(value) = message.get(key) {
                            sizes[key] = value.clone();
                        }
                    }
                    prepared["previewSizes"] = sizes;
                    app["localSource"] = request["source"].clone();
                    // A preview is not an installed app. Keep installation scope
                    // in the request only, or permissions would query flatpak info.
                    app.as_object_mut().unwrap().remove("installation");
                    app["flatpakRef"] = prepared["flatpakRef"].clone();
                    app["remote"] = prepared["remote"].clone();
                    self.sources.insert(id.into(), prepared);
                    self.signal("appOpened", json!([app]));
                }
                if request["action"] != "uninstall"
                    && id == app_id(&self.size_app)
                {
                    self.cancel_reader("sizes");
                    self.set("installSizes", json!({id:message}));
                }
            }
            "operation" => {
                let job = self.jobs[index].clone();
                let mut operations = rows(&job["operations"]).to_vec();
                let mut status = text(message, "status").to_owned();
                for op in &mut operations {
                    if op["ref"] == message["ref"] {
                        for key in ["status", "progress", "phase", "estimating"] {
                            op[key] = message[key].clone();
                        }
                        for key in ["downloadProgress", "receivedBytes"] {
                            op[key] = op[key]
                                .as_f64()
                                .unwrap_or(0.0)
                                .max(message[key].as_f64().unwrap_or(0.0))
                                .into();
                        }
                        if job["action"] != "uninstall" && flag(op, "dependency") {
                            status = format!("Dependency: {}\n{status}", text(op, "name"));
                        }
                    }
                }
                let mut patch = progress::stages(&operations, text(message, "phase"));
                if role == "install" {
                    let rate = self.rate_values(&patch);
                    merge(&mut patch, &rate);
                }
                patch["operations"] = operations.into();
                // The percentage must describe the same current byte totals
                // shown by the UI, even if Flatpak revises a size estimate.
                patch["status"] = if job["action"] == "uninstall" {
                    "Uninstalling…".into()
                } else {
                    status.into()
                };
                patch["currentRef"] = message["ref"].clone();
                self.patch_job(index, patch);
            }
            "status" => {
                let mut patch = json!({"status":message["status"]});
                if flag(message, "retrying") {
                    merge(
                        &mut patch,
                        &json!({"operations":[],"phase":"preparing","progressIndeterminate":true,
                        "hasDownload":false,"attempt":message["attempt"],"errorKind":message["errorKind"]}),
                    );
                }
                self.patch_job(index, patch);
            }
            "result" => self.job_result(role, index, message),
            _ => {}
        }
    }
    fn job_result(&mut self, role: &str, index: usize, message: &Value) {
        self.tasks.get_mut(role).unwrap().context["result"] = true.into();
        self.transport(role, "close", json!({}));
        self.transport(role, "deadline", json!({"timeout":3000}));
        if role == "install" {
            self.command(json!({"command":"timer","action":"downloadTick","interval":0}));
        }
        let job = self.jobs[index].clone();
        let ok = flag(message, "success");
        let cancelled = flag(message, "cancelled") || flag(&job, "cancelling");
        let preparation = flag(&self.requests[index], "prepareOnly");
        if ok && flag(message, "sourcesChanged") {
            self.source_refresh_pending = true;
        }
        if ok && !preparation && job["action"] != "update" {
            for op in rows(&job["operations"]) {
                let reference = text(op, "ref");
                if !reference.starts_with("app/") {
                    continue;
                }
                let (scope, date) = if job["action"] == "uninstall" {
                    (text(&job, "installation"), None)
                } else if matches!(text(op, "action"), "install" | "install-bundle") {
                    ("user", Some(chrono::Utc::now().to_rfc3339()))
                } else {
                    continue;
                };
                if let Err(error) = storage::history_save(
                    &storage::data_dir().join("installation-dates.json"),
                    scope,
                    reference,
                    date.as_deref(),
                ) {
                    eprintln!("Could not save installation date: {error}");
                }
                if job["action"] == "uninstall" {
                    let _ = storage::history_save(
                        &storage::data_dir().join("update-dates.json"),
                        scope,
                        reference,
                        None,
                    );
                }
            }
        }
        if preparation && !ok && !cancelled {
            self.error(text(message, "error"));
        }
        if ok && job["action"] == "update" {
            let pending: std::collections::HashSet<_> = self.jobs.iter().enumerate()
                .filter(|(other, job)| *other != index && job["action"] == "update"
                    && flag(job, "active") && !flag(job, "cancelled"))
                .map(|(_, job)| text(job, "key").to_owned())
                .collect();
            let items: Vec<_> = rows(&self.properties["updateItems"])
                .iter()
                .filter(|row| {
                    row["key"] != self.requests[index]["key"]
                        && !(row["installation"] == job["installation"]
                            && rows(&job["operations"]).iter().any(|op| {
                                op["ref"] == row["flatpakRef"]
                                    && (op["action"] == "uninstall"
                                        || (op["commit"] == row["commit"]
                                            && !pending.contains(text(row, "key"))))
                            }))
                })
                .cloned()
                .collect();
            self.merge("updates", json!({"items":items}));
            // Solver cleanup can supersede a later queued update. Do not
            // start a worker or offer Open for a ref we just removed.
            for pending in 0..self.jobs.len() {
                let queued = &self.jobs[pending];
                if pending != index
                    && flag(queued, "queued")
                    && queued["action"] == "update"
                    && queued["installation"] == job["installation"]
                    && rows(&job["operations"]).iter().any(|op| {
                        op["action"] == "uninstall"
                            && op["ref"] == self.requests[pending]["flatpakRef"]
                    })
                {
                    self.requests[pending] = Value::Null;
                    self.patch_job(
                        pending,
                        json!({"active":false,"queued":false,"hidden":true,
                        "failed":false,"progress":1,"status":"Complete","error":""}),
                    );
                    self.jobs[pending] = display_job(&self.jobs[pending]);
                }
            }
            let target = text(&self.requests[index], "targetRef").to_owned();
            if !target.is_empty() && target != text(&job, "flatpakRef") {
                if let Some(id) = target.split('/').nth(1) {
                    self.patch_job(index, json!({"id":id,"flatpakRef":target}));
                }
            }
        }
        let removing = job["action"] == "uninstall";
        if ok && removing {
            self.apply_removal(&job);
        }
        self.patch_job(index,json!({"active":false,"queued":false,"failed":!ok&&!cancelled,"cancelled":cancelled,
            "progress":if ok{json!(1)}else{job["progress"].clone()},"status":if ok{if removing{""}else{"Complete"}}else if cancelled{"Cancelled"}else{"Failed"},"error":crate::backend::failure::detail(text(message,"error")),
            "errorKind":message["errorKind"],"retryable":message["retryable"],"attempts":message["attempts"]}));
        self.clear_reviews(index);
        if !preparation {
            self.queue_changed();
        }
    }
    fn apply_removal(&mut self, removed: &Value) {
        let id = app_id(removed);
        let reference = format!(
            "{}/{}/{}/{}",
            if flag(removed, "addon") {
                "runtime"
            } else {
                "app"
            },
            id,
            text(removed, "installedArch"),
            text(removed, "installedBranch")
        );
        for job in &mut self.jobs {
            if flag(job, "active")
                || job["action"] == "uninstall"
                || app_id(job) != id
                || job["installation"] != removed["installation"]
            {
                continue;
            }
            let mut old_ref = text(job, "flatpakRef").to_owned();
            if old_ref.is_empty() {
                old_ref = rows(&job["operations"])
                    .iter()
                    .find(|op| text(op, "ref").starts_with(&format!("app/{id}/")))
                    .map(|op| text(op, "ref").to_owned())
                    .unwrap_or_default();
            }
            if old_ref.is_empty() || old_ref == reference {
                job["hidden"] = true.into();
            }
        }
        self.installed_revision += 1;
        let apps: Vec<_> = rows(&self.properties["installedApps"])
            .iter()
            .filter(|app| {
                !(app_id(app) == id
                    && ["installation", "installedArch", "installedBranch"]
                        .iter()
                        .all(|key| app[*key] == removed[*key]))
            })
            .cloned()
            .collect();
        let viewed_id = app_id(&self.size_app).to_owned();
        let refresh_sizes = !viewed_id.is_empty()
            && !apps
                .iter()
                .any(|app| app_id(app) == viewed_id);
        if refresh_sizes {
            // Removal changes dependency totals and can evict source summaries.
            // Publish the pending estimate before revealing install controls.
            self.cancel_reader("sizes");
            self.set("installSizes", json!({viewed_id:{"state":"loading"}}));
        }
        self.set("installedApps", apps.into());
        if refresh_sizes {
            // Prioritize the visible page before scheduling the next queued
            // transaction. This bounded metadata reader never deploys packages.
            self.install_info(self.size_app.clone());
        }
        self.update_date();
    }
    pub(super) fn job_finished(&mut self, role: &str, context: Value, event: &Value) {
        let index = number(&context, "index") as usize;
        if role == "install" {
            self.command(json!({"command":"timer","action":"downloadTick","interval":0}));
        }
        let preparation = flag(&self.requests[index], "prepareOnly");
        if !flag(&context, "result") {
            let cancelled = flag(&self.jobs[index], "cancelling");
            if !cancelled
                && !preparation
                && !self.stopping
                && role == "install"
                && number(&self.jobs[index], "workerRestarts") == 0
                && flag(event, "crashed")
            {
                self.clear_reviews(index);
                self.patch_job(index,json!({"active":true,"queued":true,"workerRestarts":1,
                    "status":"Preparing…","phase":"preparing","progressIndeterminate":true,"hasDownload":false}));
                self.queue_changed();
                return;
            }
            self.patch_job(index,json!({"active":false,"queued":false,"failed":!cancelled,"cancelled":cancelled,
                "status":if cancelled{""}else{"The Flatpak worker stopped unexpectedly"},"error":if cancelled{String::new()}else{crate::backend::failure::detail(text(event,"stderr"))},
                "errorKind":if flag(event,"timedOut"){"timeout"}else{"worker-stopped"}}));
            if preparation && !cancelled && !self.stopping {
                self.error(format!(
                    "The Flatpak worker stopped unexpectedly\n{}",
                    text(event, "stderr")
                ));
            }
            if !preparation {
                self.queue_changed();
            }
        }
        self.clear_reviews(index);
        self.remember_retry(index);
        self.requests[index] = Value::Null;
        // Once the worker has exited, history needs only its display state.
        // Active requests/recovery records keep the full operation metadata.
        if !flag(&self.jobs[index], "active") {
            self.jobs[index] = display_job(&self.jobs[index]);
        }
        self.release_finished_jobs();
        if !preparation && !self.stopping {
            self.catalog_after_queue = true;
            self.refresh_desktop_caches();
        }
    }
    pub(super) fn refresh_after_queue(&mut self) {
        if !self.catalog_after_queue
            || self.stopping
            || self.jobs.iter().any(|job| flag(job, "active"))
            || ["install", "remove"]
                .iter()
                .any(|role| self.tasks.contains_key(*role))
        {
            return;
        }
        self.catalog_after_queue = false;
        // Each deployment changes the catalog fingerprint. Rebuilding after
        // every item duplicates a large metadata load across a running batch.
        // Installed state and launcher caches are still updated per item.
        self.reload_catalog(false);
        // A rebuilt catalog refreshes sizes itself when it arrives.
        if !self.tasks.contains_key("catalog") && !text(&self.size_app, "id").is_empty() {
            self.install_info(self.size_app.clone());
        }
    }
    pub(super) fn release_finished_jobs(&mut self) {
        let active_batches: std::collections::HashSet<_> = self
            .jobs
            .iter()
            .filter(|job| flag(job, "active") && !flag(job, "prepareOnly"))
            .map(|job| number(job, "queueBatch"))
            .collect();
        for index in 0..self.jobs.len() {
            let job = &self.jobs[index];
            if !flag(job, "active")
                && (flag(job, "prepareOnly") || flag(job, "hidden") || flag(job, "cancelled"))
                && self.job_role(index).is_none()
            {
                // Cleared history still contributes to a running batch's
                // 2/5 position. Keep only that accounting until it finishes.
                self.jobs[index] = if !flag(job, "prepareOnly")
                    && !flag(job, "cancelled")
                    && active_batches.contains(&number(job, "queueBatch"))
                {
                    json!({"index":index,"queueBatch":job["queueBatch"],"hidden":true,"extension":flag(job,"extension"),"failed":flag(job,"failed"),"receivedBytes":job["receivedBytes"],"downloadTotalBytes":job["downloadTotalBytes"],"cancelled":flag(job,"cancelled")})
                } else {
                    Value::Null
                };
                self.requests[index] = Value::Null;
            }
        }
        while self.jobs.last().is_some_and(Value::is_null) {
            self.jobs.pop();
            self.requests.pop();
        }
        self.retry_requests.retain(|index, _| {
            self.jobs.get(*index).is_some_and(|job| {
                flag(job, "failed") && !flag(job, "active") && !flag(job, "hidden")
            })
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn replanned_update_retains_scan_identity_through_progress_failure_and_retry() {
        let mut manager = Manager::new(vec![]);
        let reference = "app/a.b.App/x86_64/stable";
        let original = json!([{"ref":reference,"commit":"scan","downloadBytes":200},
            {"ref":"runtime/a.b.Shared/x86_64/stable","commit":"runtime","downloadBytes":500}]);
        manager.enqueue(json!({"id":"a.b.App","action":"update","key":"user:app",
            "installation":"user","flatpakRef":reference,"plan":original}));
        let identity = json!([{"ref":reference,"commit":"scan"},
            {"ref":"runtime/a.b.Shared/x86_64/stable","commit":"runtime"}]);
        let resolved = json!([{"ref":reference,"commit":"current","downloadBytes":100,"action":"update"}]);
        manager.job_message("install", &json!({"type":"plan","operations":resolved}));
        manager.job_message("install", &json!({"type":"operation","ref":reference,
            "phase":"download","receivedBytes":27,"progress":0.99,"downloadProgress":0.99}));
        assert_eq!(manager.properties["jobs"][0]["scanPlan"], identity);
        assert_eq!(manager.properties["jobs"][0]["plan"][0]["commit"], "current");
        assert_eq!(manager.requests[0]["plan"], resolved);
        assert_eq!(manager.properties["jobs"][0]["progressPercent"], 27);
        assert_eq!(crate::backend::recovery::record(&manager.jobs[0])["operations"][0]["commit"], "current");
        manager.job_message("install", &json!({"type":"result","success":false,"error":"fixture"}));
        let context = manager.tasks.remove("install").unwrap().context;
        manager.job_finished("install", context, &json!({"code":1}));
        manager.tasks.clear();
        manager.retry_job(0);
        assert_eq!(manager.jobs[1]["scanPlan"], identity);
        assert_eq!(manager.requests[1]["plan"], json!([]));
    }
    #[test]
    fn app_queue_totals_exclude_runtime_updates_even_without_extension_flag() {
        let mut manager=Manager::new(vec![]);
        manager.jobs=vec![
            json!({"index":0,"queueBatch":1,"action":"update","flatpakRef":"app/org.example.App/x86_64/stable","active":true}),
            json!({"index":1,"queueBatch":1,"action":"update","flatpakRef":"runtime/org.example.Runtime/x86_64/stable","active":true}),
            json!({"index":2,"queueBatch":1,"action":"install","addon":true,"flatpakRef":"runtime/org.example.Plugin/x86_64/stable","active":true})];
        manager.publish_jobs();
        assert_eq!(manager.properties["jobs"][0]["queuePosition"],1);
        assert_eq!(manager.properties["jobs"][0]["queueTotal"],2);
        assert_eq!(manager.properties["jobs"][2]["queuePosition"],2);
        assert_eq!(manager.properties["jobs"][2]["queueTotal"],2);
        assert_eq!(manager.properties["jobs"][1]["queueTotal"],1);
    }
    #[test]
    fn version_history_survives_rescan_and_finished_display_compaction() {
        let mut manager=Manager::new(vec![]);
        let reference="runtime/org.example.Shared/x86_64/stable";
        manager.merge("updates",json!({"extensions":[{"installation":"user","flatpakRef":reference,"oldVersion":"1.0","newVersion":"2.0","commit":"new"}]}));
        let mut input=request("org.example.App");input["action"]="update".into();
        input["plan"]=json!([{"ref":reference,"commit":"new","downloadBytes":100,"action":"update"}]);
        manager.enqueue_request(input);
        manager.merge("updates",json!({"extensions":[]}));
        let mut shown=display_job(&manager.jobs[0]);shown["active"]=false.into();
        let finished=display_job(&shown);
        assert_eq!(finished["extensionVersions"][0]["oldVersion"],"1.0");
        assert_eq!(finished["extensionVersions"][0]["newVersion"],"2.0");
        assert!(finished["extensionVersions"][0].get("plan").is_none());
    }
    #[test]
    fn completed_app_keeps_queued_runtime_rows_until_their_own_jobs_finish() {
        let mut manager = Manager::new(vec![]);
        let app = "app/a.b.App/x86_64/stable";
        let runtime = "runtime/a.b.Platform/x86_64/stable";
        let locale = "runtime/a.b.Platform.Locale/x86_64/stable";
        let items = json!([
            {"key":"app","id":"a.b.App","flatpakRef":app,"installation":"user","commit":"new"},
            {"key":"platform","id":"a.b.Platform","flatpakRef":runtime,"installation":"user","commit":"new"},
            {"key":"locale","id":"a.b.Platform.Locale","flatpakRef":locale,"installation":"user","commit":"new"}]);
        manager.merge("updates",json!({"state":"ready","items":items}));
        for item in rows(&items) {
            let mut request = item.clone();
            request["action"] = "update".into();
            manager.enqueue(request);
        }
        manager.jobs[0]["operations"] = json!([
            {"ref":app,"action":"update","commit":"new"},
            {"ref":runtime,"action":"update","commit":"new"},
            {"ref":locale,"action":"update","commit":"new"}]);
        manager.job_message("install", &json!({"type":"result","success":true}));
        assert_eq!(rows(&manager.properties["updateItems"]).len(), 2);
        let context = manager.tasks.remove("install").unwrap().context;
        manager.job_finished("install",context,&json!({"code":0}));
        manager.start_next();
        manager.jobs[1]["operations"] = json!([
            {"ref":runtime,"action":"update","commit":"new"},
            {"ref":locale,"action":"update","commit":"new"}]);
        manager.job_message("install", &json!({"type":"result","success":true}));
        assert_eq!(rows(&manager.properties["updateItems"]).len(), 1);
        assert_eq!(manager.properties["updateItems"][0]["key"], "locale");
    }
    #[test]
    fn failed_retry_retains_only_intent_requeues_without_a_scan_and_clear_releases_it() {
        let mut manager = Manager::new(vec![]);
        let mut input = request("org.example.App");
        input["permissions"] = json!({"large":"x".repeat(100000)});
        input["plan"] = json!([{"ref":"app/org.example.App/x86_64/stable","commit":"a".repeat(64),
            "remote":"fixture","action":"update","sourceUrl":"https://example.org","sourceKey":"trusted",
            "unused":"x".repeat(100000)}]);
        input["action"] = "update".into();
        manager.enqueue(input);
        manager.job_message("install",&json!({"type":"result","success":false,"error":"network fixture","errorKind":"network"}));
        let context = manager.tasks.remove("install").unwrap().context;
        manager.job_finished("install", context, &json!({"code":1}));
        assert!(manager.requests[0].is_null());
        assert!(flag(&manager.jobs[0], "canRetry"));
        assert!(manager.retry_requests[&0].to_string().len() < 2000);
        manager.tasks.clear();
        manager.retry_job(0);
        assert!(manager.retry_requests.is_empty());
        assert!(manager.tasks.contains_key("install"));
        assert!(!manager.tasks.contains_key("updates"));
        assert_eq!(manager.requests[1]["action"], "update");
        manager.job_message(
            "install",
            &json!({"type":"result","success":false,"error":"still offline"}),
        );
        let context = manager.tasks.remove("install").unwrap().context;
        manager.job_finished("install", context, &json!({"code":1}));
        assert_eq!(manager.retry_requests.len(), 1);
        manager.dispatch("clearDownloadHistory", &json!([]));
        assert!(manager.retry_requests.is_empty());
    }
    #[test]
    fn worker_crash_restarts_at_most_once_and_cancel_does_not_restart() {
        let mut manager = Manager::new(vec![]);
        manager.enqueue(request("org.example.App"));
        for attempt in 0..2 {
            let context = manager.tasks.remove("install").unwrap().context;
            manager.job_finished("install", context, &json!({"crashed":true,"code":11}));
            if attempt == 0 {
                assert!(flag(&manager.jobs[0], "active"));
                manager.start_next();
            }
        }
        assert!(flag(&manager.jobs[0], "failed"));
        assert_eq!(number(&manager.jobs[0], "workerRestarts"), 1);
        assert!(!manager.tasks.contains_key("install"));
        manager.tasks.clear();
        manager.enqueue(request("org.example.Cancel"));
        manager.cancel_job(1);
        let context = manager.tasks.remove("install").unwrap().context;
        manager.job_finished("install", context, &json!({"crashed":true,"code":9}));
        assert!(!manager.jobs.iter().any(|job| flag(job, "active")));
    }
    use crate::backend::permissions;
    fn request(id: &str) -> Value {
        json!({"id":id,"action":"install","name":id,"installation":"user"})
    }
    #[test]
    fn queue_display_keeps_transfer_identity_without_private_plan_metadata() {
        let mut manager = Manager::new(vec![]);
        let plan = json!([{"ref":"app/a.b.App/x86_64/stable","commit":"abc","downloadBytes":1000,
            "metadata":"large worker-only metadata"}]);
        let mut input = request("a.b.App");
        input["plan"] = plan.clone();
        input["permissions"] = json!({"groups":[{"description":"private permission comparison"}]});
        manager.enqueue(input.clone());
        assert_eq!(manager.requests[0]["plan"], plan);
        assert_eq!(manager.jobs[0]["permissions"], input["permissions"]);
        let shown = &manager.properties["jobs"][0];
        assert!(shown.get("permissions").is_none());
        assert_eq!(
            shown["plan"],
            json!([{"ref":"app/a.b.App/x86_64/stable","commit":"abc"}])
        );
        manager.initial();
        let operations = json!([{"ref":"runtime/a.b.Runtime/x86_64/stable","commit":"def",
            "downloadBytes":1000,"receivedBytes":500,"downloadProgress":0.5,
            "progress":0.2,"action":"update","metadata":"not for QML"}]);
        manager.patch_job(0, json!({"operations":operations,"progress":0.2}));
        let reply = manager.finish_envelope(Value::Null);
        let shown = &reply["rows"]["jobs"]["0"];
        assert!(shown.get("permissions").is_none());
        assert_eq!(shown["progress"], 0.2);
        assert_eq!(
            shown["operations"],
            json!([{"ref":"runtime/a.b.Runtime/x86_64/stable","commit":"def",
            "downloadBytes":1000,"receivedBytes":500,"downloadProgress":0.5,"action":"update"}])
        );
        assert_eq!(manager.jobs[0]["operations"], operations);
        assert_eq!(manager.requests[0]["plan"], plan);
        manager.patch_job(0, json!({"active":false,"queued":false,"progress":1}));
        manager.tasks.remove("install");
        manager.job_finished("install", json!({"index":0,"result":true}), &json!({}));
        assert!(manager.requests[0].is_null());
        assert!(manager.jobs[0].get("permissions").is_none());
        assert!(manager.jobs[0]["operations"][0].get("metadata").is_none());
        assert_eq!(manager.jobs[0]["operations"][0]["receivedBytes"], 500);
    }
    #[test]
    fn update_completion_does_not_duplicate_installed_scan() {
        let mut manager = Manager::new(vec![]);
        manager.enqueue(request("a.b.App"));
        manager.initial();
        manager.tasks.remove("installed");
        manager.job_message("install", &json!({"type":"updated","historySaved":true}));
        assert!(!manager.tasks.contains_key("installed"));
        manager.job_message("install", &json!({"type":"result","success":true}));
        let serial = manager.tasks["install"].serial;
        manager.dispatch(
            "event",
            &json!([{"role":"install","serial":serial,"kind":"finished","code":0}]),
        );
        assert!(manager.tasks.contains_key("desktop"));
        manager.desktop_commands.clear();
        manager.next_desktop_cache();
        assert!(manager.tasks.contains_key("installed"));
    }
    #[test]
    fn byte_progress_reaches_jobs_without_flatpak_object_percent_inflation() {
        let mut manager = Manager::new(vec![]);
        manager.enqueue(request("a.b.App"));
        let reference = "app/a.b.App/x86_64/stable";
        manager.job_message(
            "install",
            &json!({"type":"plan","operations":[
            {"ref":reference,"action":"install","downloadBytes":200,"phase":"waiting"}]}),
        );
        for (received, percent) in [(2, 1), (54, 27)] {
            manager.job_message("install", &json!({"type":"operation","ref":reference,
                "phase":"download","progress":0.99,"downloadProgress":0.99,"receivedBytes":received}));
            assert_eq!(manager.jobs[0]["progressPercent"], percent);
            assert_eq!(manager.jobs[0]["receivedBytes"], received);
            assert_eq!(manager.jobs[0]["downloadTotalBytes"], 200);
            assert_eq!(manager.jobs[0]["progressIndeterminate"], false);
        }
        manager.job_message(
            "install",
            &json!({"type":"operation","ref":reference,
            "phase":"install","progress":1,"downloadProgress":1,"receivedBytes":54}),
        );
        assert_eq!(manager.jobs[0]["progressIndeterminate"], true);
        assert!(manager.jobs[0]["active"] == true);
        manager.job_message("install", &json!({"type":"result","success":true}));
        assert_eq!(manager.jobs[0]["progress"], 1);
        assert_eq!(manager.jobs[0]["active"], false);
    }
    #[test]
    fn related_updates_reconcile_only_matching_installation_and_commit() {
        let mut manager = Manager::new(vec![]);
        let primary = "app/a.b.Old/x86_64/stable";
        let target = "app/a.b.New/x86_64/stable";
        let related = "app/a.b.Related/x86_64/stable";
        manager.merge(
            "updates",
            json!({"state":"ready","items":[
            {"key":"old","flatpakRef":primary,"installation":"user","commit":"old-target"},
            {"key":"related","flatpakRef":related,"installation":"user","commit":"done"},
            {"key":"newer","flatpakRef":related,"installation":"user","commit":"newer"},
            {"key":"system","flatpakRef":related,"installation":"system","commit":"done"}]}),
        );
        manager.enqueue(
            json!({"key":"old","id":"a.b.Old","name":"Old","action":"update",
            "installation":"user","flatpakRef":primary,"targetRef":target}),
        );
        let obsolete = "runtime/a.b.Obsolete/x86_64/stable";
        manager.enqueue(
            json!({"key":"obsolete","id":"a.b.Obsolete","name":"Obsolete","action":"update",
            "installation":"user","flatpakRef":obsolete}),
        );
        manager.jobs[0]["operations"] = json!([
            {"ref":primary,"action":"uninstall"}, {"ref":target,"action":"install","commit":"new"},
            {"ref":related,"action":"update","commit":"done"}, {"ref":obsolete,"action":"uninstall"}]);
        manager.job_message("install", &json!({"type":"result","success":true}));
        let remaining: Vec<_> = rows(&manager.properties["updateItems"])
            .iter()
            .map(|r| text(r, "key"))
            .collect();
        assert_eq!(remaining, ["newer", "system"]);
        assert_eq!(manager.jobs[0]["id"], "a.b.New");
        assert_eq!(manager.jobs[0]["flatpakRef"], target);
        assert!(!flag(&manager.jobs[0], "failed"));
        assert!(manager.requests[1].is_null());
        assert!(flag(&manager.jobs[1], "hidden"));
        assert!(!flag(&manager.jobs[1], "active"));
        assert!(!flag(&manager.jobs[1], "failed"));
    }
    #[test]
    fn row_updates_preserve_addon_artwork_changes() {
        let mut manager = Manager::new(vec![]);
        manager
            .enqueue(json!({"id":"a.b.Extension","action":"install","addon":true,"icon":"first"}));
        manager.initial();
        manager.patch_job(0, json!({"icon":"second"}));
        let result = manager.initial();
        assert_eq!(result["rows"]["jobs"]["0"]["icon"], "second");
        assert!(result["state"].get("jobs").is_none());
    }
    #[test]
    fn finished_previews_release_slots_without_losing_current_preview_details() {
        let mut manager = Manager::new(vec![]);
        for _ in 0..1000 {
            manager.enqueue(json!({"action":"source","source":"file:///tmp/example.flatpakref","installation":"user","prepareOnly":true,"hidden":true}));
            let serial = manager.tasks["install"].serial;
            manager.dispatch("event", &json!([{"role":"install","serial":serial,"kind":"line","line":json!({"type":"result","success":true}).to_string()}]));
            manager.dispatch(
                "event",
                &json!([{"role":"install","serial":serial,"kind":"finished","code":0}]),
            );
            assert!(manager.jobs.is_empty());
            assert!(manager.requests.is_empty());
        }
    }
    #[test]
    fn clearing_history_preserves_live_indices_and_releases_finished_payloads() {
        let mut manager = Manager::new(vec![]);
        manager.enqueue(request("a.b.First"));
        manager.enqueue(request("a.b.Second"));
        manager.jobs[1]["active"] = false.into();
        manager.dispatch("clearDownloadHistory", &json!([]));
        assert_eq!(manager.jobs.len(), 2);
        assert!(manager.jobs[1].get("id").is_none());
        assert!(manager.requests[1].is_null());
        assert_eq!(number(&manager.tasks["install"].context, "index"), 0);
        assert!(flag(&manager.jobs[0], "active"));
        manager.enqueue(request("a.b.Third"));
        assert_eq!(manager.jobs[2]["id"], "a.b.Third");
        assert_eq!(manager.properties["jobs"][1]["queuePosition"], 3);
        assert_eq!(manager.properties["jobs"][0]["queueTotal"], 3);
        manager.jobs[0]["active"] = false.into();
        manager.jobs[2]["active"] = false.into();
        manager.tasks.clear();
        manager.dispatch("clearDownloadHistory", &json!([]));
        assert!(manager.jobs.is_empty());
    }
    #[test]
    fn clearing_one_failure_preserves_other_jobs_and_batch_positions() {
        let mut manager = Manager::new(vec![]);
        manager.jobs = vec![
            json!({"index":0,"queueBatch":1,"action":"install","failed":true,"active":false}),
            json!({"index":1,"queueBatch":1,"action":"update","failed":true,"active":false}),
            json!({"index":2,"queueBatch":1,"action":"install","active":true}),
        ];
        manager.requests = vec![
            request("a.b.First"),
            request("a.b.Second"),
            request("a.b.Third"),
        ];
        manager.dispatch("clearFailedJob", &json!([0]));
        assert_eq!(manager.properties["jobs"].as_array().unwrap().len(), 2);
        assert_eq!(manager.properties["jobs"][0]["index"], 1);
        assert_eq!(manager.properties["jobs"][1]["index"], 2);
        assert_eq!(manager.properties["jobs"][1]["queuePosition"], 3);
        assert_eq!(manager.properties["jobs"][1]["queueTotal"], 3);
        assert!(manager.requests[0].is_null());
        assert!(flag(&manager.jobs[1], "failed"));
        assert!(flag(&manager.jobs[2], "active"));
        manager.dispatch("clearFailedJob", &json!([1]));
        assert_eq!(manager.properties["jobs"].as_array().unwrap().len(), 1);
        assert_eq!(manager.properties["jobs"][0]["queueTotal"], 3);
        assert!(manager.requests[1].is_null());
    }
    #[test]
    fn dynamic_status_is_localized_without_mutating_worker_state_or_app_names() {
        let job=json!({"id":"org.telegram.desktop","name":"Telegram %2 <Desktop>",
            "status":"Closing Telegram %2 <Desktop>…","phase":"preparing"});
        let shown=display_job(&job);
        assert_eq!(shown["localizedStatus"],"Closing Telegram %2 <Desktop>…");
        assert_eq!(shown["status"],job["status"]);
        assert_eq!(shown["id"],job["id"]);
        assert_eq!(shown["phase"],job["phase"]);
        assert!(job.get("localizedStatus").is_none());
        assert_eq!(localized_job_status("Dependency: org.gnome.Platform\nDownloading… 128 MiB received"),
            "Dependency: org.gnome.Platform\nDownloading… 128 MiB received");
        assert_eq!(localized_job_status("Native diagnostic: xyz"),"Native diagnostic: xyz");
    }
    #[test]
    fn clearing_completed_dependency_only_removes_its_history() {
        let mut manager = Manager::new(vec![]);
        manager.jobs = vec![
            json!({"index":0,"id":"org.gnome.Platform","action":"update","active":false,"runtime":true}),
            json!({"index":1,"id":"a.b.App","action":"install","active":true}),
            json!({"index":2,"id":"a.b.Other","action":"update","active":false}),
        ];
        manager.requests = vec![request("org.gnome.Platform"),request("a.b.App"),request("a.b.Other")];
        manager.dispatch("clearFinishedJob", &json!([1]));
        assert!(flag(&manager.jobs[1],"active"));
        manager.dispatch("clearFinishedJob", &json!([0]));
        assert!(manager.jobs[0].is_null() || manager.jobs[0].get("id").is_none());
        assert!(manager.requests[0].is_null());
        assert_eq!(manager.jobs[1]["id"],"a.b.App");
        assert_eq!(manager.jobs[2]["id"],"a.b.Other");
        assert!(manager.tasks.is_empty());
    }
    #[test]
    fn individual_clear_rejects_active_successful_removal_and_invalid_entries() {
        let mut manager = Manager::new(vec![]);
        manager.jobs = vec![
            json!({"index":0,"action":"install","failed":true,"active":true}),
            json!({"index":1,"action":"install","active":false}),
            json!({"index":2,"action":"uninstall","failed":true,"active":false}),
        ];
        manager.requests = vec![Value::Null; 3];
        let before = manager.jobs.clone();
        for index in [
            json!(0),
            json!(1),
            json!(2),
            json!(999),
            json!(-1),
            Value::Null,
            json!("0"),
        ] {
            manager.dispatch("clearFailedJob", &json!([index]));
            assert_eq!(manager.jobs, before);
        }
    }
    #[test]
    fn local_preview_keeps_details_permissions_and_source_without_hijacking_catalog_installs() {
        let catalog = json!({"id":"a.b.App","name":"Catalog app","remote":"catalog",
            "flatpakRef":"app/a.b.App/x86_64/stable","sourceUrl":"https://catalog.example/repo/"});
        let mut manager = Manager::new(vec![catalog.clone()]);
        manager.enqueue(
            json!({"action":"source","source":"file:///tmp/local.flatpakref",
            "prepareOnly":true,"hidden":true,"installation":"user"}),
        );
        let preview = json!({"id":"a.b.App","name":"Local app","description":"Source details",
            "screenshots":["https://local.example/image.png"],"remote":"local",
            "flatpakRef":"app/a.b.App/x86_64/beta","sourceUrl":"https://local.example/repo/"});
        let permissions = permissions::parse(
            b"[Application]\nname=a.b.App\n[Context]\nshared=network;\n",
            false,
        );
        manager.job_message("install", &json!({"type":"plan","appId":"a.b.App","app":preview,
            "state":"ready","appBytes":12345,"appSize":"12.06 KiB","totalBytes":23456,"totalSize":"22.91 KiB",
            "permissions":permissions,"operations":[{"ref":"app/a.b.App/x86_64/beta","remote":"local"}]}));
        let opened = manager
            .signals
            .iter()
            .find(|s| s["name"] == "appOpened")
            .unwrap()["args"][0]
            .clone();
        assert_eq!(opened["description"], "Source details");
        assert_eq!(opened["screenshots"], preview["screenshots"]);
        assert!(opened.get("installation").is_none());
        let request = manager.install_request(&opened).unwrap();
        assert_eq!(request["sourceUrl"], preview["sourceUrl"]);
        assert_eq!(request["source"], "file:///tmp/local.flatpakref");
        assert_eq!(request["sourceReviewed"], true);
        assert_eq!(request["previewSizes"]["appBytes"], 12345);
        manager.install_info(opened.clone());
        assert_eq!(
            manager.properties["installSizes"]["a.b.App"]["totalBytes"],
            23456
        );
        assert_eq!(
            manager.properties["installSizes"]["a.b.App"]["state"],
            "ready"
        );
        manager.job_message(
            "install",
            &json!({"type":"result","success":true,"sourcesChanged":false}),
        );
        assert!(
            !manager.source_refresh_pending,
            "A preview must not provision or refresh the real sources"
        );
        manager.request_permissions(opened.clone());
        assert_eq!(manager.properties["appPermissions"], permissions);
        assert!(
            !manager.tasks.contains_key("permissions"),
            "Reuse resolved permissions without another fetch"
        );
        let catalog_request = manager.install_request(&catalog).unwrap();
        assert_eq!(catalog_request["action"], "install");
        assert_eq!(catalog_request["remote"], "catalog");
        let mut changed = opened;
        changed["localSource"] = "file:///tmp/replaced.flatpakref".into();
        assert!(manager.install_request(&changed).is_none());
    }
    #[test]
    fn adding_to_running_batch_changes_every_total() {
        let mut manager = Manager::new(vec![]);
        for id in ["a.b.One", "a.b.Two", "a.b.Three"] {
            manager.enqueue(request(id));
        }
        assert_eq!(manager.properties["jobs"][0]["queueTotal"], 3);
        assert_eq!(manager.properties["jobs"][2]["queuePosition"], 3);
        assert_eq!(manager.tasks.len(), 1);
    }
    #[test]
    fn cancel_downloads_stops_the_confirmed_batch_and_keeps_history_and_other_work() {
        let mut manager = Manager::new(vec![]);
        manager.enqueue_request(request("a.b.Done"));
        manager.jobs[0]["active"] = false.into();
        manager.enqueue(request("a.b.Running"));
        manager.enqueue(request("a.b.Queued"));
        manager.enqueue(json!({
            "id": "a.b.Extension", "action": "update", "installation": "user",
            "flatpakRef": "runtime/a.b.Extension/x86_64/stable"
        }));
        manager.enqueue(json!({"id":"a.b.Remove","action":"uninstall","installation":"user"}));
        manager.enqueue(json!({"action":"source","source":"file:///tmp/test.flatpakref",
            "prepareOnly":true,"hidden":true}));
        let batch = manager.batch;
        manager.initial();
        manager.dispatch("cancelDownloads", &json!([batch - 1]));
        assert!(flag(&manager.jobs[1], "active"));

        let response = manager.dispatch("cancelDownloads", &json!([batch]));
        assert!(flag(&manager.jobs[1], "cancelling"));
        assert!(manager.jobs[2].is_null() && manager.jobs[3].is_null());
        assert!(flag(&manager.jobs[4], "active") && flag(&manager.jobs[5], "active"));
        assert_eq!(manager.properties["review"]["jobIndex"], 4);
        assert_eq!(manager.properties["jobs"][0]["id"], "a.b.Done");
        assert_eq!(rows(&manager.properties["jobs"]).len(), 2);
        let writes: Vec<_> = rows(&response["commands"]).iter()
            .filter(|command| command["command"] == "write").collect();
        assert_eq!(writes.len(), 1);
        assert_eq!(writes[0]["role"], "install");
        assert_eq!(writes[0]["data"], "{\"cancel\":true}\n");
        let repeat = manager.dispatch("cancelDownloads", &json!([batch]));
        assert!(!rows(&repeat["commands"]).iter().any(|cmd| cmd["command"] == "write"));
    }

    #[test]
    fn cancellation_cannot_be_resurrected_by_buffered_progress() {
        let mut manager = Manager::new(vec![]);
        manager.enqueue(request("a.b.One"));
        manager.cancel_job(0);
        manager.job_message("install", &json!({"type":"status","status":"Downloading"}));
        assert_eq!(manager.properties["jobs"], json!([]));
        assert!(!flag(&manager.jobs[0], "active"));
    }
    #[test]
    fn invisible_cancelled_requests_are_released_without_clear_history() {
        let mut manager = Manager::new(vec![]);
        manager.initial();
        for _ in 0..1000 {
            let mut pending = request("a.b.Cancelled");
            pending["previewPayload"] = "x".repeat(16384).into();
            manager.enqueue_request(pending);
            manager.cancel_job(0);
            assert!(manager.jobs.is_empty() && manager.requests.is_empty());
            manager.initial();
        }
        manager.enqueue(request("a.b.Running"));
        manager.enqueue(request("a.b.Waiting"));
        manager.cancel_job(1);
        assert_eq!(manager.jobs.len(), 1);
        manager.cancel_job(0);
        assert_eq!(
            manager.jobs.len(),
            1,
            "Keep running worker index until it exits"
        );
        let serial = manager.tasks["install"].serial;
        manager.dispatch(
            "event",
            &json!([{"kind":"finished","role":"install","serial":serial,"code":1}]),
        );
        assert!(manager.jobs.is_empty() && manager.requests.is_empty());
    }
    #[test]
    fn removal_marks_viewed_reinstall_sizes_loading_before_publishing_installed_state() {
        for viewed in ["a.b.Removed", "a.b.Other", "a.b.StillInstalled"] {
            let mut manager = Manager::new(vec![]);
            let removed = json!({"id":"a.b.Removed","installation":"user",
                "installedArch":"x86_64","installedBranch":"stable"});
            manager.properties["installedApps"] = json!([
                removed, {"id":"a.b.StillInstalled","installation":"user"}]);
            manager.install_info(json!({"id":viewed}));
            let old_serial = manager.tasks.get("sizes").map(|task| task.serial);
            manager.enqueue(request("a.b.OtherQueuedWork"));
            manager.initial();
            manager.apply_removal(&removed);
            let delta = manager.initial();
            assert_eq!(rows(&manager.properties["installedApps"]).len(), 1);
            assert!(manager.tasks.contains_key("install"), "Other queued work remains active");
            if viewed == "a.b.StillInstalled" {
                assert_eq!(manager.properties["installSizes"], json!({}));
                assert!(!manager.tasks.contains_key("sizes"));
                continue;
            }
            assert!(manager.tasks.contains_key("sizes"), "Start sizes without waiting for the queue");
            assert_ne!(Some(manager.tasks["sizes"].serial), old_serial);
            assert_eq!(manager.properties["installSizes"][viewed]["state"], "loading");
            if viewed == "a.b.Removed" {
                assert_eq!(delta["state"]["installSizes"][viewed]["state"], "loading");
            }
            if let Some(serial) = old_serial {
                manager.event(&json!({"kind":"finished","role":"sizes","serial":serial,
                    "code":0,"stdout":"{\"state\":\"ready\",\"appSize\":\"old estimate\"}"}));
                assert_eq!(manager.properties["installSizes"][viewed]["state"], "loading");
            }
        }
    }
    #[test]
    fn removal_waits_for_its_own_consent() {
        let mut manager = Manager::new(vec![]);
        let mut request = request("a.b.One");
        request["action"] = "uninstall".into();
        manager.enqueue(request);
        assert!(!manager.tasks.contains_key("remove"));
        let token = number(&manager.properties["review"], "token");
        manager.answer_review(token + 1, true);
        assert!(!manager.tasks.contains_key("remove"));
        manager.answer_review(token, true);
        assert!(manager.tasks.contains_key("remove"));
    }
}
