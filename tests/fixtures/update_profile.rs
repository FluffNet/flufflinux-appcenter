//! Real desktop/manager/IPC with simulated package workers. Never installed.
//! APPCENTER_PROFILE_CATALOG is a read-only catalog JSON array from --catalog.
//! Build: cargo build --release --features native-tests --example update-profile
//! Run under dbus-run-session with the desktop's Wayland display and
//! QT_FORCE_STDERR_LOGGING=1. Use queue_memory_probe.rs to sample RSS/PSS and
//! per-thread CPU. APPCENTER_PROFILE_QML can select UpdateProfileSoak.qml for
//! three batches; FLUFF_APP_CENTER_BACKGROUND_TEST=1 includes native jobs/power.
//! QML heartbeat gaps are responsiveness diagnostics, not rendered frame times
//! or a substitute for physical mouse/touchpad testing. This fixture does not
//! measure libflatpak transfer/deployment memory: those workers are simulated.
//! APPCENTER_PROFILE_HEAP=1 samples allocator usage without collecting or trimming.
use flufflinux_appcenter::backend;
mod shutdown_images;
use serde_json::{json, Value};
use std::{
    env,
    ffi::{c_char, CString},
    fs,
    io::{self, BufRead, Write},
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    time::Duration,
};

unsafe extern "C" {
    fn fluff_run_qml(
        qml: *const c_char,
        icon: *const c_char,
        count: i32,
        inputs: *const *const c_char,
        desktop: *const c_char,
    ) -> i32;
}
fn catalog() -> Vec<Value> {
    let mut apps: Vec<Value> =
        serde_json::from_slice(&fs::read(env::var("APPCENTER_PROFILE_CATALOG").unwrap()).unwrap())
            .unwrap();
    if let Ok(limit) = env::var("APPCENTER_PROFILE_CATALOG_LIMIT") {
        apps.truncate(limit.parse::<usize>().unwrap().max(item_count()));
    }
    if let Ok(base) = env::var("APPCENTER_PROFILE_IMAGE_BASE") {
        for (index, app) in apps.iter_mut().take(item_count()).enumerate() {
            app["screenshots"] = json!([
                format!("{base}/{index}/first.svg"),
                format!("{base}/{index}/second.svg")
            ]);
            app["icon"] = format!(
                "{}/tests/fixtures/shutdown-image.svg",
                env!("CARGO_MANIFEST_DIR")
            )
            .into();
        }
    }
    apps
}
fn item_count() -> usize {
    env::var("APPCENTER_PROFILE_ITEMS")
        .ok()
        .map(|value| value.parse::<usize>().expect("numeric fixture item count"))
        .unwrap_or(200)
        .clamp(1, 200)
}
fn interactive() -> bool {
    env::var("APPCENTER_PROFILE_INTERACTIVE").as_deref() == Ok("1")
}
fn progress_stress() -> bool {
    env::var("APPCENTER_PROFILE_PROGRESS_STRESS").as_deref() == Ok("1")
}
fn replan_stress() -> bool {
    env::var("APPCENTER_PROFILE_REPLAN").as_deref() == Ok("1")
}
fn shared_ref() -> String {
    format!("runtime/{}/x86_64/stable", catalog().last().unwrap()["id"].as_str().unwrap())
}
fn send(value: Value) {
    println!("{value}");
    io::stdout().flush().unwrap();
}
fn main() {
    let args: Vec<_> = env::args().collect();
    if args.len() > 1 || PathBuf::from(&args[0]).file_name().unwrap() != "update-profile" {
        let root =
            PathBuf::from(env::var("APPCENTER_PROFILE_ROOT").expect("isolated fixture required"));
        assert!(
            root.starts_with("/tmp")
                && root
                    .file_name()
                    .unwrap()
                    .to_string_lossy()
                    .starts_with("appcenter-profile-")
        );
        assert!(root.join("fixture").is_file());
        for key in [
            "FLATPAK_USER_DIR",
            "FLATPAK_SYSTEM_DIR",
            "FLATPAK_CONFIG_DIR",
            "XDG_DATA_HOME",
        ] {
            assert!(PathBuf::from(env::var(key).unwrap()).starts_with(&root));
        }
        backend::process::parent_death_signal().unwrap();
        match args.get(1).map(String::as_str) {
            Some("--catalog") => send(catalog().into()),
            Some("--updates-worker") => {
                let rows: Vec<_> = catalog().into_iter().take(item_count()).enumerate().map(|(i, app)| {
                    let id = app["id"].as_str().unwrap();
                    let runtime = replan_stress() && i + 2 >= item_count();
                    let reference = format!("{}/{id}/x86_64/stable",if runtime {"runtime"}else{"app"});
                    let parts = if replan_stress() {if runtime {1}else{2}}
                        else if interactive() || progress_stress() { 1 } else { 12 };
                    let download = if progress_stress() && i.is_multiple_of(5) {0} else {100000000};
                    let plan: Vec<_> = (0..parts).map(|part| json!({"ref":if part == 0 {reference.clone()} else if replan_stress(){shared_ref()}else{format!("runtime/org.example.Shared{part}/x86_64/stable")},
                        "commit":"a".repeat(64),"downloadBytes":download,"action":"update","name":format!("Operation {part}")})).collect();
                    let permissions = if interactive() && i % 3 == 0 {
                        json!({"state":"changed","groups":[{"id":"network","title":"Network Access","icon":"network-wireless",
                            "description":"Internet connections","added":["Network connections"],"removed":[]}]})
                    } else { json!({"state":"unchanged","groups":[]}) };
                    json!({"id":id,"name":app["name"],"developer":app["developer"],"icon":app["icon"],
                        "key":format!("user:{reference}"),"flatpakRef":reference,"installation":"user","remote":"fixture",
                        "commit":"a".repeat(64),"oldCommit":"b".repeat(64),"oldVersion":"1.0","newVersion":"2.0",
                        "selected":true,"plan":plan,"downloadBytes":parts * download,"permissions":permissions,"fixtureIndex":i,"runtime":runtime})
                }).collect();
                send(
                    json!({"type":"updates","updates":rows,"errors":[],"skipped":[],"checkedAt":"2026-10-16T10:00:00Z"}),
                );
            }
            Some("--transaction-worker") => {
                let request: Value = serde_json::from_str(&args[2]).unwrap();
                assert_eq!(
                    request["action"], "update",
                    "fixture must never execute a real transaction"
                );
                let cancelled = Arc::new(AtomicBool::new(false));
                if interactive() {
                    let flag = cancelled.clone();
                    std::thread::spawn(move || {
                        for line in io::stdin().lock().lines().map_while(Result::ok) {
                            if serde_json::from_str::<Value>(&line)
                                .is_ok_and(|v| v["cancel"] == true)
                            {
                                flag.store(true, Ordering::Relaxed);
                                send(json!({"type":"cancel-ack"}));
                                break;
                            }
                        }
                    });
                }
                let mut resolved = request["plan"].as_array().unwrap().clone();
                if replan_stress() && request["fixtureIndex"].as_u64().unwrap() > 0 {
                    resolved.retain(|op| op["ref"] == request["flatpakRef"]);
                    for op in &mut resolved { op["commit"] = "c".repeat(64).into(); }
                }
                send(json!({"type":"plan","operations":resolved}));
                let cached = progress_stress()
                    && request["fixtureIndex"]
                        .as_u64()
                        .unwrap_or(1)
                        .is_multiple_of(5);
                for tick in 1..=if cached { 0 } else { 12 } {
                    if cancelled.load(Ordering::Relaxed) {
                        send(
                            json!({"type":"result","success":false,"cancelled":true,"error":"Cancelled"}),
                        );
                        return;
                    }
                    send(
                        json!({"type":"operation","ref":request["flatpakRef"],"phase":"download",
                        "progress":if progress_stress(){0.99}else{tick as f64/12.0},"downloadProgress":if progress_stress(){0.99}else{tick as f64/12.0},
                        "receivedBytes":tick * 8000000,"status":"Downloading"}),
                    );
                    std::thread::sleep(Duration::from_millis(if interactive() { 400 } else { 10 }));
                }
                if interactive() || progress_stress() {
                    send(
                        json!({"type":"operation","ref":request["flatpakRef"],"phase":"install",
                        "progress":0.99,"downloadProgress":1,"receivedBytes":if cached{0}else{96000000},"status":"Installing…"}),
                    );
                    std::thread::sleep(Duration::from_millis(if interactive() { 800 } else { 80 }));
                    if cancelled.load(Ordering::Relaxed) {
                        send(
                            json!({"type":"result","success":false,"cancelled":true,"error":"Cancelled"}),
                        );
                        return;
                    }
                    send(
                        json!({"type":"operation","ref":request["flatpakRef"],"phase":"complete",
                        "progress":1,"downloadProgress":1,"receivedBytes":if cached{0}else{96000000},"status":"Complete"}),
                    );
                }
                let saved = backend::storage::history_save(
                    &backend::storage::data_dir().join("update-dates.json"),
                    "user",
                    request["flatpakRef"].as_str().unwrap(),
                    Some(&chrono::Utc::now().to_rfc3339()),
                )
                .is_ok();
                send(json!({"type":"updated","ref":request["flatpakRef"],"historySaved":saved}));
                send(json!({"type":"result","success":true}));
            }
            Some("list") if PathBuf::from(&args[0]).file_name().unwrap() == "flatpak" => {
                for app in catalog().into_iter().take(item_count()) {
                    // Match flatpak list's tab-separated installed-app protocol.
                    println!(
                        "{}\t{}\t100 MB\tfixture\tuser\tstable\tx86_64\tFixture application\t2.0",
                        app["id"].as_str().unwrap(),
                        app["name"].as_str().unwrap()
                    );
                }
            }
            Some("--sizes-worker") => send(json!({"state":"unavailable"})),
            Some("--image-worker") => send(backend::images::worker(
                &serde_json::from_str(&args[2]).unwrap(),
            )),
            Some("--popularity-worker") => send(json!({})),
            Some("--recovery-worker") => send(backend::recovery::worker(
                &args[2],
                &PathBuf::from(&args[3]),
            )),
            _ if ["flatpak", "kbuildsycoca6", "gtk-update-icon-cache"].contains(
                &PathBuf::from(&args[0])
                    .file_name()
                    .unwrap()
                    .to_str()
                    .unwrap(),
            ) => {}
            _ => panic!("unexpected fixture command: {args:?}"),
        }
        return;
    }
    let root = tempfile::Builder::new()
        .prefix("appcenter-profile-")
        .tempdir_in("/tmp")
        .unwrap();
    let image_server =
        env::var_os("APPCENTER_PROFILE_SHUTDOWN_IMAGES").map(|_| shutdown_images::Server::start());
    fs::write(root.path().join("fixture"), b"isolated update profiling").unwrap();
    env::set_var("APPCENTER_PROFILE_ROOT", root.path());
    // /proc/self/exe identifies Valgrind while instrumented. Keep simulated
    // child workers on this fixture binary, never on the instrumenter/app.
    let executable = fs::canonicalize(&args[0]).unwrap();
    env::set_var("APPCENTER_TEST_WORKER_PROGRAM", &executable);
    for (key, dir) in [
        ("FLATPAK_USER_DIR", "user"),
        ("FLATPAK_SYSTEM_DIR", "system"),
        ("FLATPAK_CONFIG_DIR", "flatpak-config"),
        ("XDG_DATA_HOME", "data"),
        ("XDG_CONFIG_HOME", "config"),
        ("XDG_CACHE_HOME", "cache"),
        ("XDG_RUNTIME_DIR", "runtime"),
    ] {
        let value = root.path().join(dir);
        fs::create_dir_all(&value).unwrap();
        env::set_var(key, value);
    }
    if interactive() {
        if let Some(config) = env::var_os("APPCENTER_PROFILE_DESKTOP_CONFIG") {
            fs::copy(
                PathBuf::from(config).join("kdeglobals"),
                root.path().join("config/kdeglobals"),
            )
            .unwrap();
        }
    }
    use std::os::unix::fs::{symlink, PermissionsExt};
    fs::set_permissions(
        root.path().join("runtime"),
        fs::Permissions::from_mode(0o700),
    )
    .unwrap();
    let bin = root.path().join("bin");
    fs::create_dir(&bin).unwrap();
    for name in ["flatpak", "kbuildsycoca6", "gtk-update-icon-cache"] {
        symlink(&executable, bin.join(name)).unwrap();
    }
    env::set_var(
        "PATH",
        format!("{}:{}", bin.display(), env::var("PATH").unwrap()),
    );
    let project = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let qml = env::var("APPCENTER_PROFILE_QML").unwrap_or_else(|_| {
        project
            .join("tests/UpdateProfile.qml")
            .to_string_lossy()
            .into()
    });
    env::set_var("FLUFF_APP_CENTER_QML", &qml);
    env::set_var("FLUFF_APP_CENTER_RECOVERY_TEST", "1");
    // Opt-in attachment applies only to this isolated test process, never the app.
    if env::var("APPCENTER_PROFILE_ATTACH").as_deref() == Ok("1") {
        assert_eq!(
            unsafe { libc::prctl(libc::PR_SET_PTRACER, libc::PR_SET_PTRACER_ANY) },
            0
        );
    }
    eprintln!("PROFILE_PID {}", std::process::id());
    let qml = CString::new(qml).unwrap();
    let icon = CString::new(
        project
            .join("assets/flufflinux-appcenter.svg")
            .to_string_lossy()
            .as_bytes(),
    )
    .unwrap();
    let desktop = CString::new("appcenter-isolated-profile").unwrap();
    let (heap_stop, heap_signal) = std::sync::mpsc::channel::<()>();
    let heap_sampler = env::var_os("APPCENTER_PROFILE_HEAP").map(|_| {
        std::thread::spawn(move || {
            while matches!(
                heap_signal.recv_timeout(Duration::from_secs(5)),
                Err(std::sync::mpsc::RecvTimeoutError::Timeout)
            ) {
                let heap = unsafe { libc::mallinfo2() };
                eprintln!(
                    "PROFILE_HEAP arena={} used={} free={} mapped={}",
                    heap.arena, heap.uordblks, heap.fordblks, heap.hblkhd
                );
            }
        })
    });
    let code = unsafe {
        fluff_run_qml(
            qml.as_ptr(),
            icon.as_ptr(),
            0,
            std::ptr::null(),
            desktop.as_ptr(),
        )
    };
    drop(heap_stop);
    if let Some(sampler) = heap_sampler {
        sampler.join().unwrap();
    }
    drop(image_server);
    drop(root);
    if code != 0 {
        std::process::exit(code);
    }
}
