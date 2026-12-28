param([string]$Action='Menu',[int]$Number=0,[switch]$Check)
$ErrorActionPreference='Stop'
$env:PSModulePath="$PSHOME\Modules;$env:PSModulePath" 
$root=$PSScriptRoot
$bin=Join-Path $root bin
$exe=Join-Path $bin winws.exe
$digest=[Security.Cryptography.SHA256]::Create()
try{
 $actual=[BitConverter]::ToString($digest.ComputeHash([IO.File]::ReadAllBytes("$root\profiles.json"))).Replace('-','')
 if($actual -ne '491a50e57bf2afedef880f8be54b8e5d6aab20249523e336d443717c89d277cd'){throw 'Файл профилей изменён. Распакуйте исходный архив в новую папку.'}
}finally{$digest.Dispose()}
$profiles=Get-Content -LiteralPath "$root\profiles.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$standard=$profiles.Count
. "$root\Generator.ps1"
function Friendly($id){
 $item=Profile $id
 $map=@{1='Универсальный';2='Discord • основной';3='Игры и магазины';4='Общий • основной';5='YouTube • основной';6='Discord • стандарт';10='Discord • альтернативный';16='Универсальный 9.3';38='Discord • голос';78='Низкая нагрузка';81='Автоматический';82='Несколько сервисов';108='Flowseal • основной'}
 if($map.ContainsKey([int]$id)){return $map[[int]$id]}
 $item.name.Replace('general','Общий').Replace('DiscordFix','Discord').Replace('YoutubeFix','YouTube').Replace('UltimateFix','Универсальный').Replace('_',' ').Replace('ALT','Вариант')
}
function SiteHost($v){
 $v=$v.Trim().TrimEnd('.')
 if(!$v){return ''}
 if($v -notmatch '^https?://'){$v='https://'+$v}
 $u=[uri]$v
 if(!$u.IsAbsoluteUri -or $u.Scheme -notin 'http','https' -or $u.UserInfo -or !$u.IsDefaultPort -or $u.HostNameType -ne 'Dns'){throw 'Введите домен без пароля и порта'}
 $dns=(New-Object Globalization.IdnMapping).GetAscii($u.Host).ToLowerInvariant()
 if($dns.Length -gt 253 -or $dns -notmatch '^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}$' -or $dns -match '\.(local|internal|localhost)$'){throw 'Нужен адрес публичного сайта, например example.org'}
 $dns
}
ReloadProfiles
$game=!(Test-Path -LiteralPath "$root\game.off")
$svc='ZapretClean'
$base=Join-Path $env:ProgramFiles 'ZapretClean'
$choice="$root\selected.txt"
$report="$root\results.csv"
$admin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
function VerifyCore($folder){
 $expected=@{
  'cygwin1.dll'='103104a52e5293ce418944725df19e2bf81ad9269b9a120d71d39028e821499b'
  'WinDivert.dll'='c1e060ee19444a259b2162f8af0f3fe8c4428a1c6f694dce20de194ac8d7d9a2'
  'WinDivert64.sys'='8da085332782708d8767bcace5327a6ec7283c17cfb85e40b03cd2323a90ddc2'
  'winws.exe'='a14bff1df6234ea555d2e0c61b589f0707c0b12d6c9b7eeccda76012154996e8'
 }
 if((Split-Path $folder -Leaf) -eq 'bin2'){$expected=@{
  'blobs.lua'='7442f8f32d4d72ef6b24b754f02c9dbba2e40b0c609865350178a21ac984b18e'
  'cygwin1.dll'='103104a52e5293ce418944725df19e2bf81ad9269b9a120d71d39028e821499b'
  'quic-upgrade.lua'='3442b4a6a2cf17231750ea679a46f3f555a664f53b8fbf7d1b4cfb9b6d23c6b1'
  'WinDivert.dll'='16abd6a029e65557c6a309bea7b13bf81fff4e193567582e1cddbf6719f323e0'
  'WinDivert64.sys'='8da085332782708d8767bcace5327a6ec7283c17cfb85e40b03cd2323a90ddc2'
  'winws2.exe'='9f03a077ddf22cc5704176bd5c2bcbf54246f83bf3f04d001301f91e2408ed2d'
  'wssize-compensate.lua'='c35f447284eca0c3f17ac8520e004ef88230a74be3863e5dd6ece2d9a8e7b02a'
  'wssize-retry.lua'='e4b9c19ce54f1ff5a6e8cd775147fc6e43d8bfeb6f1865210ee67a264a67608e'
  'zapret-antidpi.lua'='89f7185d50f9313fd0678ee71edfee96b1d5a88925226067824ee0396f2d9bee'
  'zapret-lib.lua'='e5a0e83ca363f8df8ff8e7460fa1dc5e3b4a930932be1048593a9465fffbd944'
 }}
 foreach($key in $expected.Keys){
  $sha=[Security.Cryptography.SHA256]::Create()
  try{$hash=[BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes("$folder\$key"))).Replace('-','')}finally{$sha.Dispose()}
  if($hash -ne $expected[$key]){throw "Не совпала контрольная сумма $key"}
 }
}
function Profile($n){
 if($n -lt 1 -or $n -gt $profiles.Count){throw 'Неверный номер профиля'}
 $profiles[($n-1)]
}
function Engine($n){
 if((Profile $n).engine -eq 2){return 'bin2'}
 return 'bin'
}
function Binary($n){
 if((Profile $n).engine -eq 2){return 'winws2.exe'}
 return 'winws.exe'
}
function Options($n,$dest=''){
 $line=(Profile $n).args
 if(Test-Path -LiteralPath "$root\ip.off"){$line=$line.Replace('ipset-all.txt','ipset-empty.txt')}
 if($game){$line=$line.Replace('%GModeRange%','1024-65535').Replace('%GameFilter%','1024-65535')}
 else{$line=$line.Replace('%GModeRange%','0').Replace('%GameFilter%','12')}
 if($line -match '[%"^]' -or !$line.StartsWith('--wf-')){throw 'Ошибка параметров'}
 if(!$dest){return $line}
 $parts=foreach($arg in $line.Split(' ')){
   if($arg -match '^(--[\w-]+=)(@?)(\.\.\\lists\\)?([\w.-]+\.(?:bin|txt|lua))$'){
    $sub=if($Matches[3]){'lists'}else{Engine $n}
    $file=Join-Path "$dest\$sub" $Matches[4]
    if(!(Test-Path -LiteralPath $file -PathType Leaf)){throw "Нет файла $file"}
    '"'+$Matches[1]+$Matches[2]+$file+'"'
   }elseif($arg -match '\.(bin|txt|lua)$'){throw "Неизвестный путь $arg"}else{$arg}
 }
 $parts -join ' '
}
function Selected {
 if(Test-Path -LiteralPath $choice){
  $val=[IO.File]::ReadAllText($choice).Trim()
  if($val -match '^[1-9]\d{0,6}$' -and [int]$val -le $profiles.Count){return [int]$val}
 }
 return 1
}
function EnsureFree {
 if(Get-Process -Name winws,winws2 -ErrorAction SilentlyContinue){throw 'Уже работает winws. Остановите его перед тестом или запуском. В «Автозапуске» нажмите «Временно остановить».'}
}
function Launch($n,[switch]$Hidden){
 EnsureFree
 $style=if($Hidden){'Hidden'}else{'Normal'}
 $bin=Join-Path $root (Engine $n)
 $exe=Join-Path $bin (Binary $n)
 $p=Start-Process -FilePath $exe -WorkingDirectory $bin -ArgumentList (Options $n) -PassThru -WindowStyle $style
 return $p
}
function Finish($p){
 if($p -and !$p.HasExited){$p.Kill();$p.WaitForExit()}
 if($p){$p.Dispose()}
}
function ServiceInfo {
 $info=Get-CimInstance Win32_Service -Filter "Name='$svc'"
 if($info -and !$info.PathName.StartsWith(('"'+$base+'\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Имя службы занято другой программой'}
 return $info
}
function Halt {
 Stop-Service -Name $svc -ErrorAction Stop
 (Get-Service $svc).WaitForStatus('Stopped',[timespan]::FromSeconds(15))
}
function Boot {
 EnsureFree
 Start-Service -Name $svc
 (Get-Service $svc).WaitForStatus('Running',[timespan]::FromSeconds(15))
 Start-Sleep -Seconds 2
 if((Get-Service $svc).Status -ne 'Running'){throw 'Служба завершилась при запуске'}
}
function UnregisterClean {
 & "$env:SystemRoot\System32\sc.exe" delete $svc | Out-Host
 if($LASTEXITCODE){throw 'Не удалось удалить регистрацию службы'}
}
function Manage($op,$n){
 $old=ServiceInfo
 if($op -ne 'Install' -and !$old){throw 'Служба не установлена'}
 switch($op){
  'Stop'{Halt;return}
  'Start'{Boot;return}
  'Remove'{Halt;UnregisterClean;Write-Host "Автозапуск удалён. Резервные файлы оставлены в $base";return}
  'Install'{}
  default{throw 'Неизвестная команда'}
 }
 $item=Profile $n
 $dest=Join-Path $base ([guid]::NewGuid().ToString('N'))
 if((Test-Path -LiteralPath $base) -and ((Get-Item -LiteralPath $base -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Недопустимый каталог службы'}
 New-Item -Path $dest -ItemType Directory -Force | Out-Null
 $folder=Engine $n
 $app=Binary $n
 foreach($sub in $folder,'lists'){
  New-Item -ItemType Directory -Path "$dest\$sub" | Out-Null
  Get-ChildItem -LiteralPath "$root\$sub" -File | Where-Object {$_.Extension -in '.txt','.bin','.lua' -or $_.Name -in 'winws.exe','winws2.exe','WinDivert.dll','WinDivert64.sys','cygwin1.dll'} | Copy-Item -Destination "$dest\$sub"
 }
 VerifyCore "$dest\$folder"
 $opts=Options $n $dest
 $path='"'+$dest+"\$folder\$app"+'" '+$opts
 $test=Start-Process -FilePath "$dest\$folder\$app" -ArgumentList "--dry-run $opts" -WorkingDirectory "$env:SystemRoot\System32" -WindowStyle Hidden -PassThru -Wait
 if($test.ExitCode -ne 0){throw 'Ядро отклонило параметры службы'}
 $running=$old -and $old.State -eq 'Running'
 $changed=$false
 $created=$false
 try{
  if($running){Halt;$changed=$true}
  EnsureFree
  if($old){
   $r=Invoke-CimMethod -InputObject $old -MethodName Change -Arguments @{PathName=$path;StartMode='Automatic'}
   if($r.ReturnValue){throw "Ошибка настройки $($r.ReturnValue)"}
   $changed=$true
  }else{
   New-Service -Name $svc -BinaryPathName $path -DisplayName 'Запрет' -StartupType Automatic | Out-Null
   $created=$true
  }
  Boot
  [IO.File]::WriteAllText("$dest\profile.txt","$n • $($item.name)")
  Write-Host "Автозапуск включён. Профиль $n • $($item.name)" -ForegroundColor Green
 }catch{
  $reason=$_.Exception.Message
  if($created){Halt;UnregisterClean}
  elseif($old -and $changed){
   Halt
   $r=Invoke-CimMethod -InputObject $old -MethodName Change -Arguments @{PathName=$old.PathName}
   if($r.ReturnValue){throw 'Не удалось восстановить параметры службы'}
   if($running){Boot}
  }
  throw $reason
 }
}
. "$root\Search.ps1"
if($Check){
 InitializeMeasurements
 VerifyCore $bin;VerifyCore "$root\bin2"
 foreach($n in 1..$profiles.Count){$null=Options $n $root}
 Write-Host "OK $($profiles.Count)"
 return
}

if($Action -eq 'Menu'){return}
$log=if($Action -eq 'Test'){"$root\network.log"}else{"$root\action.log"}
function Write-Host([string]$Object,[string]$ForegroundColor,[switch]$NoNewline){
 [IO.File]::AppendAllText($log,$Object+$(if(!$NoNewline){"`r`n"}),[Text.Encoding]::UTF8)
}
try{
 if($Action -in 'Run','Scan','Install','Start','Stop','Remove' -and !$admin){throw 'Нужны права администратора'}
 VerifyCore $bin
 VerifyCore "$root\bin2"
 switch($Action){
  'Run'{
   $p=Launch $Number -Hidden
   try{
    Write-Host "Запущен профиль №$Number. Для завершения нажмите «Остановить»."
    while(!$p.WaitForExit(350)){if(Test-Path -LiteralPath "$root\cancel.flag"){break}}
    if($p.HasExited -and $p.ExitCode){throw "Ядро завершилось с кодом $($p.ExitCode)"}
   }finally{Finish $p}
   Write-Host 'Остановлено'
  }
  'Scan'{SearchProfiles $Number}
  'Test'{
   Add-Type -AssemblyName System.Net.Http
   [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
   $data=@(Probe @(AllNetworkTargets) 2 4)
   SaveNetwork $data
   Write-Host "Проверено • $($data.Count)"
  }
  default{Manage $Action $Number;Write-Host 'Операция со службой завершена'}
 }
}catch{Write-Host "Ошибка • $($_.Exception.Message)";exit 1}

