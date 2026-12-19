"""Ask the installed CLI to parse an isolated copy of the observer. No turn or trust changes."""
from pathlib import Path
import subprocess,json,os,shutil,tempfile,signal
base=Path(__file__).resolve().parents[1]
signal.alarm(25)
with tempfile.TemporaryDirectory(dir=base/'.build') as tmp:
    shutil.copyfile(base/'hooks.json',Path(tmp)/'hooks.json')
    with subprocess.Popen(['codex','app-server','--listen','stdio://'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True,cwd=tmp,env={'PATH':os.environ['PATH'],'CODEX_HOME':tmp,'HOME':tmp}) as proc:
        def send(method,params,n=None):
            msg={'method':method,'params':params}
            if n: msg['id']=n
            proc.stdin.write(json.dumps(msg)+'\n');proc.stdin.flush()
            if n:
                for row in proc.stdout:
                    v=json.loads(row)
                    if v.get('id')==n:return v
        try:
            send('initialize',{'clientInfo':{'name':'bell_test','version':'1'},'capabilities':{'experimentalApi':True}},1)
            send('initialized',{})
            v=send('hooks/list',{'cwds':[tmp]},2)
            data=v['result']['data'][0]
            if data['errors']: print(data['errors'])
            for hook in data['hooks']:
                print({k:hook.get(k) for k in ('eventName','handlerType','async','enabled','trustStatus','timeoutSec','source')})
            assert len(data['hooks'])==1 and not data['errors']
            h=data['hooks'][0]
            assert h['eventName']=='permissionRequest' and h['async'] and h['trustStatus']=='untrusted'
        finally:
            proc.terminate()
