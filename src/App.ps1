param([switch]$Preview,[switch]$Tray)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework
. "$PSScriptRoot\Menu.ps1"
[xml]$layout=[IO.File]::ReadAllText("$root\Window.xaml")
$w=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($layout))
$ui=@{}
foreach($el in $layout.SelectNodes('//*[@Name]')){$ui[$el.GetAttribute('Name')]=$w.FindName($el.GetAttribute('Name'))}
$ctx=@{n=(Selected);busy=$false;proc=$null;version=$null;mode='';building=$false;tick=0}
function Msg($s){$ui.notice.Visibility='Visible';$ui.journal.Text=[string]$s;$ui.journal.ScrollToEnd()}
function Ask($s){[Windows.MessageBox]::Show($w,$s,'Запрет','YesNo','Question') -eq 'Yes'}
function ReadText($f){if([IO.File]::Exists($f)){[IO.File]::ReadAllText($f)}else{''}}
function Flag($f,$on){if($on){[IO.File]::Delete("$root\$f")}else{[IO.File]::WriteAllText("$root\$f",'off')}}
function SaveTestSite{
 $domain=SiteHost $ui.site.Text
 [IO.File]::WriteAllText("$root\test-site.txt",$domain)
 $ui.site.Text=$domain
}
function MetricNumber($value){
 [double]::Parse(([string]$value).Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
}
function ShowMetric($value,$unit=' мс',[switch]$PingTime){
 if([string]::IsNullOrWhiteSpace([string]$value)){return '—'}
 $number=MetricNumber $value
 if($PingTime -and $number -lt 1){return '<1 мс'}
 return $number.ToString('0.##')+$unit
}
function ExplainMeasurement{
 $entry=$ui.netRows.SelectedItem
 if(!$entry){$ui.netInfo.Text='Выберите строку, чтобы увидеть IP и отдельные ответы.';return}
 $r=$entry.Source
 $detail=$entry.Title
 if($r.Host){$detail+="   •   $($r.Host)"}
 if($r.Address){$detail+="   •   $($r.Address)"}
 $ui.netHost.Text=$detail
 $info=if([int]$r.Sent -gt 0){
  $samples=($r.Samples -split ' ' | ForEach-Object {if($_ -eq '0'){'<1'}else{$_}}) -join '  ·  '
  "Ответы ICMP   $($r.Received) из $($r.Sent)     |     $samples мс"
 }elseif($r.IcmpStatus){$r.IcmpStatus}else{'Проверка ICMP ещё не выполнялась.'}
 if([int]$r.Sent -gt 0 -and $r.IcmpStatus -ne 'OK'){$info+="     |     $($r.IcmpStatus)"}
 if($r.Address -and [int]$r.Sent -gt 0){$info+=[Environment]::NewLine+"Для CMD     ping -n $($r.Sent) -l 32 -w 4000 $($r.Address)"}
 if($r.Status -and $r.Status -ne 'OK'){
  $info+=[Environment]::NewLine+"$($r.Protocol)   •   $($r.Status)"
  if($r.WebCode -and $r.WebCode -notmatch '^\d+$'){$info+="   $($r.WebCode)"}
 }
 if($r.Status -eq 'OK' -and [int]$r.Received -eq 0 -and [int]$r.Sent -gt 0){
  $info+=[Environment]::NewLine+'Сервис доступен, но ответов на пинг нет. Возможна фильтрация ICMP.'
 }
 $ui.netInfo.Text=$info
}
function NetworkView{
 $path="$root\network.csv"
 $data=@()
 if(Test-Path -LiteralPath $path){$data=@(Import-Csv -LiteralPath $path -Encoding UTF8)}
 $old=$data.Count -and !$data[0].Protocol
 $labels=[ordered]@{'Discord'='Discord · API';'DiscordCDN'='Discord · файлы';'Gateway'='Discord · шлюз';'YouTube'='YouTube · главная';'YTimg'='YouTube · фото';'Steam'='Steam · магазин';'Community'='Steam · сообщество';'Site'='Свой сайт'}
 $hits=@($data | Where-Object Status -eq 'OK').Count
 $ui.netTitle.Text=if($data.Count){"Доступно $hits из $($data.Count)"}else{'Проверьте соединение'}
 $stamp=if($data.Count){(Get-Item -LiteralPath $path).LastWriteTime.ToString('dd.MM.yyyy   HH:mm:ss')}else{''}
 $ui.netTime.Text=if($old){'Старый замер без ICMP. Запустите проверку заново.'}elseif($data.Count){"Последний замер   •   $stamp"}else{'Измерим пинг и проверим доступ к сайтам'}
 $previous=$ui.netRows.SelectedIndex
 $ui.netRows.Items.Clear()
 foreach($key in $labels.Keys){
  $r=$data | Where-Object Name -eq $key | Select-Object -First 1
  if(!$r -and $key -eq 'Site'){continue}
  $good=$r.Status -eq 'OK'
  $tone=if(!$r){'#718398'}elseif($good){'#087D68'}else{'#BC413F'}
  $protocol=if($key -eq 'Gateway'){'WSS'}else{'HTTPS'}
  $web=if($good){ShowMetric $r.Ms -PingTime}else{'—'}
  $status=if(!$r){'Нет данных'}elseif($good){'Доступен'}elseif($r.Status -like 'HTTP *'){$r.Status}elseif($r.Status -eq 'тайм-аут'){'Тайм-аут'}else{'Ошибка'}
  $title=$labels[$key]
  $hint=if($r.Host){$r.Host}else{'—'}
  $ping=ShowMetric $r.PingMs -PingTime
  $loss=ShowMetric $r.Loss ' %'
  $jitter=ShowMetric $r.Jitter
  $lossTone=if($r.Loss -and (MetricNumber $r.Loss) -gt 0){'#BB4232'}else{'#314860'}
  $item=[pscustomobject]@{Title=$title;Host=$hint;Status=$status;Tone=$tone;Ping=$ping;Loss=$loss;LossTone=$lossTone;Jitter=$jitter;Web=$web;Protocol=$protocol;Source=$r}
  [void]$ui.netRows.Items.Add($item)
 }
 $ui.netRows.SelectedIndex=if($previous -ge 0 -and $previous -lt $ui.netRows.Items.Count){$previous}else{0}
 ExplainMeasurement
 foreach($pair in 'miniD:Discord','miniY:YouTube','miniS:Steam'){
  $p=$pair.Split(':')
  $r=$data | Where-Object Name -eq $p[1] | Select-Object -First 1
  $tile=$ui[$p[0]]
  $tile.Text=if(!$r -or $old){'Нет замера'}else{"Пинг   $(ShowMetric $r.PingMs -PingTime)"}
  $tile.Foreground=if(!$r -or $old -or !$r.PingMs){'#657990'}else{'#185A97'}
  $ui[($p[0]+'Http')].Foreground=if(!$r -or $old){'#657990'}elseif($r.Status -ne 'OK'){'#AE4027'}else{'#087D68'}
  $ui[($p[0]+'Http')].Text=if(!$r -or $old){'Нажмите «Проверить сеть»'}elseif($r.Status -eq 'OK'){"Загрузка   $(ShowMetric $r.Ms -PingTime)"}else{"Сайт   ·   $($r.Status)"}
 }
 $ui.lastNet.Text=if($data.Count -and !$old){"Последняя проверка   •   $stamp"}else{'Данные появятся после проверки сети'}
}
function NetworkBusy($busy){
 $ui.reportRun.IsEnabled=!$busy -and !$ctx.busy
 foreach($key in 'retest','test','site','genSite','sampleCount'){$ui[$key].IsEnabled=!$busy}
 PlanView
 $ui.cancelNet.Visibility=if($busy){'Visible'}else{'Collapsed'}
 $ui.netProgress.Visibility=$ui.cancelNet.Visibility
 $ui.netTime.ToolTip='Потери и джиттер рассчитываются только по ICMP. Для большей выборки выберите 10 или 20 пакетов.'
 $ui.netRows.Opacity=if($busy){0.5}else{1.0}
 if(!$busy){$ui.netProgress.IsIndeterminate=$false}
}
function StartNetwork{
 Page 7
 if($ctx.net){return}
 if($ctx.busy -and $ctx.mode -ne 'Run'){Msg 'Сначала дождитесь завершения операции.';return}
 try{
  if($ui.groupBox.SelectedIndex -eq 5){SaveTestSite}
  InitializeMeasurements
  [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
  $count=@(4,10,20)[$ui.sampleCount.SelectedIndex]
  $ctx.net=[ZapretMetrics.Check]::new()
  $ctx.netStopped=$false
  $ctx.async=$ctx.net.Run([string[]]@(AllNetworkTargets),$count,9000)
  $ui.netTitle.Text='Измеряю пинг…'
  $ui.netTime.Text='В таблице остаётся предыдущий замер.'
  $ui.netProgress.Value=0
  NetworkBusy $true
  Msg 'Сначала измеряем пинг, затем загружаем данные сайтов. До завершения видны прошлые результаты.'
 }catch{
  if($ctx.net){$ctx.net.Dispose();$ctx.net=$null}
  NetworkBusy $false
  Msg $_.Exception.Message
 }
}
function NetworkTick{
 if(!$ctx.net){return}
 if(!$ctx.async.IsCompleted){
  if($ctx.netStopped){return}
  if($ctx.net.Phase -eq 'ICMP'){
   $ui.netTitle.Text="Пинг   ·   $($ctx.net.Completed) из $($ctx.net.Count)"
   $ui.netProgress.Value=100*$ctx.net.Completed/[math]::Max(1,$ctx.net.Count)
  }else{
   $ui.netTitle.Text='Проверяю доступ к сервисам…'
   $ui.netProgress.IsIndeterminate=$true
  }
  return
 }
 try{
  if($ctx.netStopped -or $ctx.async.IsCanceled){Msg 'Проверка остановлена. Прошлый замер сохранён.'}
  else{
   $data=$ctx.async.GetAwaiter().GetResult()
   SaveNetwork $data
   $ui.notice.Visibility=if($ctx.busy){'Visible'}else{'Collapsed'}
  }
 }catch{Msg $_.Exception.GetBaseException().Message}
 finally{
  $ctx.net.Dispose();$ctx.net=$null;$ctx.async=$null
  NetworkBusy $false
  NetworkView
  if($ctx.stopAfterNet){$ctx.stopAfterNet=$false;DoWork Stop}
 }
}

function ShowMain{
 $w.Show()
 $w.WindowState='Normal'
 [void]$w.Activate()
}
function StopActive{
 if($ctx.net){
  $ctx.netStopped=$true;$ctx.net.Cancel()
  if($ctx.running -and !$ctx.busy){$ctx.stopAfterNet=$true;return}
 }
 if($ctx.busy -and $ctx.mode -in 'Run','Scan'){
  [IO.File]::WriteAllText("$root\cancel.flag",'stop')
  $ui.state.Text='Останавливаю…'
 }elseif(!$ctx.busy -and $ctx.running){DoWork Stop}
}
function ExitMenu{
 if($ctx.busy){
  if($ctx.mode -in 'Run','Scan'){$ctx.closing=$true;StopActive;return}
  ShowMain;Msg 'Дождитесь завершения операции.';return
 }
 $ctx.quit=$true
 $w.Close()
}
function TrayStatus{
 if(!$ctx.icon){return}
 $ctx.icon.Text=if($ctx.running){'Запрет • служба работает'}elseif($ctx.busy){"Запрет • $($ui.state.Text)"}else{'Запрет • выключен'}
 $ctx.stopItem.Enabled=$ctx.running -or ($ctx.busy -and $ctx.mode -in 'Run','Scan')
 $ctx.startItem.Enabled=!$ctx.busy -and !$ctx.running
 $ctx.startItem.Text=if($ctx.svc){'Запустить службу'}else{"Запустить профиль №$($ctx.n)"}
 $ctx.exitItem.Text=if($ctx.running){'Выйти из меню, оставить службу'}else{'Завершить работу'}
}
function BuildTray{
 Add-Type -AssemblyName System.Windows.Forms
 $ctx.icon=New-Object Windows.Forms.NotifyIcon
 $ctx.icon.Icon=[Drawing.Icon]::new("$root\app.ico")
 $menu=New-Object Windows.Forms.ContextMenuStrip
 $open=$menu.Items.Add('Открыть Запрет')
 $open.Add_Click({ShowMain})
 $ctx.startItem=$menu.Items.Add('Запустить')
 $ctx.startItem.Add_Click({if($ctx.svc){DoWork Start}else{DoWork Run $ctx.n}})
 $ctx.stopItem=$menu.Items.Add('Остановить')
 $ctx.stopItem.Add_Click({StopActive})
 $ctx.exitItem=$menu.Items.Add('Выйти')
 $ctx.exitItem.Add_Click({ExitMenu})
 $ctx.icon.ContextMenuStrip=$menu
 $ctx.icon.Add_DoubleClick({ShowMain})
 TrayStatus
 $ctx.icon.Visible=$true
}

function PlanView {
 $g=$ui.groupBox.SelectedIndex
 if($g -lt 0){return}
 $site=$ui.site.Text.Trim()
 $custom=$g -eq 5
 $ui.scanCustom.Visibility=$ui.genCustom.Visibility=if($custom){'Visible'}else{'Collapsed'}
 $ui.scanSwitch.Visibility=$ui.genSwitch.Visibility=if($custom){'Collapsed'}else{'Visible'}
 $ui.scanToSite.IsEnabled=$ui.genToSite.IsEnabled=!$ctx.busy -and !$ctx.net
 $ui.applySite.Visibility=$ui.scanCustom.Visibility
 $ui.applySite.IsEnabled=$custom -and !$ctx.busy -and [bool]$site
 if(!$custom -or !$site){$ui.applySite.IsChecked=$false}
 if($custom){
  $count=0
  $targetLine='Введите домен или ссылку. Проверим только главную страницу этого сайта.'
  if($site){
   try{
    $hostName=SiteHost $site
    if($hostName){$count=1;$targetLine="Проверим только $hostName   ·   1 адрес"}
   }catch{$targetLine=$_.Exception.Message}
  }
 }else{
  $hosts=@(Targets ($g+1) | ForEach-Object {([uri]$_.Split('|')[1]).Host})
  $count=$hosts.Count
  $targetLine="Адресов для проверки — $count   ·   "+($hosts -join ', ')
 }
 $ui.scanTargets.Text=$targetLine
 $ui.genTargets.Text=$targetLine
 $profilesToTest=if($ui.full.IsChecked){$standard}else{@(18,18,17,16,19,18)[$g]}
 $budget=@(0,20,50,100)[[Math]::Max(0,$ui.budget.SelectedIndex)]
 $cap=if($budget){"до $budget попыток"}else{'без лимита до успеха или ручной остановки'}
 $ui.scanPlan.Text=if($ui.full.IsChecked){"Полный поиск   ·   Профилей — $profilesToTest"}else{"Быстрый поиск   ·   Профилей — $profilesToTest"}
 $ui.scanNote.Text=if($ui.generate.IsChecked){"Если потребуется, генератор продолжит поиск $cap."}else{'После проверки готовых профилей откроются результаты. Генератор выключен.'}
 if(!$count){$ui.scanNote.Text='Укажите корректный адрес для проверки.'}
 $variation=@('Чаще меняем удачные настройки.','Чередуем небольшие изменения и новые варианты.','Чаще пробуем новые варианты.','Почти все варианты создаём заново.')[[Math]::Max(0,$ui.explore.SelectedIndex)]
 $ui.genPlan.Text=if(!$budget){"$variation Без лимита поиск может идти долго. Остановить его можно вручную."}else{"$variation Если подходящий профиль не найдётся, после $budget попыток можно продолжить поиск."}
 if(!$ctx.busy){
  $ui.genHint.Text=if($ui.restartGen.IsChecked){'Следующий запуск начнётся с нуля. Чтобы продолжить прошлый поиск, выключите «Начать заново».'}else{'Сохранённые попытки учитываются для того же набора сайтов. Пауза добавляется ко времени самой проверки.'}
 }
}
function ServiceView {
 $current=$ctx.currentProfile
 $ui.svcSummary.Text=if(!$ctx.svc){'Пока профиль запускается вручную. Включите службу, чтобы он работал в фоне сразу после загрузки Windows.'}elseif($ctx.running){"Работает в фоне   ·   $current"}else{"Временно остановлена   ·   $current"}
 $ui.svcChoice.Text="№$($ctx.n)   ·   $(Friendly $ctx.n)"
 $ui.svcExplain.Text=if($ctx.busy -and $ctx.mode -eq 'Run'){'Для установки службы сначала остановите ручной запуск.'}elseif($ctx.busy -and $ctx.mode -eq 'Scan'){'Сначала дождитесь окончания поиска или остановите его.'}elseif(!$ctx.svc){'Включение сохранит этот профиль и его списки в службе Windows.'}elseif($ctx.currentId -and $ctx.currentId -ne $ctx.n){"Сейчас в службе №$($ctx.currentId). После применения его заменит №$($ctx.n)."}else{'Применение обновит профиль и списки, затем перезапустит службу.'}
 $ui.autoHint.Text=if(!$ctx.svc){'Выключен. Профиль запускается вручную.'}elseif($ctx.running){"Служба работает   ·   $current"}else{"Служба остановлена   ·   $current"}
}
function LastProbe($value){
 if(!$value){return}
 $ui.probeInfo.Items.Clear()
 $dict=@{DiscordCDN='Файлы Discord';Discord='Discord';YouTube='Главная YouTube';YTimg='Картинки YouTube';Steam='Магазин Steam';Community='Сообщество Steam';Site=$ui.site.Text}
 foreach($part in [regex]::Matches($value,'(\w+)=(.*?)(?= \w+=|$)')){
  $label=$part.Groups[1].Value
  $status=$part.Groups[2].Value
  $ok=$status -eq 'OK'
  if(!$dict.ContainsKey($label)){continue}
  $tone=if($ok){'#08745F'}else{'#A34522'}
  $bg=if($ok){'#EFF8F6'}else{'#FEF2E9'}
  $message=if($ok){'Доступен'}elseif($status -eq 'тайм-аут'){'Нет ответа вовремя'}else{$status}
  [void]$ui.probeInfo.Items.Add([pscustomobject]@{Caption=$dict[$label];Value=$message;Tone=$tone;Bg=$bg})
 }
 $ui.latestSites.Visibility=if($ui.probeInfo.Items.Count){'Visible'}else{'Collapsed'}
 if(!$ui.probeInfo.Items.Count){$ui.genHint.Text+=[Environment]::NewLine+$value}
}
function ScanClock{
 if(!$ctx.busy -or $ctx.mode -ne 'Scan' -or !$ctx.startedGen){return}
 $ts=[datetime]::UtcNow-$ctx.startedGen
 $clock='{0:00}:{1:00}:{2:00}' -f [int][math]::Floor($ts.TotalHours),$ts.Minutes,$ts.Seconds
 $ui.state.Text=if(Test-Path -LiteralPath "$root\cancel.flag"){'Останавливаю…'}elseif($ctx.generating){"Генератор   ·   $clock"}else{"Автоподбор   ·   $clock"}
}


function Caption {
 $ui.chosen.Text="Выбран №$($ctx.n)   •   $(Friendly $ctx.n)"
 $ui.profileChoice.Text="№$($ctx.n)   ·   $(Friendly $ctx.n)"
 ServiceView
 if(!$ctx.running){$ui.run.Content="Запустить №$($ctx.n)"}
}
function Fill {
 $ctx.building=$true
 $ui.profilesList.Items.Clear()
 $sel=$null
 for($i=1;$i -le $profiles.Count;$i++){
  $x=Profile $i
  $v=if($x.engine -eq 2){2}else{1}
  if($ui.filter.SelectedIndex -eq 3){if($i -le $standard){continue}}
  elseif($ui.filter.SelectedIndex -and $v -ne (3-$ui.filter.SelectedIndex)){continue}
  if(!(Friendly $i).ToLower().Contains($ui.query.Text.Trim().TrimStart("№").Trim().ToLower()) -and !$x.name.ToLower().Contains($ui.query.Text.Trim().TrimStart("№").Trim().ToLower()) -and "$i" -ne $ui.query.Text.Trim().TrimStart("№").Trim()){continue}
  $item=[pscustomobject]@{Id=$i;Number="№$i";Title=(Friendly $i);Kind=$(if($i -gt $standard){"Генератор   ·   Запрет $v"}else{"Запрет $v"})}
  [void]$ui.profilesList.Items.Add($item)
  if($i -eq $ctx.n){$sel=$item}
 }
 if($sel){$ui.profilesList.SelectedItem=$sel;$ui.profilesList.ScrollIntoView($sel)}
 $ui.profileCount.Text=if($ui.profilesList.Items.Count){"Показано $($ui.profilesList.Items.Count) из $($profiles.Count). Выбор сохраняется сразу."}else{'Совпадений нет. Измените запрос или выберите «Все профили».'}
 $ctx.building=$false
 Caption
}
function Page($index){
 $ui.notice.Visibility=if($ctx.busy -or $ctx.net){'Visible'}else{'Collapsed'}
 if($index -eq 3){ServiceView}
 if($index -in 1,8){PlanView}
 if($index -eq 2){InspectRow}
 foreach($j in 0..8){$ui["page$j"].Visibility=if($index -eq $j){'Visible'}else{'Collapsed'}}
 $ui.heading.Text=$ui["nav$index"].Content
 if($index -eq 5 -and $ui.profilesList.SelectedItem){$ui.profilesList.ScrollIntoView($ui.profilesList.SelectedItem)}
 if($ctx.busy -and $ctx.mode -eq 'Scan'){$ui.cancel.Visibility=if($index -eq 8){'Collapsed'}else{'Visible'}}
 $ui["nav$index"].IsChecked=$true
}
function SvcStatus{
 $s=Get-Service -Name $svc -ErrorAction SilentlyContinue
 $wasRunning=$ctx.running
 $ctx.running=$s -and $s.Status -eq 'Running'
 if($wasRunning -ne $ctx.running -and $ui.page2.IsVisible){InspectRow}
 $ctx.svc=[bool]$s
 $ui.service.Text=if($ctx.running){'●  Служба работает'}elseif($s){'○  Служба остановлена'}else{'○  Без автозапуска'}
 $ui.installed.Text=if($s){'Автозапуск включён'}else{'Автозапуск выключен'}
 $active=''
 if($s){
  $path=(Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$svc" -Name ImagePath -ErrorAction SilentlyContinue).ImagePath
  if($path -match '^"(.+)\\bin2?\\winws2?\.exe"'){$active=ReadText "$($Matches[1])\profile.txt"}

 }
 $ctx.currentId=0
 $ctx.currentProfile='Номер профиля неизвестен'
 if($active -match '^(\d+)'){
  $ctx.currentId=[int]$Matches[1]
  $ctx.currentProfile="№$active"
  if($ctx.currentId -gt 0 -and $ctx.currentId -le $profiles.Count){$ctx.currentProfile="№$($ctx.currentId)   ·   $(Friendly $ctx.currentId)"}
 }
 $ui.install.Content=if($s){'Применить изменения'}else{'Включить автозапуск'}
 $ui.svcControls.Visibility=if($s){'Visible'}else{'Collapsed'}
 $ui.remove.Visibility=if($s){'Visible'}else{'Collapsed'}
 $ui.startSvc.IsEnabled=$s -and !$ctx.running -and !$ctx.busy
 $ui.stopSvc.IsEnabled=$ctx.running -and !$ctx.busy
 $manual=$ctx.busy -and $ctx.mode -eq 'Run'
 $scanning=$ctx.busy -and $ctx.mode -eq 'Scan'
 $foreign=!$manual -and !$scanning -and !$ctx.running -and [bool](Get-Process winws,winws2 -ErrorAction SilentlyContinue)
 $ui.homeHelp.Text=if($manual){'Крестик скроет окно. Чтобы завершить работу профиля, нажмите «Остановить профиль».'}elseif($scanning){'Во время проверки профили меняются автоматически. Результаты появятся после поиска.'}elseif($ctx.running){"Работает служба   ·   $($ctx.currentProfile)"}elseif($foreign){'Закройте другой запуск перед проверкой профилей.'}else{'Запустите выбранный профиль или подберите подходящий для своих сайтов.'}
 $ui.live.Text=if($manual){'Ручной запуск'}elseif($scanning){'Идёт автоподбор'}elseif($ctx.running){'Запрет работает в фоне'}elseif($foreign){'Обнаружен другой запуск программы'}else{'Запрет выключен'}
 if($manual -and (Get-Process winws,winws2 -ErrorAction SilentlyContinue)){$ui.live.Text="Профиль №$($ctx.n) работает"}
 if($ui.page2.Visibility -eq 'Visible'){
  if($ctx.busy){$ui.notice.Visibility='Visible'}
 }
 $ui.power.Foreground=if($manual -or $ctx.running){'#46E5BE'}else{'#92B4D3'}
 $ui.run.Content=if($ctx.running){'Управлять службой'}else{"Запустить №$($ctx.n)"}
 $ui.run.IsEnabled=!$ctx.busy -and !$foreign
 $ui.powerButton.ToolTip=if($manual){'Остановить профиль'}elseif($ctx.running){'Управлять автозапуском'}else{'Запустить выбранный профиль'}
 $ui.powerButton.IsEnabled=$manual -or $ui.run.IsEnabled
 if(!$ctx.busy){$ui.state.Text=if($ctx.running){"В работе   •   $active"}elseif($foreign){'Другой процесс'}else{'Ожидание запуска'}}
 Caption
}
function ChooseId($id){
 if($ctx.busy -or !$id){return}
 $ctx.n=[int]$id
 [IO.File]::WriteAllText($choice,[string]$ctx.n)
 $ui.filter.SelectedIndex=0;$ui.query.Text=''
 Fill
 Page 0
 Msg "Выбран №$id. Чтобы применить выбор, запустите профиль или обновите автозапуск."
}
function MeanPing($values){
 $times=@($values | Where-Object {$null -ne $_.PingMs -and "$($_.PingMs)" -ne ''})
 if($times.Count){return [math]::Round(($times | Measure-Object PingMs -Average).Average,1)}
}
function PingText($ping,$points){
 if($null -ne $ping){return ShowMetric $ping -PingTime}
 if(!$points.Count){return 'Нет замера'}
 if(@($points | Where-Object Sent -gt 0).Count){return 'Нет ответа'}
 return 'Ошибка'
}
function SortReport{
 if(!$ctx.entries){return}

 $rank=if($ui.order.SelectedIndex -eq 1){@('Latency','Position')}elseif($ui.order.SelectedIndex -eq 2){@('Ms','Position')}else{@('Position')}
 $sorted=@($ctx.entries | Where-Object Id -gt 0 | Sort-Object -Property $rank)+@($ctx.entries | Where-Object Id -eq 0)
 $ui.scores.Items.Clear()
 foreach($it in $sorted){[void]$ui.scores.Items.Add($it)}
 $idx=0
 $ui.scores.SelectedIndex=$idx
 $ui.scores.ScrollIntoView($sorted[$idx])
 $ui.scores.UpdateLayout()
 InspectRow
}
function InspectRow{
 $item=$ui.scores.SelectedItem
 $ui.actions.Visibility=if($item -and $item.Id){'Visible'}else{'Collapsed'}
 $ui.siteRows.Items.Clear()
 $ui.recipeInfo.Visibility='Collapsed'
 if(!$item){return}
 $ui.rowName.Text=if($item.Id){"$($item.Label)   ·   Что открылось"}else{'Без профиля   ·   Исходное соединение'}
 $ui.reportRun.Content=if($ctx.running){"Применить №$($item.Id) в службе…"}else{"Запустить №$($item.Id) сейчас"}
 $ui.reportRun.IsEnabled=!$ctx.busy -and !$ctx.net
 $ui.reportRun.ToolTip=if($ctx.running){'Открыть настройки работающей службы. Изменения нужно подтвердить.'}else{'Выбрать профиль и запустить его до ручной остановки.'}
 $ui.autoBest.Content="Настроить автозапуск №$($item.Id)…"
 $ui.autoBest.Visibility=if($ctx.running){'Collapsed'}else{'Visible'}
 $ui.pickRow.Content="Сохранить №$($item.Id) без запуска"
 $tries=$item.Data.Count
 $reason=if(!$item.Id){'Так открывались сайты при выключенной программе.'}elseif($item.Id -eq $ctx.best -and $ctx.finished){'Все адреса открылись трижды.'}elseif($tries -lt 3){"Каждый адрес проверен $tries из 3 раз. Для рекомендации нужны три успешные попытки."}elseif($item.Failed){'Часть запросов завершилась ошибкой.'}else{'Все адреса открылись трижды.'}
 if($item.Failed -and $item.Id -and $item.Success){$reason="Загрузка $($item.Delay) — среднее только по успешным запросам. Неудачных запросов — $($item.Failed)."}
 if(!$item.Success -and $item.Id){$reason='Ни один адрес не открылся. Ответ на пинг сам по себе не подтверждает доступ к сайту.'}
 $ui.details.Text=$reason
 $map=@{Discord='Discord · подключение';DiscordCDN='Discord · файлы';YouTube='YouTube · главная';YTimg='YouTube · картинки';Steam='Steam · магазин';Community='Steam · сообщество';Site=$ctx.siteLabel}
 foreach($label in $ctx.labels){
  $part=@($item.Stats | Where-Object Name -eq $label)
  $hits=@($item.Data | Where-Object {$_.Details -match ("(^| )"+$label+"=OK( |$)")}).Count
  $stat="$hits из $tries"
  $ok=$hits -eq $tries
  $tone=if($ok){'#096655'}else{'#A44720'}
  $bg=if($ok){'#EFF8F6'}else{'#FEF2E9'}
  $tip=@()
  $info=''
  $title=$map[$label]
  if(!$title){$title=$label}
  if($part.Count){
   $web=@($part | Where-Object OK)
   $tm=if($web.Count){ShowMetric ([math]::Round(($web | Measure-Object Ms -Average).Average)) -PingTime}else{'—'}
   $info="Пинг $(PingText (MeanPing $part) $part)   ·   Загрузка $tm"
   foreach($p in $part){
    $v=if($p.OK){ShowMetric $p.Ms -PingTime}else{$p.Status}
    $tip+="$($p.Host)   $($p.Address)   ·   Пинг $(PingText $p.PingMs @($p))   ·   $v"
   }
  }else{
   foreach($row in $item.Data){
    $v=[regex]::Match($row.Details,"(?:^| )"+$label+"=(.*?)(?= \w+=|$)").Groups[1].Value
    if($v -eq 'OK'){$v='Открылось'}
    $tip+="Попытка $($row.Round)   ·   $v"
   }
  }
  $status=if($ok){"Открыто $stat"}elseif(!$hits){"Не открылось · $stat"}else{"Открыто $stat"}
  [void]$ui.siteRows.Items.Add([pscustomobject]@{Name=$title;Stat=$status;Tone=$tone;Bg=$bg;Info=$info;InfoVisible=$(if($info){'Visible'}else{'Collapsed'});Tip=($tip -join [Environment]::NewLine)})
 }
 if($item.Id -gt $standard){
  $ui.recipeInfo.Visibility='Visible'
  $ui.recipeInfo.Text='Настройки генератора по сайтам • '+(((Profile $item.Id).recipe.Split(';') | ForEach-Object {$pair=$_.Split(':'); if($pair[1].StartsWith('g')){"$($pair[0]) • адаптивное правило"}else{"$($pair[0]) №$([int]$pair[1]+1)"}}) -join ', ')
 }
}


function Results{
 $rows=@()
 if(Test-Path -LiteralPath $report){$rows=@(Import-Csv -LiteralPath $report)}
 $ctx.entries=@()
 $ctx.best=0
 $ui.scores.Items.Clear()
 $ui.page2.ScrollToTop()
 $ui.continueGen.Visibility='Collapsed'
 $ui.onlyGen.Content='Запустить генератор' 
 $ui.summary.Text='Пока нет результатов'
 $ui.compare.Text='Подберите профиль для нужных сайтов. Это займёт несколько минут.'
 $ui.stamp.Text='АВТОПОДБОР'
 $ui.phase.Text='Можно начинать'
 $ui.step.Text='Здесь появятся этап поиска и количество проверок.'
 $ui.leader.Text=''
 $ui.progress.Value=0
 if($rows.Count){
  $labels=@([regex]::Matches($rows[0].Details,'(\w+)=') | ForEach-Object {$_.Groups[1].Value})
  $names=@()
  if($labels -contains 'Discord'){$names+='Discord'}
  if($labels -contains 'YouTube'){$names+='YouTube'}
  if($labels -contains 'Steam'){$names+='Steam'}
  $k=$labels.Count
  $ui.groupBox.SelectedIndex=if($names.Count -eq 3){4}elseif($names.Count -eq 2){0}elseif($names -contains 'Discord'){1}elseif($names -contains 'YouTube'){2}else{3}
  if($labels -contains 'Site'){
   if(!$names.Count){$ui.groupBox.SelectedIndex=5}
   $names+=(ReadText "$root\report-site.txt")
  }
  $date=(Get-Item -LiteralPath $report).LastWriteTime.ToString('dd.MM.yyyy   HH:mm')
  $ui.stamp.Text=($names -join ' + ')+"     /     $date"
  $ranked=@(Rank $rows | Sort-Object @{Expression='Count';Descending=$true},@{Expression='Worst';Descending=$true},@{Expression='Sum';Descending=$true},Ms,ID)
  $baseRow=$ranked | Where-Object ID -eq 0
  $complete=$baseRow.Count -eq 3 -and (Test-Path -LiteralPath "$root\scan.done")
  $winner=if($complete){Winner $rows}else{0}
  $candidate=$ranked | Where-Object {$_.ID -gt 0 -and $_.Worst -gt 0 -and $_.Sum*$baseRow.Count -gt $baseRow.Sum*$_.Count} | Select-Object -First 1
  $best=if($winner){$ranked | Where-Object ID -eq $winner}elseif(!$complete){$candidate}
  $ids=@($ranked | Where-Object ID -gt 0)
  $ui.phase.Text=if($complete){'Поиск завершён'}else{'Поиск не завершён'}
  $ui.step.Text="Проверено профилей • $($ids.Count)    /    Замеров • $($rows.Count)"
  $ui.progress.Value=if($complete){100}else{0}
  $ui.summary.Text=if($complete){'Устойчивого улучшения нет'}else{'Поиск не завершён'}
  $ui.compare.Text="Без программы успешно $($baseRow.Sum) из $($k*$baseRow.Count). Выбор профиля не изменён."
  if($complete -and !$best -and (Test-Path -LiteralPath "$root\scan-summary.txt")){
   $note=ReadText "$root\scan-summary.txt"
   $ui.compare.Text=$note
   $ui.leader.Text=$note
   if($note -match 'Продолжить генерацию'){
    $ui.continueGen.Visibility='Visible'
    $ui.onlyGen.Content='Продолжить генерацию'
   }
   if($note -match 'уже отвечали'){$ui.summary.Text='Сайты доступны без профиля'}
   if($note -match 'Все 256'){$ui.summary.Text='Наборы исчерпаны'}
  }
  if($best){
   $ctx.best=$best.ID
  }
  $ctx.finished=$complete
  if($labels -contains 'Site' -and $labels.Count -gt 1){
   $ui.continueGen.Visibility='Collapsed'
   $ui.onlyGen.Content='Запустить генератор'
  }
  $ctx.siteLabel=ReadText "$root\report-site.txt"
  $ctx.labels=$labels
  $position=0
  $ctx.entries=@(foreach($entry in $ranked){
   $position++
   $id=$entry.ID
   $data=@($rows | Where-Object {[int]$_.ID -eq $id})
   $stats=@(foreach($record in $data){
    if($record.Samples){try{foreach($sample in (ConvertFrom-Json -InputObject $record.Samples)){$sample}}catch{}}
   })
   $ping=MeanPing $stats
   $latency=if($null -eq $ping){[double]::PositiveInfinity}else{$ping}
   $name=if($id){"№$id   $(Friendly $id)"}else{'Без профиля'}
   $ms=if($entry.Sum){ShowMetric ([math]::Round($entry.Ms)) -PingTime}else{'—'}
   $total=$k*$entry.Count
   $failed=$total-$entry.Sum
   $tone='#395E95'
   $verdict=if(!$id){'Для сравнения'}elseif(!$entry.Sum){$tone='#AE4828';'Нет доступа'}elseif($failed){$tone='#9F561A';'Есть ошибки'}elseif($entry.Count -lt 3){'Мало данных'}elseif($id -eq $ctx.best -and $complete){$tone='#087262';'Рекомендуем'}else{$tone='#087262';'Всё работает'}
   $tip="$name   ·   Проверок каждого адреса — $($entry.Count) из 3"
   if($stats.Count){$tip+="   ·   Ответов на пинг — $(@($stats | Where-Object Received -gt 0).Count) из $($stats.Count)"}
   [pscustomobject]@{Id=$id;Label=$name;Good="$($entry.Sum) из $total";Success=$entry.Sum;Failed=$failed;Delay=$ms;Ms=$entry.Ms;Ping=(PingText $ping $stats);Latency=$latency;Position=$position;Verdict=$verdict;Tone=$tone;Data=$data;Stats=$stats;Tip=$tip}
  })
  $ctx.modern=[bool]@($ctx.entries | Where-Object {$_.Stats.Count}).Count
  $ui.order.Items[1].IsEnabled=$ctx.modern
  if(!$ctx.modern -and $ui.order.SelectedIndex -eq 1){$ui.order.SelectedIndex=0}
  $ui.oldHint.Visibility=if($ctx.modern){'Collapsed'}else{'Visible'}
  $ui.legend.Text="Пинг — время до сервера и обратно. Загрузка — время получения данных сайта по HTTPS. 1000 мс = 1 секунда."
  if($best){
   $winnerItem=$ctx.entries | Where-Object Id -eq $ctx.best
   $ui.summary.Text=if($complete){"Рекомендуем №$($best.ID)   ·   $(Friendly $best.ID)"}else{"Пока лидирует №$($best.ID)   ·   $(Friendly $best.ID)"}
   $ui.compare.Text="С профилем открыто $($winnerItem.Good), без него — $($baseRow.Sum) из $($baseRow.Count*$k)."
   if($ctx.modern){$ui.compare.Text+=" Пинг — $($winnerItem.Ping)."}
   $ui.compare.Text+=" Загрузка $($winnerItem.Delay)."
   $ui.leader.Text=$ui.summary.Text
  }
  if($ui.order.SelectedIndex -ne 0){$ui.order.SelectedIndex=0}else{SortReport}
 }
 $ui.reportDate.Text=$ui.stamp.Text
 $ui.reportTitle.Text=$ui.summary.Text
 $ui.reportDetails.Text=$ui.compare.Text
 if($rows.Count -and $labels -contains 'Site' -and $labels.Count -gt 1){
  $ui.reportDetails.Text+=[Environment]::NewLine+'Старый отчёт включает и сервисы, и свой сайт. Для отдельной проверки нажмите «Новый подбор».'
 }
 if(!$rows.Count){$ui.reportDetails.Text="Выберите сайты и запустите автоподбор. Здесь появятся пинг, время загрузки и результаты по каждому адресу."}
 if($ctx.best -and $complete){
  $noun=if($k -eq 1){'адрес'}elseif($k -lt 5){'адреса'}else{'адресов'}
  $ui.reportDetails.Text+=[Environment]::NewLine+"$k $noun × 3 попытки. Из профилей без ошибок этот загружал данные быстрее всех." 
 }elseif(!$complete -and $rows.Count){$ui.reportDetails.Text+=[Environment]::NewLine+'Поиск не завершён. Результаты предварительные.'}
 $ui.comparison.Visibility=if($rows.Count){'Visible'}else{'Collapsed'}
 $ui.detailBox.Visibility=$ui.comparison.Visibility
 $ui.again.Content=if($rows.Count){'Новый подбор'}else{'Перейти к подбору'}
 $ui.useBest.Visibility=if($ctx.best){'Visible'}else{'Collapsed'}
 $ui.useBest.Content="Запустить №$($ctx.best)"
 InspectRow
}


function SaveGenSettings{
 WriteState "$root\generator-settings.json" @{group=$ui.groupBox.SelectedIndex;budget=$ui.budget.SelectedIndex;pace=$ui.pace.SelectedIndex;explore=$ui.explore.SelectedIndex;remember=[bool]$ui.rememberRules.IsChecked}
}
function ShowGeneration{
 $file="$root\generator-live.json"
 if(![IO.File]::Exists($file)){return}
 $modified=[IO.File]::GetLastWriteTimeUtc($file)
 if($modified -lt $ctx.startedGen -or $modified -eq $ctx.lastGen){return}
 $v=[IO.File]::ReadAllText($file) | ConvertFrom-Json
 if(!$v.attempt){return}
 $ctx.lastGen=$modified
 if(!$ctx.generating){
  $ctx.generating=$true
  Page 8
 }
 $ui.numAttempt.Text=if($v.limit){"$($v.attempt) из $($v.limit)"}else{"$($v.attempt)"}
 $ui.numSuccess.Text="$($v.best) из $($v.count)"
 $ui.numStable.Text="$($v.held) из $($v.sites)"
 $ui.genStage.Text="$($v.stage)   •   проверка $($v.round) из 3"
 $ui.genHint.Text="Всего попыток для этих сайтов — $($v.total). Доля новых вариантов — $($v.strength)%."
 LastProbe $v.last
 $ui.phase.Text=$ui.genStage.Text
 $ui.leader.Text=$ui.genHint.Text
 $ui.step.Text="Сгенерировано профилей • $($v.attempt)"
 $ui.progress.IsIndeterminate=!$v.limit
 if($v.limit){$ui.progress.Value=100*$v.attempt/$v.limit}
 Msg 'Крестик скроет окно. При остановке поиска завершённые попытки сохранятся.'
}
function GenBusy($busy){
 $ui.latestSites.Visibility='Collapsed'
 $ui.liveTargets.Text=$ui.genTargets.Text
 PlanView
 $ui.genLive.Visibility=if($busy){'Visible'}else{'Collapsed'}
 $ui.scanLive.Visibility=$ui.genLive.Visibility
 if($busy){$ui.page8.ScrollToTop()}
 $ui.genSettings.Visibility=if($busy){'Collapsed'}else{'Visible'}
 $ui.genCancel.Visibility=if($busy){'Visible'}else{'Collapsed'}
 foreach($name in 'onlyGen','saveGen'){$ui[$name].Visibility=if($busy){'Collapsed'}else{'Visible'}}
 if($busy){
  $ctx.startedGen=[datetime]::UtcNow
  $ctx.lastGen=[IO.File]::GetLastWriteTimeUtc("$root\generator-live.json")
  $ctx.generating=$false
  $ui.genStage.Text='Сначала проверяем соединение без профиля'
  $ui.genHint.Text='Профиль выбирается только после трёх успешных проверок.'
  foreach($label in 'numAttempt','numSuccess','numStable'){$ui[$label].Text='—'}
 }else{
  $ui.progress.IsIndeterminate=$false
  $ui.genStage.Text=if($ctx.generating){'Поиск завершён'}else{'Ожидание запуска'}
  $ui.genHint.Text=ReadText "$root\scan-summary.txt"
  if(!$ui.genHint.Text){$ui.genHint.Text='Учитываются результаты завершённых попыток.'}
 }
}
function InitGenerator{
 $settings=GeneratorOptions
 foreach($k in 'budget','pace','explore'){$ui[$k].SelectedIndex=$settings[$k]}
 $ui.rememberRules.IsChecked=$settings.remember
 $ui.genGroup.SelectedIndex=$ui.groupBox.SelectedIndex
 if($settings.ContainsKey('group')){$ui.genGroup.SelectedIndex=$settings.group;$ui.groupBox.SelectedIndex=$settings.group}
 $ui.genSite.Text=$ui.site.Text
 $ui.groupBox.Add_SelectionChanged({if($ui.genGroup.SelectedIndex -ne $ui.groupBox.SelectedIndex){$ui.genGroup.SelectedIndex=$ui.groupBox.SelectedIndex}})
 $ui.genGroup.Add_SelectionChanged({if($ui.genGroup.SelectedIndex -ne $ui.groupBox.SelectedIndex){$ui.groupBox.SelectedIndex=$ui.genGroup.SelectedIndex}})
 $ui.genSite.Add_TextChanged({if($ui.site.Text -cne $ui.genSite.Text){$ui.site.Text=$ui.genSite.Text}})
 $ui.site.Add_TextChanged({if($ui.site.Text -cne $ui.genSite.Text){$ui.genSite.Text=$ui.site.Text}})
 $ui.scanToSite.Add_Click({$ui.groupBox.SelectedIndex=5;[void]$ui.site.Focus()})
 $ui.genToSite.Add_Click({$ui.genGroup.SelectedIndex=5;[void]$ui.genSite.Focus()})
 $ui.openGen.Add_Click({Page 8})
 $ui.toGenResults.Add_Click({Page 2})
 $ui.genCancel.Add_Click({StopActive;Msg 'Завершаем текущую проверку и сохраняем результаты…'})
 $ui.saveGen.Add_Click({try{if($ui.groupBox.SelectedIndex -eq 5){SaveTestSite};SaveGenSettings;$ui.genHint.Text='Настройки сохранены.'}catch{Msg $_.Exception.Message}})
 $ui.scanLive.Visibility='Collapsed'
 $ui.genLive.Visibility='Collapsed'
 foreach($n in 'budget','groupBox','explore','pace'){$ui[$n].Add_SelectionChanged({PlanView})}
 foreach($n in 'full','generate','restartGen'){$ui[$n].Add_Checked({PlanView});$ui[$n].Add_Unchecked({PlanView})}
 $ui.site.Add_TextChanged({PlanView})
 PlanView
}

function ScanView{
 $lines=@((ReadText $ctx.file) -split '\r?\n')
 $header=$lines[0]
 if($header -notmatch 'Профилей • (\d+)'){return}
 $total=if([int]$Matches[1]){1+[int]$Matches[1]+12}else{3}
 if(($lines -join ' ') -match 'Генератор • (\d+)'){$total+=[int]$Matches[1]}
 $checks=@($lines | Where-Object {$_ -match '^\s*\[\d\]'})
 if(!$checks.Count){return}
 $part=$checks[-1]
 $round=[int]([regex]::Match($part,'\[(\d)\]').Groups[1].Value)
 $stage=if($round -eq 1){'Сравниваем профили'}else{"Перепроверяем лучшие профили   ·   попытка $round из 3"}
 $ui.phase.Text="$stage   ·   Замер $($checks.Count) из $total"
 if($total -eq 3){$ui.phase.Text="Соединение без профиля   ·   проверка $round из 3"}
 $ui.genStage.Text=$ui.phase.Text
 $ui.progress.Value=[math]::Min(99,100*($checks.Count-1)/$total)
 $idCheck=[int]([regex]::Match($part,'\]\s+(\d+)').Groups[1].Value)
 $ui.step.Text=if($idCheck){"Сейчас проверяем №$idCheck   ·   $(Friendly $idCheck)"}else{'Измеряем доступность без профиля для сравнения.'}
 $passed=@($checks | Where-Object {$_ -match '\s([1-7])/\1\s' -and $_ -notmatch '\] 0 •'})
 $ui.leader.Text=if($passed.Count){'Последний успешный замер   •   '+(($passed[-1] -replace '^\s*\[\d\]\s*','') -replace '\s{2,}.*$','')}else{'Пока нет профиля, прошедшего все проверки.'}
}
function BeginSearch([bool]$only=$false){
 if($ctx.busy){Msg 'Сначала завершите текущую операцию.';return}
 if($ctx.running){Page 3;Msg 'Сначала нажмите «Временно остановить», затем вернитесь в автоподбор.';return}
 if($ctx.net){Msg 'Сначала дождитесь завершения проверки сети.';return}
 try{
  $useCustom=$ui.groupBox.SelectedIndex -eq 5
  if($useCustom){
   if(!(SiteHost $ui.site.Text)){throw 'Введите адрес своего сайта.'}
   SaveTestSite
  }
  if($useCustom -and !$only -and $ui.applySite.IsChecked){
   if($ui.include.Text -ne (ReadText $inc) -or $ui.exclude.Text -ne (ReadText $exc)){throw 'Сначала сохраните правки в разделе «Мои сайты».'}
   $before=$ui.include.Text
   try{
    $ui.include.Text=$before+[environment]::NewLine+$ui.site.Text
    SaveDomains
    $ui.applySite.IsChecked=$false
   }catch{$ui.include.Text=$before;throw}
  }
  $code=if($only){31}elseif($ui.full.IsChecked){21}else{11}
  if(!$only -and $ui.generate.IsChecked){$code+=100}
  SaveGenSettings
  if($ui.restartGen.IsChecked){$code+=10000}
  if($only){Page 8}
  DoWork Scan ($code+$ui.groupBox.SelectedIndex)
 }catch{Msg $_.Exception.Message;return}
 if($ctx.busy){$ui.phase.Text='Запускаю проверку…';$ui.step.Text='Сначала проверим сеть без Zapret.';$ui.leader.Text='';$ui.progress.Value=0}
}
function UseRecommended{
 if(!$ctx.best -or $ctx.busy){return}
 ChooseId $ctx.best
 if($ctx.running){Page 3;Msg 'Уже работает служба. Нажмите «Применить изменения».';return}
 DoWork Run $ctx.n
}

function Normalize($value){
 $idn=New-Object Globalization.IdnMapping
 $list=foreach($line in ($value -split '\r?\n')){
  $str=$line.Trim().ToLowerInvariant().TrimEnd('.')
  if(!$str){continue}
  if($str -match '^https?://'){$str=([uri]$str).Host}
  $str=$idn.GetAscii($str)
  if($str.Length -gt 253 -or $str -notmatch '^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}$'){throw "Проверьте домен • $str"}
  $str
 }
 $list | Sort-Object -Unique
}
$inc="$root\lists\list-general-user.txt"
$exc="$root\lists\list-exclude-user.txt"
function LoadDomains{
 $ui.include.Text=ReadText $inc;$ui.exclude.Text=ReadText $exc
 $ui.undo.IsEnabled=Test-Path -LiteralPath "$inc.bak"
 $ui.domainStatus.Text="Добавлено сайтов • $(@($ui.include.Text -split '\r?\n' | Where-Object {$_}).Count)      Исключений • $(@($ui.exclude.Text -split '\r?\n' | Where-Object {$_}).Count)"
}
function SaveDomains{
 $a=@(Normalize $ui.include.Text)
 $b=@(Normalize $ui.exclude.Text)
 foreach($x in $a){if($b -contains $x){throw "Домен в обоих списках • $x"}}
 [IO.File]::WriteAllLines($inc+'.new',[string[]]$a)
 [IO.File]::WriteAllLines($exc+'.new',[string[]]$b)
 [IO.File]::Replace($inc+'.new',$inc,$inc+'.bak')
 try{[IO.File]::Replace($exc+'.new',$exc,$exc+'.bak')}catch{[IO.File]::Copy($inc+'.bak',$inc,$true);throw}
 LoadDomains
 Msg "Сохранено • добавлено $($a.Count), исключено $($b.Count)"
}
function DoWork($op,$num=0){
 if($ctx.net){Msg 'Сначала остановите проверку сети или дождитесь результата.';return}
 if($ctx.busy){Msg 'Сначала завершите текущую операцию';return}
 try{
  $ctx.mode=$op
  $ctx.lastMessage=$null
  $ctx.file="$root\action.log"
  $arg='-NoProfile -ExecutionPolicy RemoteSigned -File "'+$root+'\Menu.ps1" -Action '+$op+' -Number '+[int]$num
  if($op -eq 'Refresh'){$ctx.file="$root\refresh.log";$arg='-NoProfile -ExecutionPolicy RemoteSigned -File "'+$root+'\Updates.ps1" -Refresh'}
  [IO.File]::Delete($ctx.file)
  [IO.File]::Delete("$root\cancel.flag")
  $params=@{FilePath="$PSHOME\powershell.exe";ArgumentList=$arg;WindowStyle='Hidden';PassThru=$true;WorkingDirectory=$root}
  if($op -notin 'Test','Refresh'){$params.Verb='RunAs'}
  $ctx.proc=Start-Process @params
  $ctx.busy=$true
  if($op -eq 'Scan'){GenBusy $true;$ui.searchSettings.Visibility='Collapsed';$ui.page1.ScrollToTop()}
  $ui.cancel.IsEnabled=$op -in 'Run','Scan'
  $ui.cancel.Visibility=if($ui.cancel.IsEnabled){'Visible'}else{'Collapsed'}
  if($op -eq 'Scan' -and $ui.page8.Visibility -eq 'Visible'){$ui.cancel.Visibility='Collapsed'}
  $ui.cancel.Content=if($op -eq 'Run'){'Остановить профиль'}else{'Прервать поиск'}
  SvcStatus
  $ui.state.Text=if($op -eq 'Scan'){'Автоподбор'}elseif($op -eq 'Run'){'Ручной запуск'}else{'Выполняется операция'}
  foreach($k in 'useBest','reportRun','autoBest','pickRow','groupBox','full','scan','run','install','refresh','save','undo','gameMode','ipMode','profilesList','startSvc','stopSvc','remove','onlyGen','site','generate','budget','restartGen','continueGen','applySite'){$ui[$k].IsEnabled=$false}
  Msg 'Подготовка…'
 }catch{Msg $_.Exception.Message}
}
function VersionsView{
 $log=ReadText "$root\versions.log"
 if($log -ceq $ctx.shownVersions -and $ui.versions.Text){return}
 $ctx.shownVersions=$log
 $ui.versionRows.Items.Clear()
 $ui.versions.Text='Нажмите «Сравнить версии», чтобы узнать, есть ли обновления.'
 $dict=@{'bol-van/zapret'='Ядро «Запрет 1»';'bol-van/zapret2'='Ядро «Запрет 2»';'Flowseal/zapret-discord-youtube'='Профили Flowseal';'basil00/WinDivert'='Драйвер WinDivert';'IPSets'='IP-адреса V3nilla'}
 foreach($line in ($log -split '\r?\n')){
  $pair=$line -split '\s*•\s*',2
  if($pair.Count -ne 2){continue}
  if($pair[0] -eq 'Проверка'){$ui.versions.Text='Последняя проверка   ·   '+$pair[1];continue}
  $title=$dict[$pair[0]]
  if(!$title){continue}
  $value=$pair[1].Replace('версия совпадает','Актуально').Replace('доступна новая ревизия','Есть обновление').Replace('не удалось получить версию','Нет данных')
  $tone=if($value -match 'актуально'){'#08745F'}else{'#9A501B'}
  [void]$ui.versionRows.Items.Add([pscustomobject]@{Caption=$title;Value=$value;Tone=$tone})
 }
}
function Versions{
 CheckBuild
 if($ctx.version -and !$ctx.version.HasExited){return}
 $ui.check.IsEnabled=$false
 $ui.versions.Text='Проверяем пять источников на GitHub одновременно…'
 try{
 $ctx.version=Start-Process -FilePath "$PSHOME\powershell.exe" -ArgumentList ('-NoProfile -ExecutionPolicy RemoteSigned -File "'+$root+'\Updates.ps1"') -WindowStyle Hidden -PassThru
 }catch{$ui.check.IsEnabled=$true;Msg $_.Exception.Message}
}
function Tick{
 BuildTick
 NetworkTick
 TrayStatus
 if($ctx.signal -and $ctx.signal.WaitOne(0)){ShowMain}
 if($ctx.version){
  if($ctx.version.HasExited){$ctx.version.Dispose();$ctx.version=$null;$ctx.shownVersions=$null;VersionsView;$ui.check.IsEnabled=$true}
 }
 if($ctx.busy){
  $done=$ctx.proc.HasExited
  if($ctx.mode -eq 'Scan'){ShowGeneration;ScanClock}
  $t=ReadText $ctx.file
  if($t -and $ctx.lastMessage -ne $t){
   $ctx.lastMessage=$t
   if($ctx.mode -ne 'Scan'){Msg $t}
   if($ctx.mode -eq 'Scan' -and !$ctx.generating -and !$done){
    ScanView
    Msg 'Поиск идёт. Остановить его можно после текущего замера. Промежуточные результаты сохранятся.'
   }
  }
  if($done){
   if(!$t){Msg "Операция завершилась без отчёта. Код $($ctx.proc.ExitCode)"}
   $ctx.proc.Dispose();$ctx.busy=$false;$ui.cancel.IsEnabled=$false
   foreach($k in 'useBest','reportRun','autoBest','pickRow','groupBox','full','scan','run','install','refresh','save','undo','gameMode','ipMode','profilesList','startSvc','stopSvc','remove','onlyGen','site','generate','budget','restartGen','continueGen','applySite'){$ui[$k].IsEnabled=$true}
   if($ui.page2.Visibility -eq 'Visible' -and !$ctx.proc -and $t -notmatch 'Ошибка'){$ui.notice.Visibility='Collapsed'}
   $ui.state.Text='Готово'
   $ui.cancel.Visibility='Collapsed'
   if($ctx.mode -eq 'Scan'){
    GenBusy $false
    $ui.searchSettings.Visibility='Visible'
    $ui.restartGen.IsChecked=$false
    ReloadProfiles
    $ctx.n=Selected;$ui.filter.SelectedIndex=0;$ui.query.Text='';Fill
    Results
    PlanView
    Page 2
    if($t -match '(?m)^Ошибка • (.+)$'){$ui.notice.Visibility='Visible';Msg $Matches[1];$ui.genHint.Text=$Matches[1]}
    elseif($t -like '*Поиск прерван*'){$ui.genStage.Text='Поиск остановлен';Msg 'Поиск остановлен. В таблице показаны завершённые проверки.'}
    else{$ui.notice.Visibility='Collapsed'}
   }
   if(!$ctx.net){PlanView}
   $ui.undo.IsEnabled=(Test-Path -LiteralPath "$inc.bak") -and (Test-Path -LiteralPath "$exc.bak")
   SvcStatus
   if($ctx.closing){ExitMenu}
  }
 }
 $ctx.tick++
 if($ctx.tick%10 -eq 0){SvcStatus}
}
$ui.homeProfiles.Add_Click({Page 5})
$ui.seeNet.Add_Click({Page 7})
$ui.pickService.Add_Click({Page 5;Msg 'Выберите строку и вернитесь в «Автозапуск», чтобы применить профиль.'})
$ui.domainService.Add_Click({Page 3})
$ui.domainsTest.Add_Click({Page 1;$ui.groupBox.SelectedIndex=5;$ui.applySite.IsChecked=$false;$ui.site.Focus()|Out-Null})
$ui.query.Add_TextChanged({Fill})
$ui.filter.Add_SelectionChanged({Fill})
$ui.profilesList.Add_SelectionChanged({
 if(!$ctx.building -and $ui.profilesList.SelectedItem){
  $ctx.n=$ui.profilesList.SelectedItem.Id
  [IO.File]::WriteAllText($choice,[string]$ctx.n)
  Caption
 }
})
$ui.gameMode.IsChecked=$game
$ui.ipMode.IsChecked=!(Test-Path -LiteralPath "$root\ip.off")
. "$root\Upgrade.ps1"
$ctx.build=[version](ReadText "$root\VERSION").Trim()
$ui.buildLabel.Text="Запрет $($ctx.build)"
$ctx.nextCheck=[datetime]::UtcNow.AddHours(6)
function CheckBuild{
 if($ctx.request){return}
 $ctx.nextCheck=[datetime]::UtcNow.AddHours(6)
 try{
  Add-Type -AssemblyName System.Net.Http
  [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
  $ctx.client=[Net.Http.HttpClient]::new()
  $ctx.client.DefaultRequestHeaders.UserAgent.ParseAdd("Zapret/$($ctx.build)")
  $ctx.client.Timeout=[timespan]::FromSeconds(15)
  $ui.buildStatus.Text='Проверяем релизы BKFFOX/zapret…'
  $ctx.request=$ctx.client.GetStringAsync("https://api.github.com/repos/BKFFOX/zapret/releases/latest")
 }catch{$ui.buildStatus.Text='Не удалось подключиться к GitHub.'}
}
function BuildTick{
 if(!$ctx.request -and $ui.auto.IsChecked -and [datetime]::UtcNow -ge $ctx.nextCheck){Versions}
 if(!$ctx.request -or !$ctx.request.IsCompleted){return}
 try{
  $rel=$ctx.request.GetAwaiter().GetResult() | ConvertFrom-Json
  $ctx.update=ReleaseInfo $rel $ctx.build
  foreach($button in 'installBuild','topBuild'){
   $ui[$button].Visibility=if($ctx.update){'Visible'}else{'Collapsed'}
   $ui[$button].Content="Обновить до $($ctx.update.Version)"
  }
  $ui.buildStatus.Text=if($ctx.update){'После нажатия меню закроется и запустится снова. Настройки и личные профили сохранятся.'}else{'Установлена последняя стабильная версия.'}
 }catch{$ui.buildStatus.Text='Проверить сборку не удалось. Повторите проверку позже.'}
 finally{$ctx.request=$null;$ctx.client.Dispose()}
}
function InstallBuild{
 if(!$ctx.update){return}
 if($ctx.busy -or $ctx.net -or ($ctx.version -and !$ctx.version.HasExited)){Msg 'Завершите ручной запуск или дождитесь окончания проверки.';return}
 if($ui.include.Text -ne (ReadText $inc) -or $ui.exclude.Text -ne (ReadText $exc)){Msg 'Сначала сохраните изменения в «Моих сайтах».';return}
 try{
  if($ui.groupBox.SelectedIndex -eq 5){SaveTestSite}
  SaveGenSettings
  $arg='-NoProfile -ExecutionPolicy RemoteSigned -File "'+$root+'\Upgrade.ps1" -MenuPid '+$PID+' -Version '+$ctx.update.Version+' -Digest '+$ctx.update.Hash
  Start-Process -FilePath "$PSHOME\powershell.exe" -ArgumentList $arg -WorkingDirectory $root -WindowStyle Hidden
  ExitMenu
 }catch{Msg $_.Exception.Message}
}
$ui.topBuild.Add_Click({InstallBuild})
$ui.installBuild.Add_Click({InstallBuild})
$ui.releasePage.Add_Click({Start-Process 'https://github.com/BKFFOX/zapret/releases/latest'})


$ui.auto.IsChecked=!(Test-Path -LiteralPath "$root\auto.off")
$ui.gameMode.Add_Click({Flag 'game.off' $ui.gameMode.IsChecked;Msg 'Режим применится при запуске или обновлении службы.'})
$ui.ipMode.Add_Click({Flag 'ip.off' $ui.ipMode.IsChecked;Msg 'Изменение применяется к профилям с ipset-all.txt.'})
$ui.auto.Add_Click({Flag 'auto.off' $ui.auto.IsChecked;if($ui.auto.IsChecked){CheckBuild}})
$ui.run.Add_Click({if($ctx.running){Page 3}else{DoWork Run $ctx.n}})
$ui.cancel.Add_Click({[IO.File]::WriteAllText("$root\cancel.flag",'stop');$ui.state.Text='Останавливаю…'})
foreach($idx in 0..8){$ui["nav$idx"].Add_Click({Page ([int]$this.Name.Substring(3))})}
$ui.powerButton.Add_MouseLeftButtonUp({
 if($ctx.busy -and $ctx.mode -eq 'Run'){[IO.File]::WriteAllText("$root\cancel.flag",'stop');$ui.state.Text='Останавливаю…'}
 elseif($ctx.running){Page 3}elseif(!$ctx.busy){DoWork Run $ctx.n}
})
$ui.autoBest.Add_Click({if(!$ui.scores.SelectedItem.Id -or $ctx.busy){return};ChooseId $ui.scores.SelectedItem.Id;Page 3;Msg 'Профиль выбран. Подтвердите автозапуск кнопкой в этом разделе.'})
$ui.find.Add_Click({Page 1})
$ui.again.Add_Click({Page 1})
$ui.toReport.Add_Click({Page 2})
$ui.toSvc.Add_Click({Page 3})
$ui.goHome.Add_Click({Page 0})
$ui.scan.Add_Click({BeginSearch})
$ui.results.Add_Click({Page 2})
$ui.useBest.Add_Click({UseRecommended})
$ui.reportRun.Add_Click({
 if(!$ui.scores.SelectedItem.Id -or $ctx.busy){return}
 ChooseId $ui.scores.SelectedItem.Id
 if($ctx.running){Page 3;Msg 'Нажмите «Применить изменения», чтобы обновить работающую службу.';return}
 DoWork Run $ctx.n
})

$ui.order.Add_SelectionChanged({SortReport})
$w.Add_SizeChanged({
 $extra=[Math]::Max(0,[Math]::Floor(($w.ActualHeight-810)/34))
 $ui.scores.Height=171+34*[Math]::Min(10,$extra)
})
$ui.scores.Add_SelectionChanged({InspectRow})
$ui.pickRow.Add_Click({ChooseId $ui.scores.SelectedItem.Id})
$ui.site.Text=ReadText "$root\test-site.txt"
$ui.test.Add_Click({StartNetwork})
$ui.retest.Add_Click({StartNetwork})
$ui.netRows.Add_SelectionChanged({ExplainMeasurement})
$ui.cancelNet.Add_Click({
 if($ctx.net){$ctx.netStopped=$true;$ctx.net.Cancel();$ui.netTitle.Text='Останавливаю проверку…'}
})
$ui.continueGen.Add_Click({
 Page 1
 if($ctx.labels -contains 'Site' -and $ctx.labels.Count -gt 1){
  Msg 'В старом отчёте смешаны сервисы и свой сайт. Выберите один режим и начните новый поиск.'
  return
 }
 if($ctx.labels -contains 'Site'){$ui.site.Text=ReadText "$root\report-site.txt"}
 $ui.applySite.IsChecked=$false
 $ui.restartGen.IsChecked=$false
 Results
 BeginSearch $true
})
$ui.onlyGen.Add_Click({BeginSearch $true})
$ui.netFind.Add_Click({Page 1})
$ui.netHome.Add_Click({Page 0})
$ui.toTray.Add_Click({$w.Hide()})
$w.Icon=[Windows.Media.Imaging.BitmapFrame]::Create([uri]"$root\app.ico")
NetworkView
$ui.save.Add_Click({try{SaveDomains}catch{Msg $_.Exception.Message}})
$ui.undo.Add_Click({try{if((Test-Path -LiteralPath "$inc.bak") -and (Test-Path -LiteralPath "$exc.bak")){$ui.include.Text=ReadText "$inc.bak";$ui.exclude.Text=ReadText "$exc.bak";SaveDomains}else{Msg 'Нет предыдущих списков'}}catch{Msg $_.Exception.Message}})
$ui.check.Add_Click({Versions})
$ui.refresh.Add_Click({DoWork Refresh})
$ui.verify.Add_Click({try{InitializeMeasurements;VerifyCore $bin;VerifyCore "$root\bin2";foreach($i in 1..$profiles.Count){$null=Options $i $root};Msg 'Ядра и библиотеки проверены. Все файлы профилей на месте.'}catch{Msg $_.Exception.Message}})
$ui.install.Add_Click({
 $prompt=if($ctx.svc){"Заменить настройки службы, применить профиль №$($ctx.n) и запустить его сейчас?"}else{"Установить службу с профилем №$($ctx.n)? Она запустится сейчас и будет включаться вместе с Windows."}
 if(Ask $prompt){DoWork Install $ctx.n}
})
$ui.startSvc.Add_Click({DoWork Start})
$ui.stopSvc.Add_Click({DoWork Stop})
$ui.remove.Add_Click({if(Ask 'Остановить и удалить службу «Запрет»?'){DoWork Remove}})
$ui.cancel.IsEnabled=$false
$ui.state.Text='Готово'
VersionsView
LoadDomains
Fill
SvcStatus
Page 0
Results
InitGenerator
$ui.toTray.ToolTip='Крестик тоже скрывает окно. Дважды нажмите на значок Z рядом с часами, чтобы вернуться.'
$timer=New-Object Windows.Threading.DispatcherTimer
$timer.Interval=[timespan]::FromMilliseconds(500)
$timer.Add_Tick({try{Tick}catch{Msg $_.Exception.Message}})
$w.Add_Closing({param($source,$e)
 if(!$ctx.quit){$e.Cancel=$true;$w.Hide()}
})
$w.Add_Closed({[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown([Windows.Threading.DispatcherPriority]::Background)})
if($Preview){return}
$w.MaxHeight=[Windows.SystemParameters]::WorkArea.Height
$w.MaxWidth=[Windows.SystemParameters]::WorkArea.Width
$guard=New-Object Threading.Mutex($false,'Local\Zapret33Window')
$ctx.signal=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,'Local\Zapret33Show')
try{
 try{$owned=$guard.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
 if(!$owned){if(!$Tray){[void]$ctx.signal.Set()};return}
 BuildTray
 $timer.Start()
 if(!$Tray){ShowMain}
 if($ui.auto.IsChecked){Versions}
 [Windows.Threading.Dispatcher]::Run()
}finally{
 if($ctx.net){$ctx.net.Cancel()}
 $timer.Stop()
 if($ctx.icon){$ctx.icon.Visible=$false;$ctx.icon.Dispose()}
 if($owned){$guard.ReleaseMutex()}
 $guard.Dispose();$ctx.signal.Dispose()
}

