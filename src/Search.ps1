function SavedSiteTarget{
 $custom="$root\test-site.txt"
 if(Test-Path -LiteralPath $custom){
  $domain=SiteHost ([IO.File]::ReadAllText($custom))
  if($domain){"Site|https://$domain/|SITE"}
 }
}
function Targets([int]$g){
 if($g -eq 6){SavedSiteTarget;return}
 if($g -in 1,2,5){
  @('Discord','https://discord.com/api/v10/gateway','gateway\.discord\.gg') -join '|'
  @('DiscordCDN','https://cdn.discordapp.com/embed/avatars/0.png','PNG') -join '|'
 }
 if($g -in 1,3,5){
  @('YouTube','https://www.youtube.com/','youtube\.com|ytInitialData') -join '|'
  @('YTimg','https://i.ytimg.com/vi/jNQXAC9IVRw/hqdefault.jpg','JPEG') -join '|'
 }
 if($g -in 4,5){
  @('Steam','https://store.steampowered.com/','steampowered\.com') -join '|'
  @('Community','https://steamcommunity.com/','steamcommunity\.com') -join '|'
 }
}
function InitializeMeasurements{
 if(!('ZapretMetrics.Check' -as [type])){
  Add-Type -TypeDefinition ([IO.File]::ReadAllText("$root\Network.cs")) -ReferencedAssemblies System.Net.Http.dll,System.Core.dll,System.dll -ErrorAction Stop
 }
}
function AllNetworkTargets{
 @(SavedSiteTarget) + @(Targets 5) + @('Gateway|wss://gateway.discord.gg/?v=10&encoding=json|GATEWAY')
}
function SaveNetwork([object[]]$data){
 if(!$data.Count){throw 'Нет данных проверки'}
 $file="$root\network.csv"
 $tmp=$file+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
 $data | Export-Csv -LiteralPath $tmp -NoTypeInformation -Encoding UTF8
 if([IO.File]::Exists($file)){[IO.File]::Replace($tmp,$file,$file+'.bak')}else{[IO.File]::Move($tmp,$file)}
}
function Probe($targets,$round,[int]$echoes=0){
 InitializeMeasurements
 $check=[ZapretMetrics.Check]::new()
 try{
  $timeout=if($round -eq 1){5000}else{9000}
  $check.Run([string[]]$targets,$echoes,$timeout).GetAwaiter().GetResult()
 }finally{$check.Dispose()}
}
function Trial($id,$targets,$round){
 $proc=$null
 $name=if($id){(Profile $id).name}else{'Без программы'}
 if(!$evolving){Write-Host "  [$round] $id • $name" -NoNewline}
 try{
  EnsureFree
  if($id){
   $proc=Launch $id -Hidden
   Start-Sleep -Milliseconds 1550
   if($proc.HasExited){throw "Код запуска $($proc.ExitCode)"}
  }
  $res=@(Probe $targets $round 1)
  if($proc -and $proc.HasExited){throw 'Ядро остановилось'}
  $good=@($res | Where-Object OK)
  $ms=if($good.Count){[int](($good | Measure-Object Ms -Average).Average)}else{9999}
  $detail=($res | ForEach-Object {"$($_.Name)=$($_.Status)"}) -join ' '
  if(!$evolving){Write-Host "   $($good.Count)/$($targets.Count)   $detail"}
  $samples=@($res | Select-Object Name,Host,Address,OK,Ms,Status,PingMs,IcmpStatus,Sent,Received)
  $json=ConvertTo-Json -InputObject $samples -Compress -Depth 3
  $item=[pscustomobject]@{TotalMs=[long](($good | Measure-Object Ms -Sum).Sum);Samples=$json;Round=$round;ID=$id;Profile=$name;Hits=$good.Count;Ms=$ms;Details=$detail}
  if($evolving){
   $timings=@{}
   foreach($r in $res){$timings[$r.Name]=$r.Ms}
   Add-Member -InputObject $item -NotePropertyName Timings -NotePropertyValue $timings
  }
  $item
 }finally{Finish $proc}
}
function Rank($rows){
 $scores=foreach($set in ($rows | Group-Object ID)){
  $hits=($set.Group | Measure-Object Hits -Minimum -Sum)
  $valid=@($set.Group | Where-Object {[int]$_.Hits -gt 0})
  $mean=[double]::PositiveInfinity
  if($valid.Count){
   $sumTime=0.0
   foreach($v in $valid){
    if($null -ne $v.TotalMs -and "$($v.TotalMs)" -ne ''){$sumTime+=[double]$v.TotalMs}
    else{$sumTime+=[double]$v.Ms*[int]$v.Hits}
   }
   $mean=$sumTime/$hits.Sum
  }
  [pscustomobject]@{ID=[int]$set.Name;Worst=$hits.Minimum;Sum=$hits.Sum;Ms=$mean;Count=$set.Count}
 }
 $scores | Sort-Object @{Expression='Worst';Descending=$true},@{Expression='Sum';Descending=$true},Ms,ID
}
function Winner($rows){
 $targetCount=[regex]::Matches($rows[0].Details,'(\w+)=').Count
 $scores=@(Rank $rows | Where-Object Count -eq 3)
 $baseScore=$scores | Where-Object ID -eq 0
 if(!$baseScore){return 0}
 foreach($s in $scores){
  $lost=$false
  foreach($label in 'Discord','DiscordCDN','YouTube','YTimg','Steam','Community','Site'){
   $pattern='(^| )'+$label+'=OK'
   if(@($rows | Where-Object {$_.ID -eq 0 -and $_.Details -match $pattern}).Count -ge 2 -and @($rows | Where-Object {$_.ID -eq $s.ID -and $_.Details -match $pattern}).Count -lt 2){$lost=$true}
  }
  if(!$lost -and $s.ID -and $s.Worst -eq $targetCount -and $s.Sum -gt $baseScore.Sum -and $s.Worst -ge $baseScore.Worst){return $s.ID}
 }
 return 0
}
function SearchProfiles($code){
 InitializeMeasurements
 Add-Type -AssemblyName System.Net.Http
 [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
 EnsureFree
 $group=$code%10
 $targets=@(Targets $group)
 if(!$targets.Count){throw 'Нет целей'}
 $restart=$code -ge 10000
 $code=$code%10000
 $limit=@(0,20,50,100)[(GeneratorOptions).budget]
 $code=$code%1000
 $generate=$code -ge 100
 $code=$code%100
 $ids=if($code -ge 30){@()}elseif($code -ge 20){1..$standard}else{
  $common=108,85,91,99,104,1,4,16,39,75,78,81,82
  switch($group){
   2{2,6,9,10,38}
   3{5,29,33,84}
   4{3,12,13}
   default{2,5,6,29,84;if($group -eq 5){3}}
  }
  $common
 }
 $ids=@($ids | Where-Object {$_})
 Write-Host "Профилей • $($ids.Count). Проверяю доступность и сравниваю с исходным замером."
 $rows=New-Object Collections.ArrayList
 $first=Trial 0 $targets 1
 [void]$rows.Add($first)
 [IO.File]::Delete("$root\scan.done")
 $siteName=if($group -eq 6){([uri]$targets[0].Split('|')[1]).Host}else{''}
 [IO.File]::WriteAllText("$root\report-site.txt",[string]$siteName)
 $first | Export-Csv -LiteralPath $report -NoTypeInformation -Encoding UTF8
 [IO.File]::WriteAllText("$root\scan-summary.txt",'')
 foreach($round in 1..3){
  if($round -eq 2){$ids=@(0)+@(Rank $rows | Where-Object ID -gt 0 | Select-Object -First 5 -ExpandProperty ID)}
  foreach($id in $ids){
   if(Stopped){Write-Host 'Поиск прерван';return}
   $null=RecordTrial $id $targets $round $rows
  }
 }
 if(Stopped){return}
 $baseline=@($rows | Where-Object ID -eq 0)
 if($baseline.Count -ne 3){throw 'Неполная проверка без профиля. Повторите поиск.'}
 $baseOK=($baseline | Measure-Object Hits -Minimum).Minimum -eq $targets.Count
 $best=Winner $rows
 $note='Ни один проверенный профиль не прошёл все три проверки. Выбор сохранён.'
 if($baseOK){$note='Все цели уже отвечали без профиля в трёх замерах. Прежний выбор сохранён.'}
 if(!$best -and (($generate -and !$baseOK) -or $code -ge 30)){
  Write-Host 'Генератор запущен'
  $note=RunGenerator $targets $rows $limit $restart
  if(Stopped){Write-Host 'Поиск прерван. Прогресс сохранён.';return}
  $best=Winner $rows
  if($baseOK){$note+=' Все цели доступны и без профиля.'}
 }
 if($best){
  $note="Выбран №$best. Все цели доступны в трёх проверках. Нажмите «Запустить» или обновите автозапуск."
  [IO.File]::WriteAllText($choice,[string]$best)
 }
 [IO.File]::WriteAllText("$root\scan-summary.txt",$note)
 [IO.File]::WriteAllText("$root\scan.done",[string]$best)
 Write-Host $note
}
