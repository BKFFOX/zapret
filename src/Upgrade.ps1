param([version]$Version,[string]$Digest,[int]$MenuPid)
$ErrorActionPreference='Stop'
function ReleaseInfo($r,[version]$current){
 if($r.draft -or $r.prerelease -or $r.tag_name -cnotmatch '^v(\d+\.\d+\.\d+)$'){return}
 $v=[version]$Matches[1]
 if($v -le $current){return}
 $a=@($r.assets|Where-Object name -CEQ "Zapret-$v.zip")
 if($a.Count -ne 1 -or $a[0].digest -notmatch '^sha256:([a-f0-9]{64})$'){throw 'Не удалось проверить данные выпуска'}
 [pscustomobject]@{Version=$v;Hash=$Matches[1]}
}
function ApplyPackage($dir,$zip,$expected,$hash){
 if((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $hash){throw 'Контрольная сумма не совпала.'}
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $backup=Join-Path $dir ('.backup-'+[guid]::NewGuid().ToString('N'))
 $stage="$backup\new"
 $done=New-Object Collections.ArrayList
 $files=@()
 try{
  $archive=[IO.Compression.ZipFile]::OpenRead($zip)
  try{
   $size=0
   foreach($entry in $archive.Entries){
    if(!$entry.Name){continue}
    if($entry.FullName -notmatch '^Запрет/((?:(?:bin2?|lists(?:/windivert\.filter)?)/)?[\p{L}0-9_ .-]+)$'){throw "Недопустимый путь $($entry.FullName)"}
    $name=$Matches[1]
    if($name -match '(^|/)\.|[. ]$' -or $files -contains $name){throw 'Некорректный архив'}
    if($name -match '^lists/|^bin2?/autohostlist\.txt$|^ip-revision.txt$'){
     if(Test-Path -LiteralPath "$dir\$name"){continue}
    }elseif($name -notmatch '^(bin2?/|[\p{L}0-9_ -]+\.(ps1|exe|ico|xaml|cs|cmd)$|profiles\.json$|Прочти меня\.txt$|Источники\.txt$|LICENSE[^/]*\.txt$|VERSION$)'){throw "Неизвестный файл $name"}
    $size+=$entry.Length
    if($size -gt 250MB){throw 'Слишком большой архив'}
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$stage\$name"))
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,"$stage\$name")
    $files+=$name
   }
  }finally{$archive.Dispose()}
  foreach($required in 'Запрет.exe','App.ps1','Menu.ps1','Upgrade.ps1','Window.xaml','profiles.json','VERSION','bin/winws.exe','bin2/winws2.exe'){
   if($files -notcontains $required){throw "Нет файла $required"}
  }
  if([IO.File]::ReadAllText("$stage\VERSION").Trim() -ne "$expected"){throw 'Неверная версия'}
  foreach($folder in 'bin','bin2','lists','lists\windivert.filter'){
   if((Get-Item -LiteralPath "$dir\$folder").Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Ссылка вместо каталога'}
  }
  foreach($name in $files){
   $to="$dir\$name"
   if([IO.File]::Exists($to)){
    if([IO.File]::GetAttributes($to) -band [IO.FileAttributes]::ReparsePoint){throw 'Ссылка вместо файла'}
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$backup\$name"))
    [IO.File]::Replace("$stage\$name",$to,"$backup\$name")
   }else{[IO.File]::Move("$stage\$name",$to)}
   [void]$done.Add($name)
  }
  & "$PSHOME\powershell.exe" -NoProfile -ExecutionPolicy RemoteSigned -File "$dir\Menu.ps1" -Check
  if($LASTEXITCODE){throw 'Не пройдена проверка файлов'}
  & "$PSHOME\powershell.exe" -STA -NoProfile -ExecutionPolicy RemoteSigned -File "$dir\App.ps1" -Preview
  if($LASTEXITCODE){throw 'Не удалось проверить интерфейс'}
 }catch{
  $reason=$_.Exception.Message
  $done.Reverse()
  foreach($name in $done){
   if([IO.File]::Exists("$backup\$name")){[IO.File]::Copy("$backup\$name","$dir\$name",$true)}
   else{[IO.File]::Delete("$dir\$name")}
  }
  throw $reason
 }
}
if(!$MenuPid){return}
$dir=$PSScriptRoot
$zip=Join-Path $dir ('.download-'+[guid]::NewGuid().ToString('N')+'.zip')
try{
 if($Digest -notmatch '^[a-f0-9]{64}$' -or "$Version" -notmatch '^\d+\.\d+\.\d+$'){throw 'Неверная версия или контрольная сумма'}
 $process=Get-Process -Id $MenuPid -ErrorAction SilentlyContinue
 if($process -and !$process.WaitForExit(30000)){throw 'Закройте меню и повторите обновление'}
 Start-Sleep -Milliseconds 800
 [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
 Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/BKFFOX/zapret/releases/download/v$Version/Zapret-$Version.zip" -TimeoutSec 120 -OutFile $zip
 ApplyPackage $dir $zip $Version $Digest
}catch{
 Add-Type -AssemblyName PresentationFramework
 [void][Windows.MessageBox]::Show($_.Exception.Message,'Не удалось обновить Запрет')
}finally{[IO.File]::Delete($zip)}
Start-Process -FilePath "$dir\Запрет.exe" -WorkingDirectory $dir -WindowStyle Hidden
