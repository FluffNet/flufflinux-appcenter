#!/usr/bin/env python3
"""Thirty real Flatpak updates through the native manager and GUI, in private stores."""
import json, os, subprocess, tempfile, time
from pathlib import Path
from test_updates import environment, command, commit
from test_full_update_plan import export

PROJECT=Path(__file__).resolve().parents[2]
BINARY=str(Path(os.environ.get("APPCENTER_TEST_BINARY",PROJECT/"target/release/flufflinux-appcenter")).resolve())
with tempfile.TemporaryDirectory(prefix="appcenter-extensions-queue-") as directory:
 root=Path(directory);env=environment(root)
 for name in ["config","settings","runtime"]:(root/name).mkdir(mode=0o700)
 (root/"settings/flufflinux-appcenter.conf").write_text("[Sources]\ninitialized=true\n")
 env.update(XDG_RUNTIME_DIR=str(root/"runtime"),QT_QPA_PLATFORM="offscreen",QT_QUICK_BACKEND="software",QT_QUICK_CONTROLS_STYLE="org.kde.desktop",QT_FORCE_STDERR_LOGGING="1")
 arch=command(env,"flatpak","--default-arch")
 runtimes=[f"org.example.ExtensionsStress.Runtime{i}" for i in range(4)]
 apps=[f"org.example.ExtensionsStress.App{i:02}" for i in range(int(os.environ.get("APPCENTER_STRESS_APPS","30")))]
 count=int(os.environ.get("APPCENTER_STRESS_APPS","30"))
 old={}
 for version in [1,2]:
  for name in runtimes:
   export(env,root,name,f"{name}/{arch}/stable",version,True)
  for index,name in enumerate(apps):
   export(env,root,name,f"{runtimes[index%3]}/{arch}/stable",version)
  command(env,"flatpak","build-update-repo",str(root/"repo"))
  if version==1:
   command(env,"flatpak","remote-add","--user","--no-gpg-verify","extensions-stress",str(root/"repo"))
   command(env,"flatpak","install","--user","--noninteractive","--no-related","extensions-stress",*runtimes,*apps)
   old={name:commit(env,name) for name in runtimes+apps}
 wrapper=root/"Run.qml"
 wrapper.write_text("import QtQuick\nimport "+json.dumps((PROJECT/"tests/integration").as_uri())+" as Tests\nTests.ExtensionsQueueSmoke { appCount: "+str(count)+" }\n")
 env["FLUFF_APP_CENTER_QML"]=str(wrapper)
 started=time.monotonic();peak=0
 with (root/"native.log").open("w+") as log:
  child=subprocess.Popen([BINARY],env=env,stdout=log,stderr=subprocess.STDOUT)
  try:
   while child.poll() is None and time.monotonic()-started<260:
    try:
     rss=int(next(line for line in Path(f"/proc/{child.pid}/status").read_text().splitlines() if line.startswith("VmRSS:")).split()[1])*1024
     peak=max(peak,rss)
    except (FileNotFoundError,StopIteration):pass
    time.sleep(0.1)
   if child.poll() is None:child.kill();raise AssertionError("Native queue timeout")
   log.seek(0);output=log.read()
   Path("/tmp/extensions-real-queue-native.log").write_text(output)
   assert child.returncode==0,(child.returncode,output[-10000:])
   assert not any(error in output for error in ["EXTENSION_QUEUE_FAIL","Binding loop","ReferenceError","TypeError"]),output[-10000:]
  finally:
   if child.poll() is None:child.kill();child.wait()
 for name in runtimes+apps:assert commit(env,name)!=old[name],("not updated",name)
 before=commit(env,runtimes[3])
 export(env,root,runtimes[3],f"{runtimes[3]}/{arch}/stable",3,True)
 command(env,"flatpak","build-update-repo",str(root/"repo"))
 env["FLUFF_APP_CENTER_QML"]=str(PROJECT/"tests/integration/ExtensionsOnlySmoke.qml")
 only=subprocess.run([BINARY],env=env,text=True,capture_output=True,timeout=70)
 Path("/tmp/extensions-only-native.log").write_text(only.stdout+only.stderr)
 assert only.returncode==0,(only.returncode,only.stdout[-5000:],only.stderr[-5000:])
 assert commit(env,runtimes[3])!=before,"extension-only commit unchanged"

 assert peak<1024**3,peak
 print(json.dumps({"realUpdatedApps":count,"realUpdatedRuntimes":4,"extensionOnlyUpdate":True,"peakGuiMiB":round(peak/1048576,1),"seconds":round(time.monotonic()-started,1)}),flush=True)
