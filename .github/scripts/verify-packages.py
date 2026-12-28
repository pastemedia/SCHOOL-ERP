import sys,hashlib,zipfile,json,shutil
from pathlib import Path
base=Path('.')
version=sys.argv[1]
def only(files):
 files=list(files)
 assert len(files)==1,files
 return files[0]
def digest(p):
 with p.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
apk=only((base/'apk').rglob('*.apk'))
exe=only((base/'exe').rglob('*.exe'))
with zipfile.ZipFile(apk) as z:
 assert z.testzip() is None
 assert {'AndroidManifest.xml','classes.dex','lib/arm64-v8a/libflutter.so'} <= set(z.namelist())
with exe.open('rb') as f:
 assert f.read(2)==b'MZ'
 f.seek(60);offset=int.from_bytes(f.read(4),'little');f.seek(offset)
 assert f.read(4)==b'PE\0\0'
checks=json.loads(only((base/'exe').rglob('checksums.json')).read_text(encoding='utf-8-sig'))
if isinstance(checks,dict): checks=[checks]
record=only(r for r in checks if r['file']==exe.name)
assert record['sha256']==digest(exe) and record['sizeBytes']==exe.stat().st_size
shutil.copyfile(apk, base / 'verified' / f'Omega-School-{version}-test.apk')
shutil.copyfile(exe, base / 'verified' / f'Omega-School-{version}-Setup.exe')
