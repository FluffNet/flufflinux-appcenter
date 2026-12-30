import json, os, subprocess, tempfile
from pathlib import Path
project=Path(__file__).resolve().parents[2]
binary=project/'target/release/flufflinux-appcenter'
languages=[line.split('\t')[0] for line in (project/'translations/languages.tsv').read_text().splitlines()[1:]]
with tempfile.TemporaryDirectory(prefix='appcenter-cancel-locales-') as directory:
    root=Path(directory)
    for name in ('runtime','config','data','cache','flatpak-config'):(root/name).mkdir(mode=0o700)
    base=dict(os.environ,XDG_RUNTIME_DIR=str(root/'runtime'),XDG_CONFIG_HOME=str(root/'config'),XDG_DATA_HOME=str(root/'data'),XDG_CACHE_HOME=str(root/'cache'),
        FLATPAK_USER_DIR=str(root/'user'),FLATPAK_SYSTEM_DIR=str(root/'system'),FLATPAK_CONFIG_DIR=str(root/'flatpak-config'),
        QT_QPA_PLATFORM='offscreen',QT_QUICK_CONTROLS_STYLE='org.kde.desktop',QT_FORCE_STDERR_LOGGING='1',QT_LOGGING_RULES='qml.debug=true;qml.info=true')
    cases=[(code,i%2==0) for i,code in enumerate(languages)]+[(code,light) for code in ('en','he','de','ar') for light in (True,False)]
    for index,(code,light) in enumerate(cases):
        if os.environ.get('APPCENTER_LOCALE_PROOFS_ONLY')=='1' and index<len(languages):continue
        strings=json.loads((project/f'translations/{code}.json').read_text())
        proof=f'/tmp/pr910-cancel-{code}-'+('light' if light else 'dark')+'.png' if index>=len(languages) else ''
        wrapper=root/'Run.qml'
        wrapper.write_text('import QtQuick\nimport '+json.dumps((project/'tests/integration').as_uri())+' as Tests\nTests.CancelAllLocaleSmoke { expectedTitle:'+json.dumps(strings['Cancel All'],ensure_ascii=False)+';expectedMessage:'+json.dumps(strings['Cancel all running and queued tasks?'],ensure_ascii=False)+';light:'+str(light).lower()+';proofPath:'+json.dumps(proof)+' }\n')
        env=dict(base,LANGUAGE=code,LANG='en_US.UTF-8',FLUFF_APP_CENTER_QML=str(wrapper))
        result=subprocess.run([str(binary)],env=env,capture_output=True,text=True,timeout=10)
        output=result.stdout+result.stderr
        Path('/tmp/pr910-locale-last.log').write_text(output)
        assert result.returncode==0,(code,light,result.returncode,output[-5000:])
        assert not any(x in output for x in ('CANCEL_LOCALE_FAIL','Binding loop','ReferenceError','TypeError')),(code,[x for x in output.splitlines() if any(e in x for e in ('CANCEL_LOCALE_FAIL','Binding loop','ReferenceError','TypeError'))])
        if proof:assert Path(proof).is_file() and Path(proof).stat().st_size>1000,proof
        print(json.dumps(dict(language=code,light=light,passCheck=True)),flush=True)
print(json.dumps(dict(catalogs=len(languages),nativeLayoutChecks=len(cases),passed=True)),flush=True)
