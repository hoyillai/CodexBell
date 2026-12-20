from pathlib import Path
from tempfile import TemporaryDirectory
import base64, hashlib, html, plistlib, re, shutil, subprocess, zipfile
root=Path(__file__).resolve().parents[1]
dist=root/'dist'
out=root/'Release'
out.mkdir(exist_ok=True)
app=dist/'Codex 小铃铛.app'
info=plistlib.loads((app/'Contents/Info.plist').read_bytes())
version=info['CFBundleShortVersionString']
template=(root/'Distribution/guide.html').read_text().replace('{{version}}',version)
for tag,key in {'author':'BellAuthor','coauthor':'BellCoauthor','account':'BellCoauthorGitHub',
                'copyright':'NSHumanReadableCopyright'}.items():
    template=template.replace('{{'+tag+'}}',html.escape(info[key]))
assets={'icon':'Bell.iconset/icon_128x128.png','install':'install.png','welcome':'welcome.png','panel':'new-panel.png'}
for tag,name in assets.items():
    pic=root/'.build'/name
    if not pic.exists():
        pic=root/'docs'/'images'/(tag+'.png')
    contents=pic.read_bytes()
    template=template.replace('{{'+tag+'}}','data:image/png;base64,'+base64.b64encode(contents).decode('ascii'))
assert '{{' not in template and template.count('data:image/png;base64,')==4
guide=out/'安装指南.html'
guide.write_text(template)
archive=out/f'CodexBell-{version}-macOS.zip'
license_text=(root/'LICENSE').read_bytes()
assert (app/'Contents/Resources/LICENSE.txt').read_bytes()==license_text
# Authorship is independent of ownership of the copyright in the MIT notice.
notice=info['NSHumanReadableCopyright'].replace('© ', 'Copyright (c) ',1)
assert notice.encode() in license_text.splitlines()
(out/'LICENSE.txt').write_bytes(license_text)
with TemporaryDirectory(dir=root/'.build') as tmp:
    tmp=Path(tmp)
    stage=tmp/'Codex 小铃铛'
    stage.mkdir()
    shutil.copytree(app,stage/app.name,copy_function=shutil.copy)
    shutil.copyfile(guide,stage/guide.name)
    (stage/'LICENSE.txt').write_bytes(license_text)
    z=tmp/archive.name
    # Store UTF-8 names explicitly so Archive Utility and cross-platform readers agree.
    with zipfile.ZipFile(z,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as f:
        for path in sorted(stage.rglob('*')):
            assert not path.is_symlink()
            f.write(path,path.relative_to(tmp))
    with zipfile.ZipFile(z) as f:
        assert not f.testzip()
        assert f'{stage.name}/{guide.name}' in f.namelist()
        assert all(entry.flag_bits & 0x800 for entry in f.infolist())
        for member in f.namelist():
            assert '..' not in Path(member).parts and not member.startswith('/')
            assert not re.search(r'(__MACOSX|\.DS_Store|\.codex/|\.sqlite|\.bak|\.log$)',member)
            if not member.endswith('/'):
                data=f.read(member)
                assert str(Path.home()).encode() not in data and str(root).encode() not in data
                assert not re.search(rb'/Users/[^/\x00\s]+/(Documents|Library|\.codex)/',data)
    extract=tmp/'解压 验证'
    subprocess.run(['ditto','-x','-k',z,extract],check=True)
    unpacked=extract/stage.name/app.name
    assert (extract/stage.name/guide.name).read_bytes()==guide.read_bytes()
    assert (extract/stage.name/'LICENSE.txt').read_bytes()==license_text
    assert (unpacked/'Contents/Resources/LICENSE.txt').read_bytes()==license_text
    for exe in ['Contents/MacOS/CodexBell','Contents/Helpers/BellHook']:
        target=unpacked/exe
        assert target.stat().st_mode & 0o111
        assert set(subprocess.check_output(['lipo','-archs',target],text=True).split())=={'arm64','x86_64'}
    assert (unpacked/'Contents/Resources/Review.command').stat().st_mode & 0o111
    subprocess.run(['codesign','--verify','--deep','--strict','--all-architectures',unpacked],check=True)
    subprocess.run(['diff','-rq',app,unpacked],check=True)
    subprocess.run([root/'Tests/install.sh',unpacked],check=True)
    shutil.copyfile(z,archive)
digest=hashlib.sha256(archive.read_bytes()).hexdigest()
(out/(archive.name+'.sha256')).write_text(f'{digest}  {archive.name}\n')
(out/'SHA256.txt').write_text(''.join(f'{hashlib.sha256(file.read_bytes()).hexdigest()}  {file.name}\n'
                                   for file in sorted(out.glob('CodexBell-*-macOS.zip'))))
print('ZIP verified',archive.name,archive.stat().st_size,'bytes',digest)
