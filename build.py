from pathlib import Path
import zipfile, hashlib, subprocess, os
base=Path('Zapret-4.0-beta.zip')
if hashlib.sha256(base.read_bytes()).hexdigest()!='fdef1ef4a2f04dd3fb04b1c13497c096f5dc935fd7edeba8169325a80fdb6686':raise ValueError('Invalid base archive')
src=Path('src')
version=(src/'VERSION').read_text('ascii').strip()
out=Path('Zapret-'+version+'.zip')
csc=Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
subprocess.run([str(csc),'/nologo','/target:winexe','/platform:x64',r'/win32icon:src\app.ico','/out:Launcher.exe',r'src\Launcher.cs'],check=True)
with zipfile.ZipFile(base) as old,zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED) as z:
 for name in old.namelist():
  f=name.split('/',1)[1]
  if '/' not in f and (src/f).is_file():continue
  if f=='Запрет.exe':z.write('Launcher.exe',name)
  else:z.writestr(name,old.read(name))
 for p in src.iterdir():
  if p.is_file():z.write(p,'Запрет/'+p.name)
Path('SHA256SUMS.txt').write_text(hashlib.sha256(out.read_bytes()).hexdigest()+'  '+out.name+'\n','ascii')
with zipfile.ZipFile(out) as z:z.extractall('dist')
for args in (['Menu.ps1','-Check'],['App.ps1','-Preview']):
 subprocess.run(['powershell.exe','-NoProfile','-STA','-ExecutionPolicy','RemoteSigned','-File','dist/Запрет/'+args[0],args[1]],check=True)

