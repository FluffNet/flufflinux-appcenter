"""Exercise confirmed/rejected Cancel All and recovery in private Flatpak stores."""
import json, os, subprocess, tempfile, time, contextlib, http.server, threading, functools
from pathlib import Path
from test_updates import environment, command, commit
from test_full_update_plan import export

project = Path(__file__).resolve().parents[2]
binary = str(project / "target/release/flufflinux-appcenter")
results = []
with contextlib.nullcontext(tempfile.mkdtemp(prefix="appcenter-real-cancel-all-")) as directory:
    root = Path(directory)
    env = environment(root)
    for name in ["config", "settings", "runtime"]:
        (root / name).mkdir(mode=0o700)
    (root / "settings/flufflinux-appcenter.conf").write_text("[Sources]\ninitialized=true\n")
    env.update(XDG_RUNTIME_DIR=str(root / "runtime"), QT_QPA_PLATFORM="offscreen",
               QT_QUICK_BACKEND="software", QT_QUICK_CONTROLS_STYLE="org.kde.desktop",
               QT_FORCE_STDERR_LOGGING="1", QT_LOGGING_RULES="qml.debug=true;qml.info=true;qml.warning=true")
    arch = command(env, "flatpak", "--default-arch")
    runtimes = [f"org.example.CancelAll.Runtime{i}" for i in range(4)]
    apps = [f"org.example.CancelAll.App{i:02}" for i in range(12)]
    old = {}
    for version in (1, 2):
        for index, name in enumerate(runtimes + apps):
            runtime = name in runtimes
            parent = name if runtime else runtimes[(index - 4) % 2]
            build = export(env, root, name, f"{parent}/{arch}/stable", version, runtime)
            payload = build / ("usr" if runtime else "files")
            (payload / "payload").write_bytes(os.urandom((16 if runtime else 1) * 1024 * 1024))
            command(env, "flatpak", "build-export", *(["--runtime"] if runtime else []), str(root / "repo"), str(build), "stable")
        command(env, "flatpak", "build-update-repo", str(root / "repo"))
        if version == 1:
            command(env, "flatpak", "remote-add", "--user", "--no-gpg-verify", "cancel-all-test", str(root / "repo"))
            command(env, "flatpak", "install", "--user", "--noninteractive", "--no-related", "cancel-all-test", *runtimes, *apps)
            old = {name: commit(env, name) for name in runtimes + apps}
    class SlowRepo(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *args): pass
        def copyfile(self, source, outputfile):
            while True:
                data=source.read(128*1024)
                if not data: break
                try: outputfile.write(data);outputfile.flush()
                except (BrokenPipeError, ConnectionResetError): break
                time.sleep(.01)
    server=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(SlowRepo,directory=str(root/'repo')))
    threading.Thread(target=server.serve_forever,daemon=True).start()
    command(env,'flatpak','remote-modify','--user','--url=http://127.0.0.1:'+str(server.server_port),'cancel-all-test')
    cases = [("en", "accept"), ("en", "reject"), ("en", "extensions"), ("he", "accept"), ("de", "extensions"), ("ar", "reject")]
    for case_index, (language, scenario) in enumerate(cases):
        # New commits each round prevent cached object reuse from making the
        # independent extension phase finish before a confirmation can render.
        for index,name in enumerate(runtimes+apps):
            runtime=name in runtimes
            parent=name if runtime else runtimes[(index-4)%2]
            build=export(env,root,name,f'{parent}/{arch}/stable',case_index+3,runtime)
            payload=build/('usr' if runtime else 'files')
            (payload/'payload').write_bytes(os.urandom((8 if runtime else 1)*1024*1024))
            command(env,'flatpak','build-export',*(['--runtime'] if runtime else []),str(root/'repo'),str(build),'stable')
        command(env,'flatpak','build-update-repo',str(root/'repo'))
        for name in apps + runtimes:
            command(env, "flatpak", "update", "--user", "--noninteractive", "--no-deps", "--no-related", "--commit=" + old[name], name)
        strings = json.loads((project / f"translations/{language}.json").read_text())
        wrapper = root / "Run.qml"
        wrapper.write_text("import QtQuick\nimport " + json.dumps((project / "tests/integration").as_uri()) + " as Tests\nTests.CancelAllRealSmoke { scenario: " + json.dumps(scenario) + "; expectedTitle: " + json.dumps(strings["Cancel All"], ensure_ascii=False) + "; expectedMessage: " + json.dumps(strings["Cancel all running and queued tasks?"], ensure_ascii=False) + " }\n")
        run_env = dict(env, LANGUAGE=language, LANG={"en":"en_US.UTF-8","he":"he_IL.UTF-8","de":"de_DE.UTF-8","ar":"ar_EG.UTF-8"}[language], FLUFF_APP_CENTER_QML=str(wrapper), FLUFF_APP_CENTER_TRACE_STARTUP="1")
        log_path = Path(f"/tmp/pr910-real-cancel-{language}-{scenario}.log")
        start = time.monotonic(); peak = 0
        with log_path.open("w+") as log:
            child = subprocess.Popen([binary], env=run_env, stdout=log, stderr=subprocess.STDOUT)
            while child.poll() is None and time.monotonic() - start < 150:
                try:
                    rss = int(next(line for line in Path(f"/proc/{child.pid}/status").read_text().splitlines() if line.startswith("VmRSS:")).split()[1])
                    peak = max(peak, rss)
                except (FileNotFoundError, StopIteration):
                    pass
                time.sleep(0.02)
            if child.poll() is None:
                child.kill(); child.wait(); raise AssertionError((language, scenario, "timeout", log_path))
            log.seek(0); output = log.read()
        assert child.returncode == 0, (language, scenario, child.returncode, output[-7000:])
        assert "CANCEL_ALL_REAL_PASS" in output, output[-7000:]
        assert not any(error in output for error in ["CANCEL_ALL_REAL_FAIL", "Binding loop", "ReferenceError", "TypeError"]), output[-7000:]
        assert all(commit(env, name) != old[name] for name in apps + runtimes), "Cancellation recovery left an old deployment"
        assert peak < 1_000_000_000 / 1024, peak
        results.append(dict(language=language, scenario=scenario, apps=12, extensions=4, peakGuiMiB=round(peak/1024,1), seconds=round(time.monotonic()-start,2)))
        print(json.dumps(results[-1]), flush=True)
Path("/tmp/pr910-real-cancel-results.json").write_text(json.dumps(results, indent=2))
