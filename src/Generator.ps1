# Конструктор принимает только типизированные числовые параметры и проверенные имена доменов.
$recipeFile=Join-Path $root 'recipes.txt'
$stock=@($profiles)
# Поддержка ранее сохранённых номеров
function ParameterSet([int]$index){
 if($index -lt 0 -or $index -gt 255){throw 'Неверный номер набора'}
 # Нечётный шаг даёт полный обход без повторов и чередует методы.
 $v=($index*157)%256
 $mode=@('multisplit','multidisorder')[$v%2]
 $pos=@('1','midsld','1,midsld','2','host+1','1,host+1','sniext+1','1,host+1,midsld')[(($v -shr 1) -band 7)]
 $overlap=@(0,1,568,681)[(($v -shr 4) -band 3)]
 $extra=($v -shr 6)
 $f=''
 if($extra){
  $mode='fake,'+$mode
  $repeat=@(0,2,4,6)[$extra]
  $f=" --dpi-desync-repeats=$repeat --dpi-desync-fooling=badseq"
 }
 $a="--dpi-desync=$mode --dpi-desync-split-pos=$pos$f"
 if($overlap){$a+=" --dpi-desync-split-seqovl=$overlap"}
 return $a
}
function MakeProfile([string]$key,[int]$id){
 $pairs=@($key.Split(';'))
 if(!$pairs.Count -or $pairs.Count -gt 7){throw 'Неверное количество сайтов'}
 $rules=foreach($pair in $pairs){
  if($pair -notmatch '^([a-z0-9.-]{3,253}):([0-9]{1,3}|g[0-9,-]{7,30})$'){throw 'Неверная запись профиля'}
  $hostName=$Matches[1];$num=$Matches[2]
  $rule=if($num.StartsWith('g')){ExpandGene $num}else{ParameterSet ([int]$num)}
  if($hostName -ne (SiteHost $hostName)){throw 'Неверное доменное имя'}
  "--filter-tcp=443 --hostlist-domains=$hostName --hostlist-exclude=..\lists\list-exclude-user.txt $rule"
 }
 $template=$stock[3].args
 $cut=$template.IndexOf('--filter-udp=')
 if($cut -lt 1){throw 'Нет основного фильтра'}
 $line=$template.Substring(0,$cut)+($rules -join ' --new ')+' --new '+$template.Substring($cut)
 [pscustomobject]@{name="Автопрофиль $($id-$standard)";args=$line;engine=1;recipe=$key}
}
function ReloadProfiles{
 $script:profiles=@($stock)
 $script:recipeIDs=@{}
 if(Test-Path -LiteralPath $recipeFile){
  $generated=foreach($key in [IO.File]::ReadAllLines($recipeFile)){
   $id=$standard+1+$script:recipeIDs.Count
   if($script:recipeIDs.ContainsKey($key)){throw 'В сохранённых профилях повторяется номер'}
   $item=MakeProfile $key $id
   $script:recipeIDs[$key]=$id
   $item
  }
  if($generated){$script:profiles+=@($generated)}
 }
}
function SaveVariant($key){
 if($script:recipeIDs.ContainsKey($key)){return $script:recipeIDs[$key]}
 $id=$script:profiles.Count+1
 $item=MakeProfile $key $id
 [IO.File]::AppendAllText($recipeFile,$key+[Environment]::NewLine)
 $script:profiles+=@($item)
 $script:recipeIDs[$key]=$id
 return $id
}
function WriteState($file,$value){
 $tmp=$file+'.tmp'
 [IO.File]::WriteAllText($tmp,($value | ConvertTo-Json -Depth 5 -Compress))
 if([IO.File]::Exists($file)){[IO.File]::Replace($tmp,$file,$file+'.bak')}else{[IO.File]::Move($tmp,$file)}
}
function DomainMap($targets){
 $domains=[ordered]@{}
 foreach($t in $targets){
  $fields=$t.Split('|')
  $domain=SiteHost $fields[1]
  if(!$domains.Contains($domain)){$domains[$domain]=@()}; $domains[$domain]+=$fields[0]
 }
 return $domains
}
function GeneratorPath($domains){
 $hash=[Security.Cryptography.SHA256]::Create()
 try{
  $bytes=[Text.Encoding]::UTF8.GetBytes((@($domains.Keys | Sort-Object) -join ';'))
  $name=[BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','').Substring(0,24)
 }finally{$hash.Dispose()}
 return "$root\search-$name.json"
}
function Stopped{Test-Path -LiteralPath "$root\cancel.flag"}
function RecordTrial($num,$targets,$round,$records){
 if(Stopped){return}
 EnsureFree
 try{$row=Trial $num $targets $round}
 catch{Write-Host "Ошибка варианта $num • $($_.Exception.Message)";return}
 [void]$records.Add($row)
 $row | Export-Csv -LiteralPath $report -Append -NoTypeInformation -Encoding UTF8
 return $row
}
# Строка хранит только числа. Никаких команд из файла состояния.
function ExpandGene([string]$gene){
 if($gene -notmatch '^g([01])-(\d{1,3})-([0-6])-(\d{1,3}(?:,\d{1,3}){0,3})$'){throw 'Неизвестный формат стратегии'}
 $method=@('multisplit','multidisorder')[[int]$Matches[1]]
 $over=[int]$Matches[2];$rep=[int]$Matches[3];$points=$Matches[4].Split(',')
 if($over -gt 768){throw 'Недопустимое перекрытие'}
 $parts=foreach($part in $points){
  $i=[int]$part
  if($i -ge 1 -and $i -le 64){[string]$i}
  elseif($i -ge 101 -and $i -le 105){@('host','host+1','midsld','sniext+1','endhost')[$i-101]}
  else{throw 'Недопустимая позиция'}
 }
 $tail=''
 if($rep){$method='fake,'+$method;$tail=" --dpi-desync-repeats=$rep --dpi-desync-fooling=badseq"}
 if($over){$tail+=" --dpi-desync-split-seqovl=$over"}
 "--dpi-desync=$method --dpi-desync-split-pos=$($parts -join ',')$tail"
}
function GetPoint{
 if($rng.Next(100) -lt 40){return $rng.Next(101,106)}
 if($rng.Next(2)){return $rng.Next(1,9)}
 $rng.Next(1,65)
}
function NewGene($parents,[int]$change){
 if(!$parents.Count -or $rng.Next(100) -lt $change){
  $method=$rng.Next(2)
  $over=if($rng.Next(2)){$rng.Next(1,769)}else{0}
  $rep=if($rng.Next(2)){$rng.Next(1,7)}else{0}
  $n=$rng.Next(1,5)
  $points=@(for($j=0;$j -lt $n;$j++){GetPoint})
 }else{
  $a=$parents[$rng.Next([math]::Min(3,[int]$parents.Count))].gene.Split('-')
  $b=$parents[$rng.Next($parents.Count)].gene.Split('-')
  $method=[int]$a[0].Substring(1)
  $over=[int]$a[1]
  $rep=[int]$b[2]
  $points=@($a[3].Split(',') | ForEach-Object {[int]$_})
  $other=$b[3].Split(',')
  if($rng.Next(2)){$points[$rng.Next($points.Count)]=[int]$other[$rng.Next($other.Count)]}
  $changes=1+$rng.Next(1+[int]($change/30))
  for($j=0;$j -lt $changes;$j++){
   switch($rng.Next(6)){
    0 {$method=1-$method}
    1 {$over=[math]::Min(768,[math]::Max(0,($over+$rng.Next(-96,97))))}
    2 {$rep=$rng.Next(7)}
    3 {if($points.Count -lt 4){$points+=@(GetPoint)}else{$points=@($points[0..2])}}
    4 {$points[$rng.Next($points.Count)]=GetPoint}
    5 {if($points.Count -gt 1){$points=@($points[1..($points.Count-1)])}else{$points=@(GetPoint)}}
   }
  }
 }
 $pos=($points | Sort-Object -Unique) -join ','
 "g$method-$over-$rep-$pos"
}
function GeneratorOptions{
 $cfg=@{budget=0;pace=1;explore=1;remember=$true}
 if(Test-Path -LiteralPath "$root\generator-settings.json"){
  try{
   $saved=Get-Content -LiteralPath "$root\generator-settings.json" -Raw -Encoding UTF8 | ConvertFrom-Json
   foreach($n in 'budget','pace','explore'){
    if($saved.$n -in 0,1,2,3){$cfg[$n]=[int]$saved.$n}
   }
   if($null -ne $saved.group -and $saved.group -in 0,1,2,3,4,5){$cfg.group=[int]$saved.group}
   if($saved.remember -is [bool]){$cfg.remember=$saved.remember}
  }catch{}
 }
 $cfg
}
function RunGenerator($targets,$records,$limit,$restart){
 $cfg=GeneratorOptions
 $delay=@(1,2,5,10)[$cfg.pace]
 $explore=@(10,30,55,80)[$cfg.explore]
 $domains=DomainMap $targets
 $path=(GeneratorPath $domains).Replace('search-','adaptive-')
 $rng=New-Object Random
 $recent=New-Object 'Collections.Generic.Queue[string]'
 $pool=@{}
 $held=@{}
 $total=0L
 $best=0
 $stale=0
 foreach($domain in $domains.Keys){$pool[$domain]=@()}
 if(!$restart -and (Test-Path -LiteralPath $path)){
  $state=Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
  $total=[long]$state.total
  $best=[int]$state.best
  $stale=[int]$state.stale
  foreach($domain in $domains.Keys){
   foreach($entry in $state.pool.$domain){
    $null=ExpandGene $entry.gene
    $pool[$domain]+=$entry
   }
   if($cfg.remember -and $state.held.$domain){
    $null=ExpandGene $state.held.$domain
    $held[$domain]=$state.held.$domain
   }
  }
  foreach($v in $state.recent){if($v){$recent.Enqueue([string]$v)}}
 }
 $attempt=0L
 $errors=0
 $evolving=$true
 $old=@($script:profiles)
 $id=$old.Count+1
 $live="$root\generator-live.json"
 $names=@($domains.Keys | Sort-Object @{Expression={$_.Length};Descending=$true},@{Expression={$_}})
 while(!$limit -or $attempt -lt $limit){
  if(Stopped){return 'Поиск остановлен'}
  $strength=[math]::Min(90,($explore+[int]([math]::Floor($stale/6)*10)))
  $tries=0
  do{
   $map=@{}
   foreach($domain in $names){
    if($held.ContainsKey($domain) -and $tries -lt 6){$map[$domain]=$held[$domain]}
    else{
     $parents=@($pool[$domain])
     if($tries -gt 3){$parents=@()}
     $map[$domain]=NewGene $parents $strength
    }
   }
   $key=($names | ForEach-Object {$_+':'+$map[$_]}) -join ';'
   $tries++
  }while($recent.Contains($key))
  $attempt++;$total++
  $status=@{attempt=$attempt;total=$total;limit=$limit;best=$best;count=$targets.Count;held=$held.Count;sites=$domains.Count;strength=$strength;round=1;stage='Проверяю новый профиль';last=''}
  $history=New-Object Collections.ArrayList
  $wins=@{};$latency=@{}
  foreach($domain in $names){$wins[$domain]=0;$latency[$domain]=0}
  $valid=$true
  $passed=$false
  try{
   $script:profiles=$old+@(MakeProfile $key $id)
   foreach($round in 1..3){
    if(Stopped){return 'Поиск остановлен'}
    $status.round=$round
    if($round -gt 1){$status.stage='Подтверждаю результат'}
    WriteState $live $status
    EnsureFree
    try{$row=Trial $id $targets $round}catch{
     $valid=$false;$status.last=$_.Exception.Message;break
    }
    [void]$history.Add($row)
    foreach($domain in $names){
     $all=$true
     foreach($label in $domains[$domain]){
      if($row.Details -notmatch ('(^| )'+$label+'=OK( |$)')){$all=$false}
     }
     if($all){$wins[$domain]++;$firstLabel=$domains[$domain][0]
      $latency[$domain]+=if($row.Timings -and $row.Timings[$firstLabel]){[int]$row.Timings[$firstLabel]}else{[int]$row.Ms}}
    }
    $status.last=$row.Details
    if($row.Hits -gt $best){$best=$row.Hits;$stale=0}
    if($row.Hits -ne $targets.Count){break}
    if($round -eq 3){$passed=$true}
   }
  }finally{$script:profiles=$old}
  if($valid){
   $errors=0
   foreach($domain in $names){
    $gene=$map[$domain]
    $good=$wins[$domain]
    $perfect=$good -eq $history.Count
    if($perfect -and $cfg.remember){$held[$domain]=$gene}else{$held.Remove($domain)}
    $prev=@($pool[$domain] | Where-Object gene -eq $gene)
    $success=$good;$tested=$history.Count;$time=$latency[$domain]
    if($prev.Count){$success+=$prev[0].success;$tested+=$prev[0].tested;$time+=$prev[0].time}
    $score=1000*($success+0.2)/($tested+1)-[math]::Min(40,($time/[math]::Max(1,$success))/100)
    $member=[pscustomobject]@{gene=$gene;success=$success;tested=$tested;time=$time;score=$score}
    $rest=@($pool[$domain] | Where-Object gene -ne $gene)
    $pool[$domain]=@((@($member)+$rest) | Sort-Object score -Descending | Select-Object -First 6)
   }
  }else{
   $errors++
   if($errors -ge 3){throw "Три ошибки запуска подряд. $($status.last)"}
  }
  $stale++
  $recent.Enqueue($key)
  if($recent.Count -gt 512){[void]$recent.Dequeue()}
  if(Stopped){return "Поиск остановлен"}
  if($passed){
   $savedId=SaveVariant $key
   foreach($r in $history){
    $r.ID=$savedId;$r.Profile=(Profile $savedId).name
    [void]$records.Add($r)
    $r | Select-Object Round,ID,Profile,Hits,Ms,Details,Samples,TotalMs | Export-Csv -LiteralPath $report -Append -NoTypeInformation -Encoding UTF8
   }
   $status.stage="Найден профиль №$savedId"
  }else{$status.stage='Учитываю результаты проверки'}
  $status.held=$held.Count;$status.best=$best
  WriteState $live $status
  WriteState $path @{total=$total;pool=$pool;held=$held;recent=$recent.ToArray();best=$best;stale=$stale}
  if($passed){return "Профиль №$savedId прошёл все проверки три раза подряд."}
  if(Stopped){return 'Поиск остановлен'}
  if(!$limit -or $attempt -lt $limit){
   for($i=0;$i -lt 5*$delay;$i++){
    if(Stopped){return 'Поиск остановлен'}
    Start-Sleep -Milliseconds 200
   }
  }
 }
 return "Проверено новых стратегий • $attempt. Лучший замер • $best из $($targets.Count). Нажмите «Продолжить генерацию» для следующей серии."
}
