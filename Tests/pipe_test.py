"""Run the exact packaged observer in a private test home. Never open the user's pipe."""
import os,subprocess,time,tempfile,json,uuid,pathlib,stat
root=pathlib.Path(__file__).resolve().parents[1]
bin=root/'dist/Codex 小铃铛.app/Contents/Helpers/BellHook'
with tempfile.TemporaryDirectory(dir=root/'.build') as home:
    path=pathlib.Path(home)/'Library/Application Support/CodexBell/events.pipe'
    path.parent.mkdir(parents=True)
    os.mkfifo(path,0o600)
    env={'HOME':home,'CFFIXED_USER_HOME':home,'PATH':os.environ['PATH']}
    expected=str(uuid.uuid4())
    event={'hook_event_name':'PermissionRequest','session_id':expected,'turn_id':str(uuid.uuid4()),'tool_name':'Bash','tool_input':{'command':'private-string-not-to-be-retained'}}
    def run(data):
        p=subprocess.run([bin],input=json.dumps(data).encode(),env=env,capture_output=True,timeout=2)
        assert p.returncode==0 and p.stdout==b'' and p.stderr==b'', (p.returncode,p.stdout,p.stderr)
    fd=os.open(path,os.O_RDWR|os.O_NONBLOCK)
    try:
        t=time.time()
        run(event)
        frame=os.read(fd,1024).decode().strip().split()
        assert len(frame)==2 and frame[0]==expected and t<=float(frame[1])<=time.time()
        print('PASS packaged hook, ID and timestamp only, no output, %.1f ms'%((time.time()-t)*1000))
        for value in ({},{**event,'session_id':'non-uuid'},{**event,'hook_event_name':'Stop'}):
            run(value)
            try:
                assert not os.read(fd,512)
            except BlockingIOError: pass
        print('PASS unrelated/invalid hooks discarded')
    finally:
        os.close(fd)
    run(event)
    print('PASS no reader exits cleanly')
