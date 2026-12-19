"""Run the native installer callback in an isolated test build and verify Launch Services handoff."""
import json,plistlib,subprocess,shutil,tempfile,time,os,uuid
from pathlib import Path
root=Path(__file__).resolve().parents[1]
identifier="local.codexbell.FirstRunTest."+uuid.uuid4().hex
with tempfile.TemporaryDirectory(prefix="BellInstall-") as tmp:
    d=Path(tmp)
    home=d/'新用户 Home'
    (home/'.codex').mkdir(parents=True)
    original=root/'dist/Codex 小铃铛.app'
    bundle=d/'新下载/Codex 小铃铛.app'
    shutil.copytree(original,bundle)
    info=bundle/'Contents/Info.plist'
    plist=plistlib.loads(info.read_bytes())
    plist['CFBundleIdentifier']=identifier
    info.write_bytes(plistlib.dumps(plist))
    # Isolate bundle ID, profile, login and data observers. Invoke the real install action,
    # use real NSWorkspace open, then record the second process's actual bundle location.
    src=root/'Sources'
    main=(src/'main.swift').read_text()
    main=main.replace('InstallLocation(home: FileManager.default.homeDirectoryForCurrentUser)','InstallLocation(home:URL(fileURLWithPath:'+json.dumps(str(home),ensure_ascii=False)+'))')
    main=main.replace('model.start()','model.info=MonitorStatus(health:"正在监听",active:0,waiting:0)')
    main=main.replace('window(view,installer:true)','''window(view,installer:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35) {
            self.install(false,true) { reason in
                try? Data(reason.utf8).write(to:self.location.home.appendingPathComponent("failure"))
                NSApp.terminate(nil)
            }
        }''')
    main=main.replace('window(view,installer:false)','''window(view,installer:false)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
            let result="\\(Bundle.main.bundleURL.path)\\n\\(configured)\\n\\(self.setup?.isVisible == true)"
            try? Data(result.utf8).write(to:self.location.home.appendingPathComponent("receipt"))
            NSApp.terminate(nil)
        }''')
    assert 'FileManager.default.homeDirectoryForCurrentUser' not in main and 'self.install(false,true)' in main
    (d/'main.swift').write_text(main)
    (d/'Install.swift').write_text((src/'Install.swift').read_text().replace('local.hongyi.CodexBell',identifier))
    paths=[str(f) for f in src.glob('*.swift') if f.name not in ['main.swift','Install.swift']]+[str(d/'Install.swift'),str(d/'main.swift')]
    binary=bundle/'Contents/MacOS/CodexBell'
    subprocess.run(['swiftc','-swift-version','5','-target','arm64-apple-macos14','-module-cache-path',str(root/'.build/modules'),*paths,'-o',str(binary)],check=True)
    subprocess.run(['codesign','--force','--sign','-','--options','runtime','--timestamp=none',bundle],check=True)
    proc=subprocess.Popen([binary],stdout=subprocess.DEVNULL)
    try:
        proc.wait(timeout=25)
        for _ in range(80):
            if (home/'receipt').exists() or (home/'failure').exists(): break
            time.sleep(.1)
        if (home/'failure').exists():raise ValueError((home/'failure').read_text())
        receipt=(home/'receipt').read_text().splitlines()
        assert Path(receipt[0]).samefile(home/'Applications'/bundle.name) and receipt[1:]==['true','true'],receipt
        assert json.loads((home/'.codex/hooks.json').read_bytes())['hooks']==json.loads((root/'hooks.json').read_bytes())['hooks']
        print("PASS fresh home, native install action, signed copy, new process via NSWorkspace, welcome visible, hook created")
    finally:
        if proc.poll() is None:proc.terminate()
