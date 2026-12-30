import json, os, subprocess, tempfile
from pathlib import Path
from test_updates import environment, command, commit
from test_full_update_plan import export
project=Path(__file__).resolve().parents[2]
binary=project/'target/release/flufflinux-appcenter'
for case in ('install','cold-install','already','cancel','check'):
    scenario='install' if case=='cold-install' else case
    with tempfile.TemporaryDirectory(prefix='appcenter-startup-intent-') as directory:
        root=Path(directory);env=environment(root)
        for name in ('runtime','settings','config'):(root/name).mkdir(mode=0o700)
        (root/'settings/flufflinux-appcenter.conf').write_text('[Sources]\ninitialized=true\n')
        arch=command(env,'flatpak','--default-arch');app='org.example.StartupIntent.App';runtime='org.example.StartupIntent.Runtime'
        export(env,root,runtime,f'{runtime}/{arch}/stable',1,True)
        export(env,root,app,f'{runtime}/{arch}/stable',1)
        command(env,'flatpak','build-update-repo',str(root/'repo'))
        command(env,'flatpak','remote-add','--user','--no-gpg-verify','startup',str(root/'repo'))
        command(env,'flatpak','install','--user','--noninteractive','--no-related','startup',runtime,*([app] if scenario in ('already','check') else []))
        before=commit(env,app) if scenario in ('already','check') else None
        if scenario!='already':export(env,root,app,f'{runtime}/{arch}/stable',2);command(env,'flatpak','build-update-repo',str(root/'repo'))
        url=command(env,'flatpak','remotes','--user','--columns=url')
        value=dict(id=app,name='Startup fixture',remote='startup',flatpakRef=f'app/{app}/{arch}/stable',sourceUrl=url,sources=[],screenshots=[])
        wrapper=root/'Run.qml';wrapper.write_text('import QtQuick\nimport '+json.dumps((project/'tests/integration').as_uri())+' as Tests\nTests.StartupIntentSmoke { scenario:'+json.dumps(scenario)+';testApp:('+json.dumps(value)+') }\n')
        env.update(XDG_RUNTIME_DIR=str(root/'runtime'),FLUFF_APP_CENTER_QML=str(wrapper),QT_QPA_PLATFORM='offscreen',QT_QUICK_CONTROLS_STYLE='org.kde.desktop',QT_FORCE_STDERR_LOGGING='1',QT_LOGGING_RULES='qml.debug=true;qml.info=true')
        if case=='cold-install':env['FLUFF_APP_CENTER_CATALOG_TEST']='1'
        result=subprocess.run([str(binary)],env=env,text=True,capture_output=True,timeout=50)
        output=result.stdout+result.stderr;Path('/tmp/startup-intent-'+scenario+'.log').write_text(output)
        assert result.returncode==0 and 'STARTUP_INTENT_PASS' in output,(scenario,result.returncode,output[-5000:])
        assert not any(x in output for x in ('STARTUP_INTENT_FAIL','Binding loop','ReferenceError','TypeError')),output[-4000:]
        if scenario=='already':assert commit(env,app)==before
        if scenario=='cancel':assert subprocess.run(['flatpak','info','--user',app],env=env,capture_output=True).returncode!=0
        print(json.dumps(dict(scenario=case,passed=True)),flush=True)
