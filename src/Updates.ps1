param([switch]$Refresh)
$ErrorActionPreference='Stop'
$r=$PSScriptRoot
$log=if($Refresh){"$r\refresh.log"}else{"$r\versions.log"}
[IO.File]::WriteAllText($log,"Проверка   •   $(Get-Date -Format 'dd.MM.yyyy HH:mm')"+[Environment]::NewLine)
function Note($msg){[IO.File]::AppendAllText($log,$msg+[Environment]::NewLine)}
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
function Fetch($url){(Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 15 -UserAgent 'ZapretClean/3.0').Content}
function StoreList($name,$data){
 $path="$r\lists\$name"
 [IO.File]::WriteAllLines($path+'.new',[string[]]$data)
 [IO.File]::Replace($path+'.new',$path,$path+'.bak')
 Note "Обновлён $name   •   $($data.Count) строк"
}
if(!$Refresh){
 $items=[ordered]@{'bol-van/zapret'='v72.13';'bol-van/zapret2'='v1.0.9';'Flowseal/zapret-discord-youtube'='2.0.0';'basil00/WinDivert'='v2.2.2'}
 Add-Type -AssemblyName System.Net.Http
 $client=[Net.Http.HttpClient]::new()
 $client.DefaultRequestHeaders.UserAgent.ParseAdd('Zapret/4.0')
 $client.Timeout=[TimeSpan]::FromSeconds(15)
 $pending=@{}
 try{
  # Issue all reads before awaiting any result. Only this process writes versions.log.
  foreach($repo in $items.Keys){
   $pending[$repo]=$client.GetStringAsync("https://api.github.com/repos/$repo/releases/latest")
  }
  $ipTask=$client.GetStringAsync('https://api.github.com/repos/V3nilla/IPSets-For-Bypass-in-Russia/commits/main')
  foreach($repo in $items.Keys){
   try{
    $tag=($pending[$repo].GetAwaiter().GetResult() | ConvertFrom-Json).tag_name
    if(!$tag){throw 'Нет версии'}
    if($tag -eq $items[$repo]){Note "$repo   •   $tag   актуально"}else{Note "$repo   •   установлено $($items[$repo]), на GitHub $tag"}
   }catch{Note "$repo   •   не удалось получить версию"}
  }
  try{
   $sha=($ipTask.GetAwaiter().GetResult() | ConvertFrom-Json).sha
   if($sha -notmatch '^[a-f0-9]{40}$'){throw 'Неизвестная ревизия'}
   if($sha -eq [IO.File]::ReadAllText("$r\ip-revision.txt").Trim()){Note 'IPSets   •   версия совпадает'}else{Note 'IPSets   •   доступна новая ревизия'}
  }catch{Note 'IPSets   •   не удалось получить версию'}
 }finally{$client.Dispose()}
 Note 'Проверка завершена'
 return
}
try{
 $sha=(Fetch 'https://api.github.com/repos/V3nilla/IPSets-For-Bypass-in-Russia/commits/main' | ConvertFrom-Json).sha
 if($sha -notmatch '^[a-f0-9]{40}$'){throw 'Неизвестная ревизия'}
  $raw=Fetch "https://raw.githubusercontent.com/V3nilla/IPSets-For-Bypass-in-Russia/$sha/ipset-all.txt"
  $set=New-Object 'Collections.Generic.HashSet[string]'
  foreach($line in ($raw -split '\r?\n')){
   $x=$line.Trim()
   if(!$x -or $x.StartsWith('#')){continue}
   if($x -notmatch '^([a-fA-F0-9.:]+)/([0-9]{1,3})$'){throw "Ошибка CIDR $x"}
   $ip=[Net.IPAddress]::Parse($Matches[1])
   $bits=[int]$Matches[2]
   $a=$ip.GetAddressBytes()
   if($a.Length -eq 4){
    if($bits -lt 8 -or $bits -gt 32 -or $a[0] -ge 224 -or $x -match '^(0|10|127|192\.168|172\.(1[6-9]|2\d|3[01])|169\.254|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7]))\.'){continue}
   }elseif($bits -lt 12 -or $bits -gt 128 -or $a[0] -lt 32 -or $a[0] -gt 63){continue}
   [void]$set.Add($x)
  }
  if($set.Count -lt 10000){throw 'Получен неполный список'}
  StoreList 'ipset-all.txt' @($set)
  [IO.File]::WriteAllText("$r\ip-revision.txt",$sha)
}catch{Note "IPSets • $($_.Exception.Message)"}
if($Refresh){
 try{
  $cf=(Fetch 'https://api.cloudflare.com/client/v4/ips' | ConvertFrom-Json).result
  $ips=@($cf.ipv4_cidrs)+@($cf.ipv6_cidrs)
  if($ips.Count -lt 15 -or @($ips | Where-Object {$_ -notmatch '^[a-f0-9:.]+/\d{1,3}$'}).Count){throw 'Недопустимый ответ'}
  StoreList 'ipset-cloudflare.txt' $ips
 }catch{Note "Cloudflare • $($_.Exception.Message)"}
 foreach($name in 'list-google.txt','list-general.txt'){
  try{
   $raw=Fetch "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/lists/$name"
   $lines=@($raw -split '\r?\n' | Where-Object {$_})
   if($lines.Count -lt 5 -or @($lines | Where-Object {$_ -notmatch '^\^?[a-z0-9.-]+$'}).Count){throw 'Неверный формат списка'}
   StoreList "flow-$name" $lines
  }catch{Note "$name • $($_.Exception.Message)"}
 }
}
Note 'Проверка завершена'
