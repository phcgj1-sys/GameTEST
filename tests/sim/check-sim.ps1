# 실전 게임 테스트 모의 실행 검사(리눅스·맥 pwsh 7 + python3): 시나리오를 동시에 돌리고 결과 코드를 확인해요.
# PC 점검 프로그램(pc-check.ps1) 시나리오는 pc- 로 시작해요(run-pccheck.ps1).
# 사용: pwsh -NoProfile -File tests/sim/check-sim.ps1 [-Seconds 20] [-Only basic,pause] [-CodesOut 결과코드.json]   (실패가 있으면 종료 코드 1)
param([int]$Seconds = 20, [string[]]$Only = @(), [string]$CodesOut = '')
$ErrorActionPreference = 'Stop'
if (-not ($IsLinux -or $IsMacOS)) { 'skip 모의 실행(리눅스·맥 pwsh 전용)'; exit 0 }
if (-not (Get-Command python3 -ErrorAction SilentlyContinue)) { 'skip 모의 실행(python3 없음)'; exit 0 }
# -ps: 같은 시나리오를 PowerShell 계산 방식으로(C# 이 안 되는 PC 의 경로. 두 계산이 똑같은지는 check-pmcalc.ps1 이 같은 CSV 로 봄 -
#  away·awaybg 는 게임 창을 내려 둔 때 빼기를 PowerShell 계산으로 부르는 곳까지 끝까지 돌려 봄)
# pmcalc: C#·PowerShell 계산 비교(check-pmcalc.ps1)
$all = @('basic', 'copyvsync', 'pause', 'hitch', 'longfreeze', 'capped', 'away', 'awaybg', 'legacy', 'pm19', 'pm20', 'lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink', 'bgload', 'procfail', 'nogame', 'untilstop', 'untilquick', 'gameexit', 'untilerr', 'errshort', 'freezelog', 'frzmany', 'focus', 'noadmin', 'nopm', 'pmfail', 'pmexit', 'nonv', 'dup', 'basic-ps', 'pause-ps', 'longfreeze-ps', 'away-ps', 'awaybg-ps', 'pmcalc', 'pc-basic', 'pc-good', 'pc-diskless', 'pc-amd', 'pc-laptop')
# -File 로 부르면 'basic,pause' 가 한 문자열로 와서 쉼표로 나눔. 모르는 이름은 알려 줌(조용히 건너뛰지 않게)
$Only = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$bad = @($Only | Where-Object { $all -notcontains $_ }); if ($bad.Count) { Write-Output ('  FAIL 모르는 시나리오: ' + ($bad -join ', ') + ' (가능: ' + ($all -join ', ') + ')'); exit 1 }
$scen = @($all | Where-Object { -not $Only.Count -or $Only -contains $_ })
$pw = (Get-Process -Id $PID).Path
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('gtcheck_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
function StartRun($s) {
  $o = Join-Path $tmp ($s + '.json'); $lg = Join-Path $tmp ($s + '.log')
  $psi = New-Object Diagnostics.ProcessStartInfo $pw
  # frzmany 는 멈춤이 많아 30초
  $runArgs = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'run-sim.ps1'), '-Scenario', $s, '-Seconds', $(if ($s -eq 'frzmany') { 30 } else { $Seconds }), '-Out', $o)
  if ($s -like 'pc-*') { $runArgs = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'run-pccheck.ps1'), '-Scenario', ($s -replace '^pc-', ''), '-Out', $o) }
  if ($s -eq 'pmcalc') { $runArgs = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'check-pmcalc.ps1')) }
  foreach ($a in $runArgs) { $psi.ArgumentList.Add([string]$a) }
  $psi.Environment['POWERSHELL_TELEMETRY_OPTOUT'] = '1'
  $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $p = [Diagnostics.Process]::Start($psi)
  # 출력 버퍼가 차서 멈추지 않게 비동기로 읽어 둠
  [pscustomobject]@{ s = $s; out = $o; log = $lg; p = $p; so = $p.StandardOutput.ReadToEndAsync(); se = $p.StandardError.ReadToEndAsync() }
}
function WaitRuns($rs) {
  $deadline = [DateTime]::Now.AddSeconds([math]::Max($Seconds, 30) + 90)
  foreach ($r in $rs) {
    $left = [int]([math]::Max(1, ($deadline - [DateTime]::Now).TotalMilliseconds))
    if (-not $r.p.WaitForExit($left)) {
      try { $r.p.Kill($true); [void]$r.p.WaitForExit(5000) } catch {}
      # 강제로 끝낸 실행은 스스로 작업 폴더를 못 지움 → 실행이 처음에 남긴 경로(결과 파일 이름 + .work)로 지움(GTSIM_KEEP=1 이면 남김)
      $wf = $r.out + '.work'
      if (-not $env:GTSIM_KEEP -and (Test-Path -LiteralPath $wf)) { try { $wd = ([IO.File]::ReadAllText($wf)).Trim(); if ($wd -and (Test-Path -LiteralPath $wd)) { Remove-Item -LiteralPath $wd -Recurse -Force -ErrorAction SilentlyContinue } } catch {} }
    }
  }
}
# 판정이 1초마다의 기록 시각에 달린 시나리오(멈춤 기록의 Alt+Tab·그때 상태, hitch 의 멈춘 칸, away 의 돌아온 뒤 첫 프레임 전 기록·awaybg 의 다른 창 구간,
# untilstop·untilquick·gameexit 의 끝에 뺀 시간·끝 구간·묶은 칸 평균, legacy 의 PresentMon 을 켠 순간부터 측정 시작까지)는 먼저 따로 돌림: 모두 한꺼번에 돌리면
# (4코어에 30개 넘게) 측정 1초 기록이 1.5초 넘게 밀려 빈 칸이 생기고, 그 칸이 멈춘 때와 겹치면 판정 근거가 없어짐
$first = @('freezelog', 'frzmany', 'focus', 'hitch', 'away', 'awaybg', 'away-ps', 'awaybg-ps', 'untilstop', 'untilquick', 'gameexit', 'legacy')
$runs1 = @(foreach ($s in @($scen | Where-Object { $first -contains $_ })) { StartRun $s }); WaitRuns $runs1
$runs2 = @(foreach ($s in @($scen | Where-Object { $first -notcontains $_ })) { StartRun $s }); WaitRuns $runs2
# 결과는 시나리오 목록 순서로
$runs = @(foreach ($s in $scen) { @($runs1 + $runs2) | Where-Object { $_.s -eq $s } })

$fail = 0
function Expect($cond, [string]$msg) {
  if ($cond) { Write-Output ('  ok   ' + $msg) } else { Write-Output ('  FAIL ' + $msg); $script:fail++ }
}
function HasVerdict($j, [string]$pat) { @($j.verdicts | Where-Object { $_ -match $pat }).Count -gt 0 }
function Between($v, $lo, $hi) { $null -ne $v -and [double]$v -ge $lo -and [double]$v -le $hi }
# 게임 창을 내려 둔 때로 뺀 시간(fps.exS)의 기대값: 진단 기록의 1초마다 줄(시각·맨 앞 창)로 프로그램과 같은 규칙의 다른 창 구간(앞뒤 게임 창
#  기록까지, 0.1초 칸)을 만들어 그 칸들의 시간을 더하되, 멈춤 기록의 멈춘 동안(그사이 프레임이 없음)은 빼고 Alt+Tab 멈춤은 그 길이를 더함
#  (게임 멈춤으로 본 멈춤은 남기고, 끝내려고 나간 때의 멈춤은 exS 에 안 들어감). 1초 기록이 밀려도(빈 칸·늦은 기록) 프로그램이 쓴 그 기록으로
#  셈해서 흔들리지 않음. 프레임이 구간 끝에 걸치는 만큼(한 프레임) 어긋날 수 있어 ±0.15초로 봄. left: 다른 창 구간 밖으로 남는 시간(초)
function ExpExS($x, [int]$sec) {
  $gp = [string]$x.gamePid; $lg = [string]$x.log
  $sm = @([regex]::Matches($lg, '(?m)^\[[^\]]+\]\s+(\d+\.\d)초 CPU .* 앞 (\S+) FPS') | ForEach-Object { [pscustomobject]@{ t = [double]$_.Groups[1].Value; fg = $_.Groups[2].Value } } | Where-Object { $_.fg -ne '-' })
  $fz = @([regex]::Matches($lg, '멈춤 \d+:\d\d [\d.]+(?:초|ms) \(([\d.]+)~([\d.]+)초\)[^\r\n]*→ (Alt\+Tab\(끝내려고 나간 때\)|Alt\+Tab|게임 멈춤)') | ForEach-Object { [pscustomobject]@{ x0 = [double]$_.Groups[1].Value; x1 = [double]$_.Groups[2].Value; k = $_.Groups[3].Value } })
  $cut = New-Object 'bool[]' ($sec * 10 + 1)
  for ($i = 0; $i -lt $sm.Count; $i++) {
    if ($sm[$i].fg -eq $gp) { continue }
    $k = $i; while ($k + 1 -lt $sm.Count -and $sm[$k + 1].fg -ne $gp) { $k++ }
    $lo = $(if ($i -gt 0) { $sm[$i - 1].t } else { 0.0 }); $hi = $(if ($k + 1 -lt $sm.Count) { $sm[$k + 1].t } else { [double]$sec })
    $c1 = [int][math]::Min($sec * 10, [math]::Floor($hi * 10))
    for ($c = [int][math]::Max(0, [math]::Floor($lo * 10)); $c -le $c1; $c++) { $cut[$c] = $true }
    $i = $k
  }
  # 맨 앞 창 감시로만 찾은 짧은 다른 창의 뺄 구간(진단 기록 줄)도 프로그램(StatsEx·PmStatsPs)과 같은 0.1초 칸 규칙(시작 칸 ~ 끝 칸, 끝 칸 포함)
  foreach ($m in [regex]::Matches($lg, '맨 앞 창 감시로만 찾은 다른 창 [\d.]+~[\d.]+초 [^\r\n]* → 뺄 구간 ([\d.]+)~([\d.]+)초')) {
    $c1 = [int][math]::Min($sec * 10, [math]::Floor([double]$m.Groups[2].Value * 10))
    for ($c = [int][math]::Max(0, [math]::Floor([double]$m.Groups[1].Value * 10)); $c -le $c1; $c++) { $cut[$c] = $true }
  }
  $ex = 0.0; $n = 0
  for ($c = 0; $c -lt $sec * 10; $c++) {
    if (-not $cut[$c]) { continue }
    $n++; $a = $c / 10.0; $b = $a + 0.1; $ov = 0.0
    foreach ($f in $fz) { $ov += [math]::Max(0.0, [math]::Min($b, $f.x1) - [math]::Max($a, $f.x0)) }
    $ex += 0.1 - $ov
  }
  foreach ($f in $fz) { if ($f.k -eq 'Alt+Tab') { $ex += $f.x1 - $f.x0 } }
  return [pscustomobject]@{ ex = $ex; left = $sec - $n / 10.0; smN = $sm.Count; fzN = $fz.Count }
}
function ExOk($j, $ee) { $null -ne $j.fps.exS -and [math]::Abs([double]$j.fps.exS - $ee.ex) -le 0.15 }
# 사용률 계산에서 뺄 nvidia-smi 줄 수의 기대값: 진단 기록의 1초마다 줄로 프로그램과 같은 다른 창 구간(앞뒤 게임 창 기록까지)을 만들고,
#  줄 번호(= 초) r 이 구간 앞뒤 1초 안쪽(lo-1 < r < hi+1)이면 뺌(1초 기록이 밀려도 프로그램이 쓴 그 기록으로 셈해서 흔들리지 않음)
function ExpNvRows($x, [double]$sec, [int]$rows) {
  $gp = [string]$x.gamePid
  $sm = @([regex]::Matches([string]$x.log, '(?m)^\[[^\]]+\]\s+(\d+\.\d)초 CPU .* 앞 (\S+) FPS') | ForEach-Object { [pscustomobject]@{ t = [double]$_.Groups[1].Value; fg = $_.Groups[2].Value } } | Where-Object { $_.fg -ne '-' })
  $lo = New-Object System.Collections.Generic.List[double]; $hi = New-Object System.Collections.Generic.List[double]
  for ($i = 0; $i -lt $sm.Count; $i++) {
    if ($sm[$i].fg -eq $gp) { continue }
    $k = $i; while ($k + 1 -lt $sm.Count -and $sm[$k + 1].fg -ne $gp) { $k++ }
    $lo.Add($(if ($i -gt 0) { $sm[$i - 1].t } else { 0.0 })); $hi.Add($(if ($k + 1 -lt $sm.Count) { $sm[$k + 1].t } else { $sec })); $i = $k
  }
  $n = 0
  for ($rw = 0; $rw -lt $rows; $rw++) { for ($w = 0; $w -lt $lo.Count; $w++) { if ($rw -gt $lo[$w] - 1 -and $rw -lt $hi[$w] + 1) { $n++; break } } }
  return $n
}
# 멈출 때까지 끝낸 때 끝 구간(마지막 게임 창 기록 ~ 측정 끝)을 빼는지(프로그램과 같은 규칙): 마지막 게임 창 기록이 측정 끝보다 앞이고 2초 안쪽일 때
#  (1초 기록이 1초 넘게 밀려 마지막 게임 창 기록이 측정 끝 뒤에 찍혔으면 뺄 끝 구간이 없음)
function TailNeeded($x, $j) {
  $t = LastGameT $x; if ($null -eq $t) { return $false }
  $d = [double]$j.durationS
  return ($t -lt $d -and $d - $t -le 2)
}
# 진단 기록의 1초마다 줄 중 마지막 게임 창 기록의 시각(없으면 $null)
function LastGameT($x) {
  $gl = @([regex]::Matches([string]$x.log, '(?m)^\[[^\]]+\]\s+(\d+\.\d)초 CPU .* 앞 (\S+) FPS') | Where-Object { $_.Groups[2].Value -eq [string]$x.gamePid })
  if (-not $gl.Count) { return $null }
  return [double]$gl[-1].Groups[1].Value
}

foreach ($r in $runs) {
  if ($r.s -eq 'pmcalc') {
    # 계산 비교는 자기 출력([계산 비교: …] / ok / FAIL)을 그대로 보여 줌
    $txt = ($r.so.Result + $r.se.Result).Trim()
    if ($txt -match '^skip') { Write-Output $txt; continue }
    $txt -split "`r?`n" | Where-Object { $_ -notmatch '^계산 비교 (모두 통과|\d+개 실패)' } | ForEach-Object { Write-Output $_; if ($_ -match '^\s*FAIL') { $script:fail++ } }
    if ($r.p.ExitCode -ne 0 -and $txt -notmatch 'FAIL') { Write-Output ('[계산 비교]'); Expect $false ('계산 비교 실행 실패: ' + $txt.Substring(0, [math]::Min(400, $txt.Length))) }
    continue
  }
  Write-Output ('[{0}]' -f $r.s)
  if (-not (Test-Path $r.out)) {
    Expect $false ('결과 없음 (시간 초과 또는 오류) ' + ($r.so.Result + $r.se.Result).Trim().Substring(0, [math]::Min(400, ($r.so.Result + $r.se.Result).Trim().Length)))
    continue
  }
  $x = Get-Content -Raw $r.out | ConvertFrom-Json
  $j = $x.json
  Expect ($x.exit -eq 0) ('종료 코드 0 (실제 {0}, {1}초)' -f $x.exit, $x.secs)
  if ($r.s -eq 'dup') {
    Expect (-not $x.resultFile -and $x.console -match '이미 실행 중') '이미 실행 중이면 바로 끝남(측정·결과 파일 없음)'
    Expect ($x.log -eq $x.logMark -and $null -eq $x.prevLog) ('측정 중인 다른 실행의 진단 기록을 건드리지 않음(-prev 로도 안 밀어냄) (실제 {0}자, -prev {1})' -f ([string]$x.log).Length, ($null -ne $x.prevLog))
    Expect (-not @($x.calls).Count) ('측정 도구를 띄우지 않음 (실제 {0}개)' -f @($x.calls).Count)
    continue
  }
  if ($r.s -eq 'errshort') {
    # 측정 중 오류가 20초 전에 남(10번째 1초 기록): 결과 없이 알림만, 측정 도구·임시 파일 정리, 진단 기록에 오류와 끝난 까닭
    Expect (-not $x.resultFile -and $null -eq $j -and $x.console -match '측정 중 오류가 나 9초에서 끝났어요\. 20초 이상 재야 결과가 나와요 - 다시 재 주세요\(오류 내용은 진단 기록에\)' -and $x.console -notmatch '평균 \d+fps') ('20초 전 오류: 결과 없이 알림 (결과 파일 {0}, 콘솔 끝: {1})' -f $x.resultFile, ([string]$x.console).Trim().Split("`n")[-1])
    Expect ($x.log -match '측정 중 오류: sim: 측정 반복 안에서 예기치 않은 오류' -and $x.log -match '측정 중 오류 - 측정 시간이 짧아 결과 없음') '진단 기록: 오류 내용·결과 없이 끝난 까닭'
    Expect (-not @($x.tmpLeft).Count -and -not @($x.procsLeft).Count) ('임시 파일·측정 도구 정리 (남은 것: {0} {1})' -f (@($x.tmpLeft) -join ', '), (@($x.procsLeft) -join ', '))
    Expect (-not @($x.errors).Count) ('숨은 오류 없음' + $(if (@($x.errors).Count) { ': ' + ((@($x.errors) | ForEach-Object { '{0}줄 {1}' -f $_.line, $_.msg }) -join ' / ') } else { '' }))
    continue
  }
  if ($r.s -like 'pc-*') {
    $j = $x.json
    Expect ($x.resultFile -and $j) '결과 파일(pc-check-result.txt)·결과 코드'
    Expect ($x.shareSame -and $x.clipSame) '공유 폴더 seat-7.txt·클립보드에 같은 결과 코드'
    Expect (-not @($x.errors).Count) ('숨은 오류 없음' + $(if (@($x.errors).Count) { ': ' + ((@($x.errors) | ForEach-Object { '{0}줄 {1}' -f $_.line, $_.msg }) -join ' / ') } else { '' }))
    if (-not $j) { continue }
    Expect ($j.v -eq 2 -and $j.seat -eq 7 -and $j.computer -eq 'PC-007') '버전·좌석(컴퓨터 이름 PC-007 → 7번)'
    Expect (@($j.pings).Count -eq 6 -and @($j.tcp).Count -eq 7) ('핑 6곳·TCP 7곳 (실제 {0}·{1})' -f @($j.pings).Count, @($j.tcp).Count)
    $cf = @($j.pings | Where-Object { $_.host -eq '1.1.1.1' })[0]; Expect ($cf.recv -eq 0 -and $cf.sent -eq 5 -and $cf.loss -eq 100) '응답 없는 핑 대상은 5번만 보내고 손실 100%'
    $rb = @($j.tcp | Where-Object { $_.host -eq 'www.roblox.com' })[0]
    if ($r.s -eq 'pc-amd') { Expect (-not @($j.tcp | Where-Object { $_.ok }).Count) 'TCP: 인터넷이 끊겨 모두 실패' }
    else { Expect ($rb.ok -eq $false -and @($j.tcp | Where-Object { $_.ok }).Count -eq 6) 'TCP: 이름 못 푼 서버만 실패' }
    $ws = @($j.warns)
    function W1([string]$pat) { Expect (@($ws | Where-Object { $_ -match $pat }).Count -eq 1) ('손볼 곳: ' + $pat) }
    function W0([string]$pat) { Expect (-not @($ws | Where-Object { $_ -match $pat }).Count) ('손볼 곳에 없음: ' + $pat) }
    function OkLine([string]$pat) { Expect ($x.console -match ('○ .*' + $pat)) ('정상 표시: ' + $pat) }
    switch ($r.s) {
      'pc-basic' {
        Expect ($j.cpu -eq 'Intel(R) Core(TM) i5-14400F' -and $j.cores -eq 10 -and $j.threads -eq 16 -and $j.board -match 'B760') 'CPU·메인보드'
        Expect ($j.gpus[0].vram -eq 8 -and $j.gpus[0].driverDate -and $j.gpuLive.tempC -eq 45 -and $j.gpuLive.pcieWidth -eq 8) '그래픽: 레지스트리 VRAM 8GB·드라이버 날짜·nvidia-smi 실시간'
        Expect ($j.displays[0].name -eq 'Samsung LS24AG32' -and $j.displays[0].hz -eq 60 -and $j.displays[0].maxHz -eq 144) ('모니터 이름·60Hz/최대 144Hz (실제 {0} {1}/{2})' -f $j.displays[0].name, $j.displays[0].hz, $j.displays[0].maxHz)
        Expect ($j.ramSpeed -eq 2133 -and $j.ramRated -eq 3200 -and $j.ramXmpOff -eq $true) 'XMP 꺼짐(2133/정격 3200)'
        Expect ($j.power -eq '균형 조정' -and $j.secureBoot -eq '켜짐' -and $j.tpm -match '2\.0' -and $j.rebootPending -eq $true -and $j.mouseAccel -eq $true) '전원·보안 부팅·TPM·재부팅 대기·마우스 가속'
        Expect (@($j.mice) -contains 'Logitech G102 LIGHTSYNC Gaming Mouse') ('마우스 이름(제조사+장치 설명) (실제 {0})' -f (@($j.mice) -join ','))
        $tp = @($j.topProcs)
        Expect ($tp[0].name -eq 'xmrig' -and (Between $tp[0].pct 30 41) -and -not @($tp | Where-Object { $_.name -in @('pwsh', 'Idle', '_Total', 'notepad', 'svchost') }).Count) ('CPU 많이 쓰는 프로그램: 2초 사이 차이, 자기 자신·Idle·PID 재사용 빼기 (실제 {0})' -f (($tp | ForEach-Object { '{0} {1}%' -f $_.name, $_.pct }) -join ', '))
        $mm = @($tp | Where-Object { $_.name -eq 'MsMpEng' })[0]; $ch = @($tp | Where-Object { $_.name -eq 'chrome' })[0]
        Expect ((Between $mm.pct 5.9 6.1) -and (Between $ch.pct 1.9 2.1)) ('성능 카운터로: 서비스(MsMpEng 6%)도 보이고 같은 이름(chrome·chrome#1)은 합침 (실제 MsMpEng {0}%, chrome {1}%)' -f $mm.pct, $ch.pct)
        foreach ($pat in @('60Hz로 설정됨', '고성능으로', 'XMP/EXPO 켜기', '재부팅 대기', '여유 공간', '드라이버가 오래됨', 'PL1', '포인터 정밀도', 'CPU를 많이 씀: xmrig')) { W1 $pat }
        # 오류 기록·게임 로그(10단계): 블루스크린 0x116(꺼짐 기록·보고 두 곳 → 2번), 전원 꺼짐, 그래픽 멈춤(4101 2번 + 라이브 커널 141), CPU 수정 오류, 배그 그래픽 드라이버 모듈 꺼짐(이벤트 2번·WER 1개 → 2번), 메모장은 1번이라 빠짐
        $e = $j.errs
        Expect ($e.sysOk -and $e.appOk -and $e.bsod[0].c -eq '0x116' -and $e.bsod[0].n -eq 2 -and $e.bsod[0].k -eq 'gpu' -and $e.off -eq 1 -and $e.tdr -eq 2 -and $e.whea.cpu -eq 1) ('이벤트 로그: 블루스크린·꺼짐·TDR·WHEA (실제 {0})' -f ($e | ConvertTo-Json -Compress -Depth 4).Substring(0, 200))
        Expect ($e.crash[0].exe -eq 'TslGame.exe' -and $e.crash[0].mod -eq 'nvwgf2umx.dll' -and $e.crash[0].k -eq 'gpu' -and $e.crash[0].n -eq 2 -and $e.crash[0].nx -eq 'Steam' -and $e.wer -eq 1) '오류 종료: 게임 먼저·오류 모듈 종류·WER 보고와 합침'
        Expect ($e.dmp.n -eq 1 -and @($e.dmp.codes) -contains '0x116' -and $e.testSign -and @($e.acSvc) -contains 'BEService' -and @($e.van) -contains 'VAN 57' -and @($e.van).Count -eq 1) '덤프 헤더 정지 코드·테스트 서명·안티치트 서비스·VAN 코드(같은 코드 한 번)'
        $gm = @{}; foreach ($g in @($e.games)) { $gm[$g.id] = $g }
        Expect ($gm.lol.logs -eq 1 -and -not @($gm.lol.k.PSObject.Properties).Count -and $gm.val.k.gpu -eq 1 -and $gm.pubg.crash -eq 1 -and $gm.pubg.k.gpu -eq 1 -and @($gm.pubg.codes) -contains 'c0000005' -and $gm.ow.crash -eq 1 -and @($gm.ow.codes) -contains 'BLZOWCLI00000001') ('게임 로그: 롤 경기 로그·발로란트 장치 제거·배그 크래시 폴더(GPUCrash·덤프 예외 코드)·오버워치 오류 보고 (실제 {0})' -f (@($e.games) | ConvertTo-Json -Compress -Depth 4))
        Expect (-not ($x.console -match 'Riot Client\\Data|RiotGamesPrivateSettings')) '라이엇 개인 설정 폴더는 안 읽음'
        foreach ($pat in @('블루스크린 2번 .*0x116 VIDEO_TDR_FAILURE.*DDU', '갑자기 꺼짐 1번', '그래픽 드라이버 응답 중지 3번', 'CPU 하드웨어 오류', 'TslGame\.exe 꺼짐 2번 \(오류 모듈 nvwgf2umx\.dll, c0000005\)', '안티치트 서비스 시작 실패: BEService', '테스트 서명', 'VAN 57\(재부팅', '발로란트 기록: 그래픽 장치 제거', '배그 기록: .*크래시 기록 1개.*c0000005', '오버워치 기록: .*BLZOWCLI00000001')) { W1 $pat }
        W0 'notepad'; W0 '롤·롤토체스 기록'
        Expect ($ws.Count -eq 20) ('손볼 곳은 위 20개뿐 (실제 {0}개: {1})' -f $ws.Count, ($ws -join ' / '))
        Expect ($j.ramRatedSrc -eq 'pn') 'XMP 정격은 제품 번호(F4-3200)에서'
        foreach ($pat in @('보안 부팅 켜짐 · TPM 2\.0', '외부 핑 \d+ms', '유선 랜 1000Mbps')) { OkLine $pat }
      }
      'pc-good' {
        Expect ($j.errs.sysOk -and @($j.errs.games).Count -eq 1 -and $j.errs.games[0].id -eq 'rbx' -and $j.errs.games[0].logs -eq 1) '오류 기록 없음·로블록스 로그만(문제 없음)'
        OkLine '최근 14일 블루스크린·갑자기 꺼짐·그래픽 드라이버 응답 중지·하드웨어 오류 기록 없음(\r|\n)'
        Expect ($ws.Count -eq 0 -and $x.console -match '특별히 손볼 곳이 없어요') ('손볼 곳 없음 (실제 {0})' -f ($ws -join ' / '))
        Expect ($j.ramXmpOff -eq $false -and $j.ramSpeed -eq 6000 -and $j.power -eq '고성능') 'XMP 켜짐·고성능(영문 윈도우 이름도)'
        Expect (@($j.topProcs)[0].name -eq 'chrome') ('성능 카운터를 못 쓰면 Get-Process 로 (실제 {0})' -f @($j.topProcs)[0].name)
      }
      'pc-diskless' {
        Expect ($j.diskless -eq $true -and $j.disklessWhy -match 'iSCSI') ('노하드 추정 (실제 {0})' -f $j.disklessWhy)
        Expect (-not @($ws | Where-Object { $_ -match '여유 공간|재부팅' }).Count) '노하드는 디스크 여유·재부팅 대기를 손볼 곳에 넣지 않음(서버 이미지 쪽, 웹 앱과 같게)'
        Expect ($j.monitorOnIgpu -eq $true) '모니터가 내장 그래픽(메인보드) 단자에 연결됨 판정'
        W1 '메인보드\(내장 그래픽\) 단자'; W0 '60Hz로 설정됨'
        W1 '보안 부팅 꺼짐 .*UEFI'; W1 'TPM 2\.0 없음'
        OkLine '외부 핑은 모두 막힘 - 게임사 서버 접속은 정상'
        Expect ($j.errs.from -match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$' -and $j.errs.noPf -eq $true -and $j.errs.iscsi -eq 3) ('기록 범위(재부팅으로 지워짐)·페이지 파일 없음·노하드 연결 오류 (실제 {0} {1} {2})' -f $j.errs.from, $j.errs.noPf, $j.errs.iscsi)
        W1 '노하드 연결 오류 3번'; W1 '^페이지 파일 없음'; W1 'fczf\.exe 꺼짐 1번 \(오류 모듈 fczf\.exe, c0000006\) - 게임 파일을 못 읽음'
        OkLine '오류 기록은 .*부터만 남아 있어요'
      }
      'pc-amd' {
        Expect ($null -eq $j.gpuLive -and $j.gpus[0].name -eq 'AMD Radeon RX 7600') 'AMD: nvidia-smi 없음'
        $gw = @($j.pings | Where-Object { $_.isGateway })[0]; Expect ($gw.loss -eq 25 -and @($ws | Where-Object { $_ -match '게이트웨이 핑 불안정' }).Count -eq 1) ('게이트웨이 손실 25% 판정 (실제 {0}%)' -f $gw.loss)
        Expect ($j.secureBoot -eq '확인 불가') '보안 부팅 값을 못 읽으면 확인 불가'
        Expect ($j.gpus[0].vram -eq 8) ('VRAM: 같은 이름 키가 2개여도 이 장치 자신의 키(8GB) (실제 {0})' -f $j.gpus[0].vram)
        Expect ($j.ramSpeed -eq 4800 -and $j.ramRated -eq 5600 -and $j.ramRatedSrc -eq 'spd' -and $j.ramXmpOff -eq $false) ('XMP 없는 DDR5-5600 이 4800 으로: XMP 꺼짐 아님 (실제 {0}/{1} {2} {3})' -f $j.ramSpeed, $j.ramRated, $j.ramRatedSrc, $j.ramXmpOff)
        W0 'XMP'; OkLine '램은 5600까지 지원'
        W1 '윈도우 빌드 18363'; W0 '보안 부팅|TPM'
        W1 '외부 인터넷 응답 없음'; W1 '랜 연결 속도 100Mbps'
        Expect ($j.errs.sysOk -eq $false -and $x.console -match '윈도우 이벤트 로그를 못 읽었어요' -and -not ($x.console -match '○ 최근 14일 블루스크린')) '이벤트 로그를 못 읽으면 기록 없음(정상)이라고 하지 않음'
      }
      'pc-laptop' {
        Expect ($j.monitorOnIgpu -eq $false -and $j.displays[0].internal -eq $true) '노트북 내장 화면: 내장 그래픽 연결이 정상(경고 없음)'
        W1 '와이파이로 연결됨'
        Expect ($ws.Count -eq 1) ('손볼 곳은 와이파이뿐 (실제 {0}개: {1})' -f $ws.Count, ($ws -join ' / '))
        OkLine '램은 5600까지 지원'
      }
    }
    continue
  }
  Expect ($x.resultFile -and $j) '바탕 화면 결과 파일·결과 코드'
  Expect $x.clipSame '클립보드(clip.exe 대체)에 같은 결과 코드'
  if (-not $j) { continue }
  $base = $r.s -replace '-ps$', ''
  # 계산 방식(-ps 면 PowerShell): 진단 기록의 '뺀 FPS' 줄 끝에 남김
  $calcX = $(if ($base -eq $r.s) { 'cs' } else { 'ps' })
  # 멈출 때까지(untilstop·untilquick·gameexit): 측정 시간은 끝낸 순간까지(끝내려고 게임에서 나온 마지막 몇 초는 뺌), untilstop 은 시간별 그래프를 10칸 이하로 묶음(tlStep 초씩).
  #  untilerr: 측정 중 오류가 난 때까지(22번째 조회에서 오류 → 21초. 부하로 1초 기록이 밀려 빈 칸을 채우면 22초)
  $secX = $(if ($base -eq 'frzmany') { 30 } else { $Seconds })
  $durOk = $(if ($base -eq 'untilstop') { Between $j.durationS 21 26 } elseif ($base -eq 'untilquick') { Between $j.durationS 26 31 } elseif ($base -eq 'gameexit') { Between $j.durationS 20 22 } elseif ($base -eq 'untilerr') { Between $j.durationS 21 22 } else { $j.durationS -eq $secX })
  Expect ($j.kind -eq 'game' -and $j.seat -eq 7 -and $durOk) ('종류·좌석·측정 시간 (실제 {0}초)' -f $j.durationS)
  $tlN = $(if ($base -in @('untilstop', 'untilquick', 'gameexit', 'untilerr')) { if ($j.tlStep) { [int][math]::Ceiling($j.durationS / $j.tlStep) } else { [int]$j.durationS } } else { $secX })
  Expect (@($j.tl.cpu).Count -eq $tlN) ('CPU 시간축 {0}칸 (실제 {1})' -f $tlN, @($j.tl.cpu).Count)
  Expect ($x.console -notmatch 'Exception|오류가 발생|is not recognized') '콘솔에 예외 없음'
  Expect (-not @($x.procsLeft).Count) ('끝난 뒤 측정 도구가 남지 않음' + $(if (@($x.procsLeft).Count) { ': ' + (@($x.procsLeft) -join ', ') } else { '' }))
  Expect (-not @($x.tmpLeft).Count) ('임시 파일 정리' + $(if (@($x.tmpLeft).Count) { ': ' + (@($x.tmpLeft) -join ', ') } else { '' }))
  # try/catch 로 조용히 넘긴 오류가 없어야 함(새 기능이 실제 PC 에서 몰래 빠지는 것을 잡음)
  Expect (-not @($x.errors).Count) ('숨은 오류 없음' + $(if (@($x.errors).Count) { ': ' + ((@($x.errors) | Select-Object -First 6 | ForEach-Object { '{0}줄 {1}' -f $_.line, $_.msg }) -join ' / ') } else { '' }))
  # 진단 기록(%TEMP%\pcbang-game-test-log.txt): 시작·측정 도구·측정 시작·1초마다의 값·끝난 이유, 결과 요약에 파일 위치 안내
  $lgN = @([regex]::Matches([string]$x.log, '(?m)^\[\d\d:\d\d:\d\d\.\d{3}\]\s+\d+\.\d초 CPU \S+ 코어 \S+ 그래픽 \S+ 메모리 \S+ 저장 \S+ms 핑 ')).Count
  Expect ($x.log -match '실전 게임 테스트 시작 - PowerShell' -and $x.log -match '측정 도구: PresentMon ' -and $x.log -match '측정 시작 - 1초마다' -and $lgN -ge [math]::Min(10, $j.durationS) -and $x.log -match '\] 끝: 결과 정리 끝') ('진단 기록: 시작·측정 도구·1초마다 {0}줄·끝' -f $lgN)
  # 진단 기록 위치는 실제 경로(Win+R 에 붙여넣으면 열림). 공유 폴더를 안 정했으면 다시 켜면 지워질 수 있다는 안내
  $lgPath = Join-Path $x.work 'temp/pcbang-game-test-log.txt'
  Expect ($x.console -match ('1초마다의 기록\(진단 파일\): ' + [regex]::Escape($lgPath) + ' - Win\+R 에 붙여넣으면 열려요')) ('요약: 진단 기록 파일 위치(실제 경로 {0})' -f $lgPath)
  if ($base -ne 'basic') { Expect ($x.console -match '다시 켜면 이 기록이 지워져요 - 공유 폴더\(-Share\)를 정하면 거기에도 남아요') '요약: 공유 폴더가 없으면 사본 안내' }
  $hasFps = $base -in @('basic', 'copyvsync', 'pause', 'hitch', 'longfreeze', 'capped', 'away', 'awaybg', 'legacy', 'pm19', 'pm20', 'lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink', 'bgload', 'procfail', 'untilstop', 'untilquick', 'gameexit', 'untilerr', 'freezelog', 'frzmany', 'focus', 'nonv')
  # 맨 앞 창 감시(가짜 - 모의 실행 일정표의 경계 시각·가짜 FgPid 가 답을 바꾼 때): 게임 창이 아닌 때 횟수, 다른 프로그램 창이 잠깐 앞에 온 것은 focus 에만
  #  (untilstop 은 끝내려고 나간 때가 잘라 낸 뒤라 0, gameexit 은 1초 기록 사이에 먼저 앞에 온 런처의 끝 구간 1개 - 1초 기록이 밀려 그 순간이 측정 끝 뒤면 0)
  $fgE = @{ basic = 0; away = 2; awaybg = 1; freezelog = 1; frzmany = 2; hzaway = 1; untilstop = 0; untilquick = 0; gameexit = 1; untilerr = 0; focus = 3 }
  if ($fgE.ContainsKey($base)) { $fbE = $(if ($base -eq 'focus') { 3 } else { 0 }); Expect (($j.fgSw -eq $fgE[$base] -or ($base -eq 'gameexit' -and $j.fgSw -eq 0)) -and $j.fgBrief -eq $fbE) ('맨 앞 창 감시: 게임 창이 아닌 때 {0}번·그중 다른 프로그램 창이 잠깐 먼저 앞에 온 것 {1}번(이 점검 프로그램 창은 안 셈) (실제 {2}번·{3}번)' -f $fgE[$base], $fbE, $j.fgSw, $j.fgBrief) }
  # PresentMon 실행 방식: 새 버전은 표준 출력(측정 중에도 읽힘)+QPC 시각, 옛 버전(legacy)은 결과 파일. 둘 다 이 콘솔에서 창 없이(보안 경고 창 없음)
  $pmc = @($x.calls | Where-Object { $_.file -like 'PresentMon*' })
  if ($base -in @('noadmin', 'nopm', 'nogame')) { Expect (-not $pmc.Count) 'PresentMon 실행 안 함' }
  elseif ($base -eq 'pmexit') { Expect ($pmc.Count -eq 1 -and $pmc[0].args -match '-output_file') ('도움말이 안 나오는 PresentMon 은 결과 파일 방식 (실제 {0})' -f $pmc[0].args) }
  elseif ($base -eq 'legacy') { Expect ($pmc.Count -eq 1 -and $pmc[0].args -match '-output_file' -and $pmc[0].args -notmatch 'output_stdout|qpc_time' -and $pmc[0].nnw) ('옛 PresentMon: 결과 파일 방식 (실제 {0})' -f $pmc[0].args) }
  elseif ($base -ne 'pmfail') { Expect ($pmc.Count -eq 1 -and $pmc[0].args -match '^-output_stdout -qpc_time ' -and $pmc[0].args -match '-session_name pcbang_game' -and $pmc[0].nnw -and $pmc[0].out -and $pmc[0].err) ('PresentMon: 표준 출력·QPC 시각·전용 세션·창 없이 (실제 {0})' -f $pmc[0].args) }
  if ($hasFps) {
    Expect ($null -ne $j.fps) 'FPS 측정됨'
    if ($base -eq 'legacy') { Expect (Between @($j.tl.fps).Count ($Seconds - 2) ($Seconds + 1)) ('FPS 시간축 {0}±2칸 (실제 {1})' -f $Seconds, @($j.tl.fps).Count) }
    else { Expect (@($j.tl.fps).Count -eq $tlN -and @($j.tl.ftMax).Count -eq $tlN) ('FPS 시간축이 측정 시간과 딱 맞음 {0}칸 (실제 {1})' -f $tlN, @($j.tl.fps).Count) }
    Expect ($j.app -eq 'TslGame.exe') ('게임 이름 TslGame.exe (실제 {0})' -f $j.app)
    Expect ($j.ping.gsHost -eq '203.0.113.10') '게임 서버 연결 찾음'
    Expect ($j.pmCalc -eq $calcX) ('계산 방식: {0}' -f $j.pmCalc)
    Expect ($j.pmMode -eq $(if ($base -eq 'legacy') { 'file' } else { 'live' })) ('PresentMon 방식 기록: {0}' -f $j.pmMode)
    if ($base -ne 'legacy') { Expect ($x.console -match '\| FPS\s+[1-9]\d* \|') '측정 중 실시간 FPS 표시' }
    # 표시 방식 비율·화면에 나간 FPS 는 비율로만 계산(측정 시간 밖 프레임이 섞여도 100%·평균 FPS 를 넘지 않음)
    if ($j.present) { Expect (($null -eq $j.present.modePct -or $j.present.modePct -le 100) -and ($null -eq $j.present.displayedFps -or ($null -ne $j.fps -and $j.present.displayedFps -le $j.fps.avg + 0.1))) ('표시 방식 비율 100% 이하·화면에 나간 FPS ≤ 평균 (실제 {0}% · {1} / {2}fps)' -f $j.present.modePct, $j.present.displayedFps, $j.fps.avg) }
  } else {
    Expect ($null -eq $j.fps) 'FPS 없음'
    if ($base -ne 'pmexit') { Expect ($j.pmUsed -eq $false) 'PresentMon 사용 안 함 표시' }
  }
  switch ($base) {
    'basic' {
      Expect (Between $j.fps.avg 135 146) ('평균 fps 135~146 (실제 {0})' -f $j.fps.avg)
      Expect ($j.fps.stutters -eq 3) ('끊김 3번 (실제 {0})' -f $j.fps.stutters)
      Expect ($j.fps.low1 -lt $j.fps.avg) '1% 최저 < 평균'
      Expect ($j.fps.freezeN -eq 0) '화면 멈춤 0번'
      Expect ($j.present.mode -eq 'Composed: Flip' -and $j.present.vsync -eq $false -and $j.present.tearing -eq $true) '표시 방식 플립·수직 동기화 꺼짐·찢김 허용'
      Expect (Between $j.latency.med 20 30) ('입력 지연 20~30ms (실제 {0})' -f $j.latency.med)
      Expect ($j.gpuBusyPct -ge 90 -and $j.bottleneck -eq '그래픽') ('그래픽 병목 (GPU Busy {0}%, {1})' -f $j.gpuBusyPct, $j.bottleneck)
      Expect ($j.gpu.vramTotal -eq 8188 -and $j.gpu.pcieWidth -eq 8 -and $j.gpu.powerCapPct -ge 90) 'nvidia-smi: VRAM 총량·PCIe·전력 한도 이유'
      Expect (@($j.tl.power | Where-Object { $null -eq $_ }).Count -ge 1) '전력 [N/A] 초는 빈 칸으로 유지'
      Expect ($j.awayS -eq 0) ('게임 창이 계속 맨 앞 (awayS {0})' -f $j.awayS)
      Expect (-not (HasVerdict $j 'Alt\+Tab|멈춘')) '멈춤·자리 비움 판정 없음'
      # 게임 중 화면 모드(5초마다 읽음): 144Hz = 모니터 최고 → 주사율 판정 없음. 함께 돈 프로그램은 2% 미만이거나 윈도우·측정 도구라 목록 없음
      Expect ($j.hz -eq 144 -and $j.hzMax -eq 144 -and $j.resW -eq 1920 -and $j.resH -eq 1080) ('게임 화면 1920x1080 144Hz · 모니터 최고 144Hz (실제 {0}x{1} {2}Hz / {3})' -f $j.resW, $j.resH, $j.hz, $j.hzMax)
      Expect ($j.hzDesk -eq 144 -and $j.deskW -eq 1920 -and $j.deskH -eq 1080) ('바탕 화면 1920x1080 144Hz (실제 {0}x{1} {2}Hz)' -f $j.deskW, $j.deskH, $j.hzDesk)
      Expect (-not (HasVerdict $j 'Hz로 나옴|Hz까지만|주사율이')) '주사율 판정 없음'
      Expect (-not @($j.bg).Count) ('함께 돈 프로그램 없음 (실제 {0})' -f ((@($j.bg) | ForEach-Object { $_.name }) -join ', '))
      Expect ($j.bgCpu -eq 'perf') ('프로그램별 CPU 는 성능 카운터로 셈 (실제 {0})' -f $j.bgCpu)
      Expect ($x.console -match '게임 화면: 1920x1080 144Hz \(모니터 최고 144Hz\)') '요약: 게임 화면 줄'
      # 멈춤 기록·윈도우 이벤트·저장 장치 응답: 120ms 끊김은 멈춤(0.2초 넘게)이 아님, 이벤트 없음(빈 목록), 저장 장치 3ms
      Expect ($j.frzN -eq 0 -and @($j.frz).Count -eq 0 -and $j.PSObject.Properties.Name -contains 'frz') ('멈춤 기록 없음 (실제 {0}번)' -f $j.frzN)
      Expect ($j.PSObject.Properties.Name -contains 'ev' -and @($j.ev).Count -eq 0) ('윈도우 이벤트 읽음·관련된 것 없음 (실제 {0}개)' -f @($j.ev).Count)
      Expect ($j.disk.latMax -eq 3 -and $j.disk.latAvg -eq 3 -and @($j.tl.disk).Count -eq $Seconds -and -not @($j.tl.disk | Where-Object { $null -ne $_ -and $_ -ne 3 }).Count) ('저장 장치 응답 3ms·그래프 {0}칸 (실제 평균 {1} 최고 {2})' -f @($j.tl.disk).Count, $j.disk.latAvg, $j.disk.latMax)
      Expect ($x.console -match '측정 중 윈도우 이벤트\(게임 멈춤 관련 경고·오류\): 없음\r?\n' -and $x.console -match '저장 장치 응답\(읽기·쓰기 한 번, 가장 느린 디스크\): 평균 3ms · 최고 3ms' -and $x.console -notmatch '멈춤 기록') '요약: 이벤트 없음·저장 장치 응답 줄(가장 느린 디스크 - USB 메모리·합친 값은 안 씀), 멈춤 기록 줄 없음'
      Expect (-not (HasVerdict $j '윈도우 이벤트|WHEA|0\.2초 넘게 멈춘')) '이벤트·멈춤 겹침 판정 없음'
      Expect ($j.PSObject.Properties.Name -notcontains 'evErr' -and $j.PSObject.Properties.Name -notcontains 'evN') '이벤트를 끝까지 읽음(일부만 읽음 표시 없음)'
      # 지난 실행의 진단 기록은 -prev 로 하나 남김. 공유 폴더(-Share): 결과 파일과 진단 기록 사본(끝 줄까지 이 PC 의 기록과 같음)
      Expect ($x.prevLog -eq $x.logMark) '지난 실행의 진단 기록은 -prev 로 남김'
      $shR = @($x.share | Where-Object { $_.name -match '^game-seat-7-\d{8}-\d{4}\.txt$' })[0]; $shL = @($x.share | Where-Object { $_.name -match '^game-seat-7-\d{8}-\d{6}-log\.txt$' })[0]
      Expect (@($x.share).Count -eq 2 -and $shR -and $shR.text.Trim() -eq $x.code -and $x.console -match '공유 폴더에도 저장: ') ('공유 폴더에 같은 결과 코드 (파일 {0})' -f ((@($x.share) | ForEach-Object { $_.name }) -join ', '))
      Expect ($shL -and $shL.text -eq $x.log -and $shL.text -match '\] 끝: 결과 정리 끝' -and $x.console -match ('진단 기록 사본\(공유 폴더\): .*' + [regex]::Escape($shL.name))) ('공유 폴더에 진단 기록 사본 - 끝 줄까지 같음 ({0}자 / 이 PC {1}자)' -f ([string]$shL.text).Length, ([string]$x.log).Length)
    }
    'copyvsync' {
      Expect ($j.present.mode -match 'Copy' -and $j.present.vsync -eq $true) '창 모드(복사)·수직 동기화 켜짐'
      Expect (Between $j.present.droppedPct 20 30) ('화면에 못 나간 프레임 20~30% (실제 {0})' -f $j.present.droppedPct)
      Expect ($j.latency.med -ge 50) '입력 지연 50ms 이상'
      Expect ($j.bottleneck -eq 'CPU') ('CPU 병목 (실제 {0})' -f $j.bottleneck)
      foreach ($pat in @('창 모드', '수직 동기화', '화면에 못 나간', '입력 지연')) { Expect (HasVerdict $j $pat) ('판정: ' + $pat) }
    }
    'pause' {
      Expect ($j.fps.freezeN -eq 1 -and $j.fps.freezeMaxMs -ge 6900) ('7초 멈춤 1번 (실제 {0}번, {1}ms)' -f $j.fps.freezeN, $j.fps.freezeMaxMs)
      Expect (Between $j.fps.pauseS 6.9 7.1) ('FPS 계산에서 뺀 공백 7초 (실제 {0})' -f $j.fps.pauseS)
      Expect (Between $j.fps.avg 135 146) ('공백을 뺀 평균 fps (실제 {0})' -f $j.fps.avg)
      Expect ($j.fps.stutters -eq 0 -and $j.fps.maxms -lt 100) '공백은 끊김·최대 프레임 시간에 안 섞임'
      Expect (@($j.tl.fps | Where-Object { $_ -eq 0 }).Count -ge 5) '그래프에 멈춘 초는 0fps'
      Expect (HasVerdict $j '1초 넘게 멈춘') '판정: 화면 멈춤'
      Expect ($x.console -match '화면 멈춤\(1초 이상\) 1번') '요약: 화면 멈춤 줄'
    }
    'hitch' {
      Expect ($j.fps.freezeN -eq 1 -and $j.fps.pauseS -eq 0) ('1.5초 멈춤 1번, 공백 0초 (실제 {0}번, {1}초)' -f $j.fps.freezeN, $j.fps.pauseS)
      Expect ($j.fps.stutters -ge 1 -and $j.fps.maxms -ge 1400) '1.5초 프레임은 끊김·최대 프레임 시간에 들어감'
      Expect (HasVerdict $j '1초 넘게 멈춘') '판정: 화면 멈춤'
      # 멈춤 기록: 1.5초 멈춤 1번(그 초에 멈춘 프레임이 끝남 → 시작 초를 거슬러 셈), 겹친 이벤트·저장 장치·CPU 없음
      $z = @($j.frz)[0]
      Expect ($j.frzN -eq 1 -and @($j.frz).Count -eq 1 -and (Between $z.ms 1450 1560) -and $null -ne $z.t -and -not @(@($z.why) | Where-Object { $_ -in @('drv', 'iscsi', 'disk', 'whea', 'app', 'cpu', 'away') }).Count) ('멈춤 기록 1번 1.5초·겹친 원인 없음 (실제 {0}번, {1}초 {2}ms [{3}])' -f $j.frzN, $z.t, $z.ms, (@($z.why) -join ','))
      # 시작 시각 = 멈춘 프레임이 끝난 시각 - 1.5초 → 끝난 초(가장 긴 프레임 그래프의 칸)보다 1~2초 앞
      $bH = -1; $ftA = @($j.tl.ftMax); for ($k = 0; $k -lt $ftA.Count; $k++) { if ($ftA[$k] -ge 1400) { $bH = $k } }
      Expect ($bH -ge 2 -and $z.t -in @(($bH - 2), ($bH - 1))) ('멈춘 시각은 끝난 초({0}초)에서 1.5초 거슬러 셈 (실제 {1}초)' -f $bH, $z.t)
    }
    'longfreeze' {
      Expect ($j.fps.freezeN -eq 1 -and (Between $j.fps.freezeMaxMs 5900 6100)) ('줄 없이 6초 건너뛴 멈춤을 찾음 1번 (실제 {0}번, {1}ms)' -f $j.fps.freezeN, $j.fps.freezeMaxMs)
      Expect (Between $j.fps.pauseS 5.9 6.1) ('FPS 계산에서 뺀 공백 6초 (실제 {0})' -f $j.fps.pauseS)
      Expect (Between $j.fps.avg 135 146) ('공백을 뺀 평균 fps (실제 {0})' -f $j.fps.avg)
      Expect (@($j.tl.fps | Where-Object { $_ -eq 0 }).Count -ge 5) '그래프에 멈춘 초는 0fps'
      Expect (HasVerdict $j '1초 넘게 멈춘') '판정: 화면 멈춤'
    }
    'capped' {
      Expect ($j.fps.capFps -eq 117 -and (Between $j.fps.avg 116 118)) ('프레임 시간이 일정 → FPS 제한 117 (실제 {0}, 평균 {1})' -f $j.fps.capFps, $j.fps.avg)
      Expect ($j.bottleneck -match '^프레임 제한 117') ('병목: CPU 가 아니라 프레임 제한 (실제 {0})' -f $j.bottleneck)
      Expect (HasVerdict $j 'FPS가 117에 묶여') '판정: FPS 제한'
    }
    { $_ -in @('lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink') } {
      # 화면이 60Hz 로 나옴(모니터는 144Hz까지): 원인별로 판정 하나씩, 60fps 를 FPS 제한·주사율보다 낮음으로 따로 알리지 않음
      Expect ($j.hz -eq 60) ('게임 중 60Hz (실제 {0}Hz)' -f $j.hz)
      Expect (-not (HasVerdict $j 'FPS가 60에 묶여|60Hz보다 낮음')) '60fps 를 FPS 제한·주사율보다 낮음으로 따로 알리지 않음'
      Expect (@($j.verdicts | Where-Object { $_ -match 'Hz로 나옴|Hz까지만|주사율이' }).Count -eq 1) ('주사율 판정은 하나만 (실제 {0})' -f (@($j.verdicts | Where-Object { $_ -match 'Hz' }) -join ' / '))
      Expect (Between $j.fps.avg 59 61) ('평균 60fps (실제 {0})' -f $j.fps.avg)
      Expect ($j.bottleneck -match '^프레임 제한 60fps') ('병목: 60fps 제한(수직 동기화) (실제 {0})' -f $j.bottleneck)
    }
    'desk60' {
      # 바탕 화면이 60Hz(저장된 바탕 화면 모드를 못 읽어 측정 전 값으로): 창 모드 게임이 따라감 → 바탕 화면 설정을 고치라고
      Expect ($j.hzMax -eq 144 -and $j.hzDesk -eq 60) ('모니터 최고 144Hz · 바탕 화면 60Hz (실제 {0} / {1})' -f $j.hzMax, $j.hzDesk)
      Expect (HasVerdict $j '^바탕 화면 주사율이 60Hz로 되어 있음\(모니터 최고 144Hz\) - 디스플레이 설정 → 고급 디스플레이 → 새로 고침 빈도를 144Hz로') '판정: 바탕 화면 주사율'
      Expect (-not (HasVerdict $j '게임 화면이 60Hz로 나옴|선호하는 재생 빈도')) '게임 옵션·NVIDIA 재생 빈도 안내는 안 함'
      Expect ($j.present.mode -eq 'Composed: Flip') '창 모드(테두리 없는 창)'
      Expect ($x.console -match '게임 화면: 1920x1080 60Hz \(모니터 최고 144Hz\)') '요약: 게임 화면 줄'
    }
    'stretch' {
      # 늘린 1280x960: 그 해상도에서는 모니터가 60Hz까지만(모니터 최고 144Hz, 바탕 화면 1920x1080 144Hz) → GPU 크기 조정(전체 화면) 안내
      Expect ($j.resW -eq 1280 -and $j.resH -eq 960 -and $j.hzMax -eq 60 -and $j.hzMaxAny -eq 144 -and $j.hzDesk -eq 144 -and $j.deskW -eq 1920) ('1280x960 · 이 해상도 최고 60 · 모니터 최고 144 · 바탕 화면 1920 144 (실제 {0}x{1} {2}/{3} 바탕 {4} {5})' -f $j.resW, $j.resH, $j.hzMax, $j.hzMaxAny, $j.deskW, $j.hzDesk)
      Expect (HasVerdict $j '^게임 해상도 1280x960에서는 모니터가 60Hz까지만 나옴\(모니터 최고 144Hz\) - NVIDIA 제어판 → 바탕 화면 크기 및 위치 조정 → 크기 조정 모드: 전체 화면, 크기 조정 수행: GPU') '판정: 늘린 해상도 → GPU 크기 조정'
      Expect ($x.console -match '게임 화면: 1280x960 60Hz \(이 해상도 최고 60Hz · 모니터 최고 144Hz · 바탕 화면 144Hz\)') '요약: 이 해상도 최고·모니터 최고·바탕 화면'
    }
    'qhdlink' {
      # 바탕 화면과 같은 QHD 해상도에서 60Hz까지만(1080p 는 144Hz): 크기 조정이 아니라 케이블·단자 안내
      Expect ($j.resW -eq 2560 -and $j.hzMax -eq 60 -and $j.hzMaxAny -eq 144 -and $j.deskW -eq 2560 -and $j.deskH -eq 1440) ('QHD · 이 해상도 최고 60 · 다른 해상도 144 · 바탕 화면 QHD (실제 {0} {1}/{2} 바탕 {3}x{4})' -f $j.resW, $j.hzMax, $j.hzMaxAny, $j.deskW, $j.deskH)
      Expect (HasVerdict $j '^바탕 화면과 같은 해상도 2560x1440에서 60Hz까지만 나옴\(다른 해상도는 144Hz까지\) - 케이블·단자 한계일 수 있음: DP 케이블') '판정: 케이블·단자'
      Expect (-not (HasVerdict $j '크기 조정')) '크기 조정 안내는 안 함'
    }
    'hzaway' {
      # lowhz 인데 측정 대부분(3~16초) 다른 창이 맨 앞이고 그동안 화면은 바탕 화면 144Hz: 게임 창이 맨 앞일 때 읽은 60Hz 를 써야 함
      Expect ($j.hzMax -eq 144 -and $j.hzDesk -eq 144) ('모니터 최고 144Hz · 바탕 화면 144Hz (실제 {0} / {1})' -f $j.hzMax, $j.hzDesk)
      Expect (HasVerdict $j '^게임 화면이 60Hz로 나옴\(바탕 화면 144Hz, 모니터 최고 144Hz\)') '판정: 게임 창이 맨 앞일 때 읽은 60Hz'
      Expect (Between $j.awayS 13 15) ('게임 창이 뒤에 있던 시간 14초 (실제 {0})' -f $j.awayS)
      # FPS 는 게임 창이 맨 앞이던 때만으로(그래도 60fps): 다른 창 구간이 측정 대부분이라 뺀 시간이 김(실측 FPS 데이터에는 안 넣음 - 웹 앱)
      #  뺀 시간은 프로그램이 쓴 1초마다 기록으로 셈한 값과 같아야 함(기록이 밀리면 구간이 길어짐). 기록이 크게 밀려 다른 창 구간 밖으로 남는 시간이
      #  2초 아래면 전체 프레임으로 계산(그래도 평균 60fps) - 판정은 그때 FPS·사용률이 낮게 기록됐을 수 있다고
      $ee = ExpExS $x $Seconds
      if ($null -ne $j.fps.exS) {
        Expect ((ExOk $j $ee) -and (Between $j.fps.avg 57 63)) ('게임 창이 앞일 때만으로 FPS: 뺀 시간은 1초마다 기록으로 셈한 {2:0.00}초 ±0.15 (실제 뺀 {0}초, 평균 {1})' -f $j.fps.exS, $j.fps.avg, $ee.ex)
        $vx = '^측정 중 \d+초 동안 게임 창이 맨 앞에 없었어요\(Alt\+Tab·다른 창\) - FPS·1% 최저·끊김은 그 시간을 빼고 계산했지만 사용률·온도에는 섞였을 수 있어요'
      } else {
        Expect ($ee.left -lt 2.3 -and $x.log -match '게임 창을 내려 둔 때 뺀 FPS: 남는 게임 프레임이 너무 적어' -and (Between $j.fps.avg 57 63)) ('1초 기록이 크게 밀려 남는 시간이 2초 아래면 전체 프레임으로 (실제 남는 {0:0.0}초, 평균 {1})' -f $ee.left, $j.fps.avg)
        $vx = '^측정 중 \d+초 동안 게임 창이 맨 앞에 없었어요\(Alt\+Tab·다른 창\) - 그동안 FPS·사용률이 낮게 기록됐을 수 있어요'
      }
      # 사용률은 다른 창 구간을 빼면 남는 기록이 4개(5개 아래)라 전체로 - 판정도 사용률은 섞였을 수 있다고
      #  (다른 창 구간 밖 기록은 많아야 4개 - 기록이 밀린 빈 칸은 값이 없어 더 적을 수 있음)
      Expect ($null -eq $j.usageExS -and $x.log -match '게임 창을 내려 둔 때 뺀 사용률: 남는 기록이 너무 적어\(1초마다 기록 [0-4]개' -and (HasVerdict $j $vx)) ('사용률은 남는 기록이 적어 전체로 (실제 {0} / {1})' -f $j.usageExS, ([regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 사용률[^\r\n]*')).Value)
    }
    'lowhz' {
      # 전체 화면 게임이 60Hz로 바꿈(바탕 화면은 144Hz): 게임 옵션·NVIDIA 재생 빈도 안내, 바탕 화면 값(144)이 아니라 게임 중 값
      Expect ($j.hzMax -eq 144 -and $j.hzDesk -eq 144) ('모니터 최고 144Hz · 바탕 화면 144Hz (실제 {0} / {1})' -f $j.hzMax, $j.hzDesk)
      Expect (HasVerdict $j '^게임 화면이 60Hz로 나옴\(바탕 화면 144Hz, 모니터 최고 144Hz\) - 게임 옵션의 화면 주사율') '판정: 게임 화면 60Hz'
      Expect ($x.console -match '게임 화면: 1920x1080 60Hz \(모니터 최고 144Hz · 바탕 화면 144Hz\)') '요약: 게임 화면 줄(바탕 화면 함께)'
      Expect ($j.present.mode -eq 'Hardware: Independent Flip' -and $j.present.vsync -eq $true) '전체 화면(독립 플립)·수직 동기화'
    }
    'bgload' {
      # 함께 돈 프로그램: 백신 검사 CPU 25%, 브라우저 CPU 6%(두 프로세스 합)·화면 30fps, 안티치트 12%(목록엔 있지만 끄라고 안 함),
      # 인스턴트 리플레이 영상 인코더 8%(게임 자신의 1% 는 빠짐). 윈도우(svchost·WmiPrvSE)·이 프로그램(pwsh)·게임은 목록에 없음
      $bgN = @($j.bg | ForEach-Object { $_.name })
      $mm = @($j.bg | Where-Object { $_.name -eq 'MsMpEng' })[0]; $ch = @($j.bg | Where-Object { $_.name -eq 'chrome' })[0]
      $ac = @($j.bg | Where-Object { $_.name -eq 'vgc' })[0]; $nv = @($j.bg | Where-Object { $_.name -eq 'NVIDIA Share' })[0]
      Expect ($mm -and (Between $mm.cpu 22 28) -and $mm.label -eq 'Windows 보안 검사') ('백신 검사 CPU 약 25% (실제 {0})' -f $mm.cpu)
      Expect ($ch -and (Between $ch.cpu 4.5 7.5) -and (Between $ch.fps 28.5 31.5)) ('브라우저: 두 프로세스 CPU 합 약 6%·측정 시간 안의 화면 약 30fps (실제 {0}%, {1}fps)' -f $ch.cpu, $ch.fps)
      Expect ($ac -and $ac.ac -eq $true -and (Between $ac.cpu 10 14)) ('안티치트는 목록에 표시만 (실제 {0}%)' -f $ac.cpu)
      Expect ($nv -and (Between $nv.enc 7 9)) ('영상 인코더 약 8% (실제 {0})' -f $nv.enc)
      Expect (-not ($bgN | Where-Object { $_ -match '^(svchost|WmiPrvSE|pwsh|TslGame|sleep|explorer|dwm)$' })) ('윈도우·이 프로그램·게임·2% 미만은 목록에 없음 (목록 {0})' -f ($bgN -join ', '))
      Expect (HasVerdict $j 'CPU를 많이 씀: MsMpEng\(Windows 보안 검사\) 2\d(\.\d)?% - ') '판정: 백신 검사 CPU만(10% 넘는 것만, 브라우저 6% 는 아님)'
      Expect ($j.bgCpu -eq 'perf') ('프로그램별 CPU 는 성능 카운터로 셈 (실제 {0})' -f $j.bgCpu)
      Expect (-not (HasVerdict $j 'vgc|BlackCipher|GameMon')) '판정에 안티치트 없음'
      # 넥슨 게임 보안·게임가드는 성능 카운터 이름에 .aes·.des 가 남아도 안티치트로 알아봄(이름은 그대로 보여 줌)
      $bc = @($j.bg | Where-Object { $_.name -eq 'BlackCipher64.aes' })[0]; $gg = @($j.bg | Where-Object { $_.name -eq 'GameMon64.des' })[0]
      Expect ($bc -and $bc.ac -eq $true -and $bc.label -eq '넥슨 게임 보안 안티치트' -and $gg -and $gg.ac -eq $true -and $gg.label -eq '게임가드 안티치트') ('.aes·.des 안티치트 (BlackCipher64.aes ac={0} {1} / GameMon64.des ac={2} {3})' -f $bc.ac, $bc.label, $gg.ac, $gg.label)
      Expect (HasVerdict $j '영상 인코더\(녹화·방송\)를 쓰는 프로그램: NVIDIA Share\(NVIDIA 앱 오버레이·녹화\) 8%') '판정: 녹화(영상 인코더)'
      Expect (HasVerdict $j '화면을 계속 그린 프로그램: chrome\(웹 브라우저\) 약 30fps') '판정: 화면을 그린 다른 프로그램'
      Expect ($j.app -eq 'TslGame.exe' -and (Between $j.fps.avg 135 146)) ('게임은 그대로 TslGame (실제 {0}, {1}fps)' -f $j.app, $j.fps.avg)
      Expect ($x.console -match '측정 중 함께 돈 프로그램: MsMpEng\(Windows 보안 검사\) CPU') '요약: 함께 돈 프로그램 줄'
    }
    'procfail' {
      # 성능 카운터가 고장 난 PC: 프로세스 목록(Get-Process)으로 대신 세어 bgload 와 같은 프로그램을 찾고, 그렇게 셌다고 알림
      $bgN = @($j.bg | ForEach-Object { $_.name })
      $mm = @($j.bg | Where-Object { $_.name -eq 'MsMpEng' })[0]; $ch = @($j.bg | Where-Object { $_.name -eq 'chrome' })[0]
      $ac = @($j.bg | Where-Object { $_.name -eq 'vgc' })[0]; $nv = @($j.bg | Where-Object { $_.name -eq 'NVIDIA Share' })[0]
      Expect ($j.bgCpu -eq 'proc') ('프로그램별 CPU 를 프로세스 목록으로 셈 (실제 {0})' -f $j.bgCpu)
      Expect ($mm -and (Between $mm.cpu 22 28) -and $mm.label -eq 'Windows 보안 검사') ('백신 검사 CPU 약 25% (실제 {0})' -f $mm.cpu)
      Expect ($ch -and (Between $ch.cpu 4.5 7.5)) ('브라우저 두 프로세스 합 약 6% (실제 {0})' -f $ch.cpu)
      Expect ($ac -and $ac.ac -eq $true) '안티치트는 목록에 표시만'
      Expect ($nv -and (Between $nv.enc 7 9)) ('영상 인코더 약 8% - 이름은 프로세스 목록에서 (실제 {0})' -f $nv.enc)
      Expect (-not ($bgN | Where-Object { $_ -match '^(svchost|WmiPrvSE|pwsh|TslGame|sleep|explorer)$' })) ('윈도우·이 프로그램·게임은 목록에 없음 (목록 {0})' -f ($bgN -join ', '))
      Expect (HasVerdict $j 'CPU를 많이 씀: MsMpEng\(Windows 보안 검사\) 2\d(\.\d)?% - ') '판정: 백신 검사 CPU'
      Expect ($x.console -match '프로세스 목록으로 셌어요') '요약: 프로세스 목록으로 셌다는 안내'
      # 성능 카운터가 고장 난 PC: 저장 장치 응답 없음, 윈도우 이벤트를 못 읽음(진짜 읽기 함수가 리눅스에서 실패) → 결과 코드에 없음·요약에 못 읽음
      Expect ($null -eq $j.disk -and -not @($j.tl.disk | Where-Object { $null -ne $_ }).Count) '저장 장치 응답 없음(카운터 고장)'
      Expect ($j.PSObject.Properties.Name -notcontains 'ev' -and $j.evErr -eq $true -and $x.console -match '측정 중 윈도우 이벤트: 못 읽음\(이벤트 로그 서비스가 꺼져 있거나 응답 없음\)') ('윈도우 이벤트 못 읽음: 결과 코드에 목록 없음·못 읽었다는 표시(evErr {0})·요약에 못 읽음' -f $j.evErr)
      Expect (-not (HasVerdict $j '윈도우 이벤트')) '이벤트 판정 없음'
      Expect ($x.log -match '윈도우 이벤트: 못 읽음 \(\d+\.\d초\)') '진단 기록: 이벤트 못 읽음(걸린 시간)'
    }
    'nogame' {
      # 그래픽 엔진 성능 카운터·PresentMon·화면 모드 모두 없는 PC: 측정 내내 맨 앞이던 창의 프로그램(sleep)을 게임으로 봄
      #  → 게임 자신(성능 카운터 이름 TslGame, CPU 60%)을 함께 돈 프로그램·CPU 판정에 넣지 않음
      Expect ($j.app -eq 'sleep.exe') ('맨 앞 창으로 찾은 게임 (실제 {0})' -f $j.app)
      Expect (-not @($j.bg | Where-Object { $_.name -match '^(TslGame|sleep)$' }).Count) ('게임 자신은 함께 돈 프로그램이 아님 (목록 {0})' -f ((@($j.bg) | ForEach-Object { '{0} {1}%' -f $_.name, $_.cpu }) -join ', '))
      Expect (-not (HasVerdict $j 'CPU를 많이 씀')) 'CPU 판정 없음'
      Expect ($j.pmNote -match '내려받지') ('FPS 못 잰 이유 (실제 {0})' -f $j.pmNote)
      Expect ($j.hz -eq 144 -and $null -eq $j.hzMax -and $null -eq $j.hzDesk) ('화면 모드를 못 읽으면 그래픽 정보의 주사율만 (실제 {0}Hz / {1})' -f $j.hz, $j.hzMax)
      Expect ($x.console -notmatch '게임 화면:') '요약에 게임 화면 줄 없음'
    }
    'untilstop' {
      # 멈출 때까지: 28초째에 Enter, 그 전 4초(25~28초)는 끝내려고 이 창으로 나와 있음 → 그만큼 빼고 계산(게임 창이 뒤에 있던 시간 0)
      Expect ($j.until -eq $true -and (Between $j.trimS 3 6) -and (Between ($j.durationS + $j.trimS) 27 31)) ('끝낸 순간까지 재고 마지막에 나와 있던 4초는 뺌 (실제 {0}초 + 뺀 {1}초)' -f $j.durationS, $j.trimS)
      Expect ($j.awayS -eq 0 -and -not (HasVerdict $j 'Alt\+Tab')) ('뺀 뒤에는 게임 창이 계속 맨 앞 (awayS {0})' -f $j.awayS)
      Expect ($j.tlStep -eq [math]::Ceiling($j.durationS / 10)) ('시간별 그래프를 10칸 이하로 묶음 (tlStep {0})' -f $j.tlStep)
      Expect (@($j.tl.temp).Count -eq $tlN -and @($j.tl.gw).Count -eq $tlN -and @($j.tl.clk).Count -eq $tlN) ('nvidia-smi·핑·클럭 그래프도 같은 칸 수 {0} (실제 {1}·{2}·{3})' -f $tlN, @($j.tl.temp).Count, @($j.tl.gw).Count, @($j.tl.clk).Count)
      # 진단 기록의 1초마다 줄('앞' = 맨 앞 창). 1초 기록이 1.5초 넘게 밀린 초는 빈 칸(줄 없음, CPU 없음)이라 그 수($gapN)만큼 느슨하게 봄
      $fgL = @([regex]::Matches([string]$x.log, '(?m)^\[[^\]]+\]\s+\d+\.\d초 CPU .* 앞 (\S+) FPS') | ForEach-Object { $_.Groups[1].Value })
      $gapN = $j.durationS + $j.trimS - $fgL.Count
      # CPU 는 1초마다 40·50·60% → 3초씩 묶은 칸은 평균 50%(남는 마지막 칸은 40 또는 45), 바쁜 코어 92% 는 그대로. 빈 칸이 있으면 순서가 밀려 40~60%
      $cpuB = @($j.tl.cpu); $fullB = [int][math]::Floor($j.durationS / [math]::Max(1, $j.tlStep))
      #  값이 있는 칸 수도 봄(모두 빈 칸이면 평균 검사가 그냥 통과하지 않게) - 밀린 빈 칸 수만큼만 모자랄 수 있음
      $cpuOk = $(if ($gapN -eq 0) { -not @($cpuB[0..($fullB - 1)] | Where-Object { $_ -ne 50 }).Count -and ($cpuB.Count -eq $fullB -or $cpuB[-1] -in @(40, 45)) } else { @($cpuB | Where-Object { $null -ne $_ }).Count -ge ($fullB - $gapN) -and -not @($cpuB | Where-Object { $null -ne $_ -and ($_ -lt 40 -or $_ -gt 60) }).Count })
      $coreOk = @($j.tl.core | Where-Object { $_ -eq 92 }).Count -ge ($fullB - $gapN) -and -not @($j.tl.core | Where-Object { $null -ne $_ -and $_ -ne 92 }).Count
      Expect ($j.tlStep -eq 3 -and $fullB -ge 1 -and $cpuOk -and $coreOk) ('묶은 칸은 평균(CPU 40·50·60% → 50%, 바쁜 코어 92%){1} (실제 CPU {0} · 코어 {2})' -f ($cpuB -join ','), $(if ($gapN) { ' - 밀린 빈 칸 {0}개라 40~60%' -f $gapN } else { '' }), (@($j.tl.core) -join ','))
      # 뺀 시간 = 끝낼 때 게임 창이 맨 앞이 아니던 마지막 기록 수(빈 칸이 끝에 있으면 그것도 뺀 시간에 들어감)
      $tail = 0; for ($k = $fgL.Count - 1; $k -ge 0 -and $fgL[$k] -ne [string]$x.gamePid; $k--) { $tail++ }
      Expect ($tail -ge 3 -and $gapN -ge 0 -and $gapN -le 2 -and $j.trimS -ge $tail -and $j.trimS -le $tail + $gapN) ('뺀 시간 = 끝에 게임 창이 뒤에 있던 {0}초{4} (실제 뺀 {1}초, 기록 {2}줄 = 측정 {3}초 + 뺀 시간)' -f $tail, $j.trimS, $fgL.Count, $j.durationS, $(if ($gapN) { ' + 밀린 빈 칸 {0}개까지' -f $gapN } else { '' }))
      # 마지막 칸은 끝내려고 나간 때(0.3초 멈춤 뒤 20fps)가 들어 낮음(그래프는 전체 프레임 그대로)
      $fpsB = @($j.tl.fps)
      Expect ($fpsB.Count -ge 2 -and -not @($fpsB[0..($fpsB.Count - 2)] | Where-Object { $_ -lt 120 -or $_ -gt 150 }).Count -and (Between $fpsB[-1] 20 150)) ('묶은 FPS 는 그 구간 평균, 끝내려고 나간 마지막 칸만 낮을 수 있음 (실제 {0})' -f ($fpsB -join ','))
      # 마지막 게임 창 기록 뒤 측정 끝까지(끝내려고 나간 때 - 0.3초 멈춤과 그 뒤 백그라운드 20fps)는 FPS·1% 최저·끊김 계산에서 뺌(빼지 않으면 1% 최저 30fps대·끊김 10번 안팎).
      #  끝내려고 나온 마지막 몇 초를 뺀 것과 같은 일이라 게임 창을 내려 둔 때로 뺀 시간(fps.exS)·'넉넉히' 줄은 없음
      Expect ($j.fps.low1 -ge 120 -and $j.fps.low01 -ge 100 -and $j.fps.maxms -le 15 -and $j.fps.stutters -eq 0 -and $null -eq $j.fps.exS) ('끝내려고 나간 때(0.3초 멈춤·20fps)는 뺌 (실제 1% 최저 {0}, 0.1% 최저 {1}, 최대 {2}ms, 끊김 {3}번, 뺀 시간 {4})' -f $j.fps.low1, $j.fps.low01, $j.fps.maxms, $j.fps.stutters, $j.fps.exS)
      $ok = $x.log -match ('끝내려고 게임에서 나온 때 뺀 FPS: 마지막 게임 창 기록 [\d.]+초 뒤 · 끝내려고 나간 때 멈춤 1개 · 뺀 프레임 (\d+)개\([\d.]+초\) → 평균 [\d.]+fps · 1% 최저 [\d.]+fps · 끊긴 시간 [\d.]+% \(전체 프레임으로는 [\d.]+fps · ([\d.]+)fps · [\d.]+%\) · 계산 {0}\r?\n' -f $calcX)
      Expect ($ok -and [int]$matches[1] -ge 15 -and [double]$matches[2] -lt 100) ('진단 기록: 끝내려고 나온 때 뺀 FPS 줄(전체 프레임으로는 1% 최저가 낮음) (실제 {0})' -f ([regex]::Match([string]$x.log, '끝내려고 게임에서 나온 때 뺀 FPS[^\r\n]*')).Value)
      Expect ($x.console -notmatch '넉넉히' -and $x.log -notmatch '게임 창을 내려 둔 때 뺀 FPS') '끝내려고 나온 때는 게임 창을 내려 둔 때로 안 셈(넉넉히 줄 없음)'
      # 프레임 시간 중 작업 비율도 남긴 프레임으로: 가짜 PresentMon 의 보통 프레임은 CPU 60%·그래픽 95% 그대로라 기록 시각과 상관없이 딱 그 값
      #  (끝 구간의 프레임 - 멈춤·20fps, CPU 95%·그래픽 13% 안팎 - 이 섞이면 어긋남)
      Expect ((Between $j.cpuBusyPct 59.9 60.1) -and (Between $j.gpuBusyPct 94.9 95.1)) ('프레임 시간 중 작업 비율도 남긴 프레임으로: CPU 60%·그래픽 95% (실제 CPU {0}%, 그래픽 {1}%)' -f $j.cpuBusyPct, $j.gpuBusyPct)
      Expect ($pmc[0].args -match '-timed 3632 ') ('PresentMon 은 최대 60분(+대기)으로 켜 두고 끝낼 때 세션을 멈춤 (실제 {0})' -f $pmc[0].args)
      Expect (Between $j.fps.avg 135 146) ('평균 fps (실제 {0})' -f $j.fps.avg)
      Expect ($x.console -match '경과\s+0:2\d\(Enter로 끝\)') '측정 중 경과 시간 표시'
      Expect ($x.console -match ('측정 시간: {0}초 \(멈출 때까지\)' -f $j.durationS)) '요약: 측정 시간 줄'
      # 끝내려고 나가기 직전(게임 창이 맨 앞이던 마지막 기록 0.15초 뒤) 0.3초 멈춤: 멈춘 동안 기록이 없고 마지막 게임 창 기록 뒤에 끝남 → 끝내려고 나간 때(Alt+Tab)
      $z = @($j.frz)[0]
      Expect ($j.frzN -eq 1 -and $j.frzAwN -eq 1 -and @($j.frz).Count -eq 1 -and (Between $z.ms 280 320) -and (@($z.why) -join ',') -eq 'away') ('끝내려고 나가기 직전 0.3초 멈춤은 Alt+Tab (실제 {0}번·Alt+Tab {1}번, {2}초 {3}ms [{4}])' -f $j.frzN, $j.frzAwN, $z.t, $z.ms, (@($z.why) -join ','))
      Expect ($x.log -match '멈춤 0:\d\d 3\d\dms \([\d.]+~[\d.]+초\) · 직전 기록 게임 창 · 멈춘 동안 기록 0개\(다른 창 0개\) → Alt\+Tab\(끝내려고 나간 때\)\r?\n') ('진단 기록: 끝내려고 나간 때의 멈춤 (실제 {0})' -f ([regex]::Match([string]$x.log, '멈춤 0:\d\d[^\r\n]*')).Value)
      Expect ($x.console -match '멈춤 기록 - 0\.2초 넘게 멈춘 때 1번 \(게임 창을 내려 둔 때 1번 포함\):') '요약: 멈춤 기록(끝내려고 나간 때)'
      Expect ($x.console -match ('끝내려고 게임에서 나온 마지막 {0}초는 빼고 계산했어요' -f $j.trimS)) '요약: 뺀 시간 줄'
    }
    'untilquick' {
      # 멈출 때까지: 게임 창이 맨 앞인 채로 28번째 기록 뒤 곧바로 Enter(끝에 다른 창 기록이 없어 잘라 낼 것이 없음). 가짜 PresentMon 은 마지막 게임 창 기록
      #  0.15초 뒤부터 멈춤 없이 백그라운드 20fps(끝내려고 나간 때) → 잘라 낸 기록이 없어도 마지막 게임 창 기록 뒤 측정 끝까지(1초 안쪽)의 프레임은 빼야 함
      #  (빼지 않으면 1% 최저 40fps 안팎). 1초 기록이 1.5초 넘게 밀려 끝에 빈 칸이 생기면 그 빈 칸만 잘림
      $fgL = @([regex]::Matches([string]$x.log, '(?m)^\[[^\]]+\]\s+\d+\.\d초 CPU .* 앞 (\S+) FPS') | ForEach-Object { $_.Groups[1].Value })
      $gapN = $j.durationS + [int]$j.trimS - $fgL.Count
      Expect ($j.until -eq $true -and (Between $j.durationS 26 31) -and $fgL.Count -ge 26 -and -not @($fgL | Where-Object { $_ -ne [string]$x.gamePid }).Count -and $gapN -ge 0 -and $gapN -le 2 -and $(if ($gapN -eq 0) { $null -eq $j.trimS } else { [int]$j.trimS -le $gapN })) ('끝에 다른 창 기록이 없어 잘라 낸 것 없음{3} (실제 측정 {0}초 · 뺀 {1}초 · 기록 {2}줄 모두 게임 창)' -f $j.durationS, $j.trimS, $fgL.Count, $(if ($gapN) { ' - 밀린 빈 칸 {0}개까지' -f $gapN } else { '' }))
      Expect ($j.fps.low1 -ge 120 -and $j.fps.low01 -ge 100 -and $j.fps.maxms -le 15 -and $j.fps.stutters -eq 0 -and $null -eq $j.fps.exS -and (Between $j.fps.avg 135 146)) ('마지막 게임 창 기록 뒤(20fps)는 뺌 (실제 평균 {5}, 1% 최저 {0}, 0.1% 최저 {1}, 최대 {2}ms, 끊김 {3}번, 뺀 시간 {4})' -f $j.fps.low1, $j.fps.low01, $j.fps.maxms, $j.fps.stutters, $j.fps.exS, $j.fps.avg)
      $tm = [regex]::Match([string]$x.log, ('끝내려고 게임에서 나온 때 뺀 FPS: 마지막 게임 창 기록 [\d.]+초 뒤 · 끝내려고 나간 때 멈춤 0개 · 뺀 프레임 (\d+)개\([\d.]+초\) → 평균 [\d.]+fps · 1% 최저 [\d.]+fps · 끊긴 시간 [\d.]+% \(전체 프레임으로는 [\d.]+fps · ([\d.]+)fps · [\d.]+%\) · 계산 {0}\r?\n' -f $calcX))
      #  전체 프레임 1% 최저가 낮은지는 끝 구간이 0.5초 이상일 때만(20fps 는 마지막 게임 창 기록 0.15초 뒤부터라 끝 구간이 짧으면 20fps 프레임이 0~2개뿐)
      $roomy = (TailNeeded $x $j) -and ([double]$j.durationS - (LastGameT $x)) -ge 0.5
      if (TailNeeded $x $j) { Expect ($tm.Success -and [int]$tm.Groups[1].Value -ge 10 -and (-not $roomy -or [double]$tm.Groups[2].Value -lt 100)) ('진단 기록: 끝 구간 뺀 FPS 줄(멈춤 0개, 끝 구간이 0.5초 이상이면 전체 프레임으로는 1% 최저가 낮음) (실제 {0})' -f ([regex]::Match([string]$x.log, '끝내려고 게임에서 나온 때 뺀 FPS[^\r\n]*')).Value) }
      else { Expect ($x.log -notmatch '끝내려고 게임에서 나온 때 뺀 FPS') '진단 기록: 마지막 게임 창 기록이 측정 끝 뒤라 끝 구간 없음' }
      Expect ($j.frzN -eq 0 -and $j.awayS -eq 0 -and $x.console -notmatch '넉넉히' -and $x.log -notmatch '게임 창을 내려 둔 때 뺀 FPS' -and ($gapN -gt 0 -or $x.console -notmatch '끝내려고 게임에서 나온 마지막')) ('멈춤·다른 창 없음, 넉넉히·뺀 시간 줄 없음 (멈춤 {0}번, awayS {1})' -f $j.frzN, $j.awayS)
      # 프레임 시간 중 작업 비율도 남긴 프레임으로: 가짜 PresentMon 의 보통 프레임은 CPU 60%·그래픽 95% 그대로라 기록 시각과 상관없이 딱 그 값
      #  (끝 구간의 프레임 - 멈춤·20fps, CPU 95%·그래픽 13% 안팎 - 이 섞이면 어긋남)
      Expect ((Between $j.cpuBusyPct 59.9 60.1) -and (Between $j.gpuBusyPct 94.9 95.1)) ('프레임 시간 중 작업 비율도 남긴 프레임으로: CPU 60%·그래픽 95% (실제 CPU {0}%, 그래픽 {1}%)' -f $j.cpuBusyPct, $j.gpuBusyPct)
    }
    'gameexit' {
      # 멈출 때까지 측정 중 게임이 먼저 꺼짐(21번째 기록 뒤 - 런처 창이 맨 앞, 26번째 초에 Enter): 측정 중에 적어 둔 이름으로 꺼진 게임을 찾고
      #  (런처 - 그래픽 30%·4fps - 를 게임으로 잡지 않음) 게임 창이 마지막으로 맨 앞이던 때까지만 계산(런처를 보던 마지막 5초는 뺌)
      Expect ($j.until -eq $true -and (Between $j.trimS 4 6)) ('게임이 꺼진 뒤 런처를 보던 마지막 시간은 뺌 (실제 측정 {0}초 + 뺀 {1}초)' -f $j.durationS, $j.trimS)
      Expect (Between $j.fps.avg 135 146) ('게임이 켜져 있던 동안의 평균 fps (실제 {0})' -f $j.fps.avg)
      Expect ($x.log -match ('· 프로세스 번호 {0} · ' -f $x.gamePid)) ('꺼진 게임을 측정 중 적어 둔 그래픽 기록으로 찾음(런처 아님, 프로세스 번호 {0}) (실제 {1})' -f $x.gamePid, ([regex]::Match([string]$x.log, '· 프로세스 번호 \d+')).Value)
      Expect ($j.awayS -eq 0 -and -not (HasVerdict $j 'Alt\+Tab|GameLauncher')) ('뺀 뒤에는 게임 창이 계속 맨 앞·런처 판정 없음 (awayS {0})' -f $j.awayS)
      # 끝 구간 뺀 FPS 줄은 마지막 게임 창 기록이 측정 끝(2초 안쪽) 앞일 때만(1초 기록이 1초 넘게 밀려 측정 끝 뒤에 찍혔으면 뺄 끝 구간이 없음)
      $needTail = TailNeeded $x $j
      $tailOk = $x.log -match ('끝내려고 게임에서 나온 때 뺀 FPS: 마지막 게임 창 기록 [\d.]+초 뒤 · 끝내려고 나간 때 멈춤 0개 · 뺀 프레임 \d+개\([\d.]+초\) → [^\r\n]* · 계산 {0}\r?\n' -f $calcX)
      Expect ($(if ($needTail) { $tailOk } else { $x.log -notmatch '끝내려고 게임에서 나온 때 뺀 FPS' }) -and $null -eq $j.fps.exS -and $x.console -notmatch '넉넉히') ('진단 기록: 끝 구간 뺀 FPS 줄{1}, 뺀 시간 없음 (실제 {0})' -f ([regex]::Match([string]$x.log, '끝내려고 게임에서 나온 때 뺀 FPS[^\r\n]*')).Value, $(if ($needTail) { '' } else { ' 없음(마지막 게임 창 기록이 측정 끝 뒤)' }))
      Expect ($x.console -match ('끝내려고 게임에서 나온 마지막 {0}초는 빼고 계산했어요' -f $j.trimS)) '요약: 뺀 시간 줄'
      # 런처 창이 1초 기록 사이(마지막 게임 창 기록과 첫 런처 기록의 가운데)에 먼저 맨 앞에 옴 - 맨 앞 창 감시만 봄: 끝내려고 나간 끝 구간이라 알림 창이 아님
      #  (fgBrief·fgApps.b 0, 알림 창 판정·감시로만 찾은 다른 창(FPS 에서 뺄 구간) 없음). 1초 기록이 밀려 그 순간이 측정 끝 뒤면 감시 구간도 없음
      $la = @(@($j.fgApps) | Where-Object { $_ -and $_.n -eq 'Launcher' })
      $laOk = $(if ($j.fgSw) { $j.fgSw -eq 1 -and @($j.fgApps).Count -eq 1 -and $la.Count -eq 1 -and $la[0].c -eq 1 -and $la[0].b -eq 0 -and $x.log -match '맨 앞 창 감시\(0\.05초마다\): 바뀐 순간 \d+번 · 게임 창이 아닌 때 1번' } else { $null -eq $j.fgApps })
      Expect ($laOk -and $j.fgBrief -eq 0 -and -not (HasVerdict $j '잠깐 게임 창 앞에') -and $x.log -notmatch '맨 앞 창 감시로만 찾은 다른 창 [^\r\n]*Launcher' -and $x.log -notmatch '잠깐 앞에 온 다른 프로그램: Launcher') ('끝에 먼저 앞에 온 런처는 끝 구간(알림 창 아님) (실제 감시 {0}번, 잠깐 {1}번, {2})' -f $j.fgSw, $j.fgBrief, (@($j.fgApps | ForEach-Object { '{0} {1}번 {2}초 먼저 {3}' -f $_.n, $_.c, $_.s, $_.b }) -join ' / '))
    }
    'untilerr' {
      # 멈출 때까지 측정 중 측정 반복 안에서 예기치 않은 오류(22번째 1초 기록 - 가짜 FgPid 가 throw): 그때까지 잰 21초로 결과(측정 시간을 최대 60분으로
      #  두지 않음 - 그러면 결과의 측정 시간·맨 앞 창 감시 구간이 그때까지 늘어남), 오류는 진단 기록에, 콘솔에 알림
      Expect ($j.until -eq $true -and (Between $j.durationS 21 22) -and @($j.tl.fps).Count -eq $j.durationS -and $null -eq $j.tlStep -and @($j.tl.fps).Count -eq 21 -and $null -eq $j.trimS) ('측정 시간은 오류가 난 때까지 잰 1초 기록 수(21초, 밀린 칸을 채우면 22초) (실제 {0}초, 묶은 칸 {1}, FPS 칸 {2}, 뺀 {3})' -f $j.durationS, $j.tlStep, @($j.tl.fps).Count, $j.trimS)
      Expect ($x.log -match '측정 중 오류: sim: 측정 반복 안에서 예기치 않은 오류' -and $x.console -match '측정 중 오류가 나 2[12]초에서 끝났어요 - 그때까지 잰 것으로 결과를 내요\(오류 내용은 진단 기록에\)' -and $x.console -match ('측정 시간: {0}초 \(멈출 때까지, 측정 중 오류로 일찍 끝남 - 그때까지 잰 것으로 냈어요\)' -f [int]$j.durationS) -and $j.mErr -eq $true -and $x.console -notmatch '측정 시간: (60분|1시간)') '진단 기록에 오류·콘솔에 오류 알림·측정 시간 그때까지(60분 아님)'
      Expect ((Between $j.fps.avg 130 150) -and $j.frzN -eq 0 -and $j.awayS -eq 0 -and $j.fgSw -eq 0 -and -not (HasVerdict $j '맨 앞에 없었어요|잠깐 게임 창 앞에')) ('그때까지의 FPS·멈춤 없음·다른 창 없음 (실제 평균 {0}, 멈춤 {1}번, awayS {2}, 감시 {3}번)' -f $j.fps.avg, $j.frzN, $j.awayS, $j.fgSw)
    }
    'freezelog' {
      # 멈춤 기록: 4초부터 1.5초(그래픽 드라이버 이벤트·저장 장치 응답 900ms), 11초부터 0.6초(노하드·디스크 이벤트), 17초부터 0.25초(게임 창을 내려 둔 때·CPU 97%·메모리 93%·프로그램 응답 없음)
      #  시작 시각 = 멈춘 프레임이 끝난 시각 - 멈춘 길이 → 가짜 PresentMon 이 멈춤을 낸 초와 딱 맞음
      $fz = @($j.frz); $fzTxt = (($fz | ForEach-Object { '{0}초 {1}ms [{2}] CPU {3} 메모리 {4} 저장 {5}' -f $_.t, $_.ms, (@($_.why) -join ','), $_.cpu, $_.mem, $_.dlat }) -join ' / ')
      Expect ($j.frzN -eq 3 -and $j.frzAwN -eq 1 -and $fz.Count -eq 3) ('멈춤 기록 3번·그중 게임 창을 내려 둔 때 1번 (실제 {0}번·{1}번: {2})' -f $j.frzN, $j.frzAwN, $fzTxt)
      if ($fz.Count -eq 3) {
        $a = $fz[0]; $b = $fz[1]; $c = $fz[2]
        Expect ($a.t -eq 4 -and (Between $a.ms 1450 1560) -and @($a.why)[0] -eq 'drv' -and @($a.why) -contains 'disk' -and -not @(@($a.why) | Where-Object { $_ -in @('iscsi', 'away', 'app', 'cpu', 'mem') }).Count -and $a.dlat -ge 800) ('4초 1.5초: 그래픽 드라이버 이벤트 + 저장 장치 응답 900ms (실제 {0})' -f $fzTxt)
        Expect ($b.t -eq 11 -and (Between $b.ms 550 660) -and @($b.why)[0] -eq 'iscsi' -and @($b.why) -contains 'disk' -and -not @(@($b.why) | Where-Object { $_ -in @('drv', 'away', 'app', 'cpu', 'mem') }).Count -and $b.dlat -lt 50) ('11초 0.6초: 노하드 연결·디스크 이벤트 (실제 {0})' -f $fzTxt)
        Expect ($c.t -eq 17 -and (Between $c.ms 200 310) -and @($c.why)[0] -eq 'away' -and @($c.why) -contains 'app' -and @($c.why) -contains 'mem' -and @($c.why) -contains 'cpu' -and $c.cpu -eq 97 -and $c.mem -eq 93) ('17초 0.25초: 게임 창을 내려 둠·프로그램 응답 없음·메모리·CPU (실제 {0})' -f $fzTxt)
      }
      # 윈도우 이벤트: 관련 없는 것(DCOM)·정보 수준·측정 전·측정 뒤·USB 메모리의 디스크 오류는 빼고 원본·번호별로 묶음. 횟수는 서로 다른 초의 수
      #  (WHEA 3개가 같은 초 → 1번), 처음 시각, 처음으로 읽은 내용 글(노하드: 처음 것은 글을 못 만들어 다음 것의 글), 시간순
      $ev = @($j.ev); $evTxt = (($ev | ForEach-Object { '{0}:{1}/{2} {3}초 {4}번' -f $_.k, $_.src, $_.id, $_.t, $_.n }) -join ' · ')
      Expect ($ev.Count -eq 8 -and @($ev | Where-Object { $_.k -eq 'drv' }).Count -eq 2 -and @($ev | Where-Object { $_.k -in @('iscsi', 'disk', 'whea', 'cpu') }).Count -eq 4 -and @($ev | Where-Object { $_.k -eq 'app' }).Count -eq 2) ('윈도우 이벤트 8묶음(프로그램 응답 없음은 프로그램별 2묶음) (실제 {0})' -f $evTxt)
      # 프로그램 응답 없음: 같은 원본·번호라도 프로그램(첫 값)별로 묶고 이름(exe)을 남김. 앞 프로그램(0.6초)이 글을 읽어도 게임 것(18초)의 글도 읽음
      $apE = @($ev | Where-Object { $_.k -eq 'app' })
      Expect ($apE.Count -eq 2 -and $apE[0].exe -eq 'AdHelper.exe' -and $apE[0].t -eq 0 -and $apE[0].msg -match '^The program AdHelper\.exe ' -and $apE[1].exe -eq 'TslGame.exe' -and $apE[1].t -eq 18 -and $apE[1].msg -match '^The program TslGame\.exe ') ('프로그램 응답 없음은 프로그램별로 묶음·이름·각자 내용 글 (실제 {0})' -f ((@($apE) | ForEach-Object { '{0} {1}초 "{2}"' -f $_.exe, $_.t, $_.msg }) -join ' / '))
      $wh = @($ev | Where-Object { $_.k -eq 'whea' })[0]
      Expect ($wh -and $wh.n -eq 1 -and $wh.t -eq 0 -and $wh.lv -eq 3 -and $wh.msg -eq 'A corrected hardware error has occurred.' -and $wh.src -eq 'Microsoft-Windows-WHEA-Logger' -and $wh.id -eq 17) ('같은 원본·번호는 묶음: WHEA 같은 초 3개 → 1번·처음 시각·첫 줄 내용 (실제 {0}번 {1}초 "{2}")' -f $wh.n, $wh.t, $wh.msg)
      $nv = @($ev | Where-Object { $_.src -eq 'nvlddmkm' })[0]
      Expect ($nv -and $nv.msg -eq '' -and $nv.lv -eq 2 -and $nv.t -eq 4) ('내용을 못 읽은 이벤트도 남김(빈 내용) (실제 "{0}" {1})' -f $nv.msg, $nv.lv)
      $is = @($ev | Where-Object { $_.k -eq 'iscsi' })[0]
      Expect ($is -and $is.n -eq 2 -and $is.t -eq 11 -and $is.lv -eq 2 -and $is.msg -eq 'Target did not respond in time for a SCSI request. The CDB is given in the dump data.') ('노하드: 11초 2개·14초 1개 → 2번, 처음 것의 글을 못 만들면 다음 것의 글 (실제 {0}번 {1}초 "{2}")' -f $is.n, $is.t, $is.msg)
      $dk = @($ev | Where-Object { $_.k -eq 'disk' })[0]; $cp = @($ev | Where-Object { $_.k -eq 'cpu' })[0]
      # USB 메모리의 디스크 오류(9초)는 읽을 때 버림 → 저장 장치 1번 11초, 내용 글도 디스크 1의 것(USB 것이 글 읽기를 써 버리지 않음)
      Expect ($dk -and $dk.n -eq 1 -and $dk.t -eq 11 -and $dk.msg -match '^The IO operation at logical block address 0x1d0 for Disk 1 ' -and $cp -and $cp.n -eq 1 -and $cp.t -eq 1) ('USB 메모리의 디스크 오류는 뺌(저장 장치 1번 11초·디스크 1의 글), CPU 속도 제한 같은 초 8개 → 1번 (실제 저장 {0}번 {1}초 "{3}", CPU {2}번)' -f $dk.n, $dk.t, $cp.n, $dk.msg)
      Expect (-not @($ev | Where-Object { $_.src -match 'DistributedCOM' -or $_.id -eq 51 -or $_.t -lt 0 }).Count -and @($ev | Where-Object { $_.src -eq 'Display' }).Count -eq 1 -and @($ev | Where-Object { $_.src -eq 'Display' })[0].n -eq 1) '관련 없는 것·정보 수준·측정 전·측정 뒤 이벤트는 뺌'
      $ets = @($ev | ForEach-Object { [int]$_.t }); Expect (($ets -join ',') -eq ((@($ets | Sort-Object)) -join ',')) ('시간순 (실제 {0})' -f ($ets -join ','))
      # 종류별 횟수(서로 다른 초): 그래픽 드라이버 2개가 같은 초 → 1번, 노하드 2번. 끝까지 읽음(일부만 읽음 표시 없음)
      Expect ($j.evN.drv -eq 1 -and $j.evN.iscsi -eq 2 -and $j.evN.disk -eq 1 -and $j.evN.whea -eq 1 -and $j.evN.cpu -eq 1 -and $j.evN.app -eq 2 -and @($j.evN.PSObject.Properties).Count -eq 6 -and $j.PSObject.Properties.Name -notcontains 'evErr') ('종류별 횟수 (실제 {0})' -f ((@($j.evN.PSObject.Properties) | ForEach-Object { '{0} {1}' -f $_.Name, $_.Value }) -join ' · '))
      # 판정: 이벤트 종류마다 한 줄, 멈춤과 겹친 저장 장치 응답(게임 창을 내려 둔 때의 CPU 97% 는 안 셈)
      foreach ($pat in @('그래픽 드라이버 오류·응답 중지 1번', '노하드\(iSCSI\) 연결 오류 2번', '저장 장치 오류 1번', '하드웨어 오류 보고\(WHEA\) 1번', 'CPU 속도를 제한함 1번', '프로그램 응답 없음·오류 종료 2번: TslGame\.exe, AdHelper\.exe ', '0\.2초 넘게 멈춘 때 1번이 저장 장치 응답이 느려진 때\(최고 900ms\)와 겹침')) { Expect (HasVerdict $j $pat) ('판정: ' + $pat) }
      Expect (-not (HasVerdict $j 'CPU 사용률 95% 넘은 때와 겹침|메모리 부족을 알림|랜카드')) '판정에 없음: 게임 창을 내려 둔 때의 CPU 겹침·메모리 부족 이벤트·랜카드'
      Expect (HasVerdict $j '^게임 화면이 1초 넘게 멈춘 적 1번\(가장 길게 1\.5초\) - 저장 장치') '판정: 1초 넘는 멈춤(Alt+Tab 아님) - 확인할 것'
      # 저장 장치 응답: 디스크마다(가장 느린 것), 카운터가 32비트로 넘쳐도 맞게(평소 3ms, 3~5초 900ms)
      Expect ($j.disk.latMax -eq 900 -and (Between @($j.tl.disk | Where-Object { $_ -eq 900 }).Count 2 4) -and -not @($j.tl.disk | Where-Object { $null -ne $_ -and $_ -ne 3 -and $_ -ne 900 }).Count) ('저장 장치 응답 3ms·900ms (실제 {0})' -f (@($j.tl.disk) -join ','))
      Expect ($x.console -match '멈춤 기록 - 0\.2초 넘게 멈춘 때 3번 \(게임 창을 내려 둔 때 1번 포함\):' -and $x.console -match '0:04 1\.5초 멈춤 - 그래픽 드라이버 오류, 저장 장치 느림·오류 \(CPU 45% · 메모리 56% · 저장 장치 900ms' -and $x.console -match '0:17 2\d\dms 멈춤 - 게임 창이 뒤에 있었음\(맨 앞: 점검 프로그램 창\), 프로그램 응답 없음') '요약: 멈춤 기록(시작 시각·길이·원인·그때 상태)'
      Expect ($x.console -match '측정 중 윈도우 이벤트\(게임 멈춤 관련 경고·오류\): 그래픽 드라이버 1번 · 노하드 연결 2번 · 저장 장치 1번 · 하드웨어\(WHEA\) 1번 · 프로그램 응답 없음·오류 2번 · CPU 속도 제한 1번\r?\n') '요약: 윈도우 이벤트 종류별 횟수(끝까지 읽음)'
      # 읽은 기록: 21개 중 USB 메모리의 것은 읽을 때 버림 → 20개
      Expect ($x.log -match '윈도우 이벤트: 멈춤 관련 경고·오류 8묶음 · 읽은 기록 20개 \(' -and $x.log -match '0\.2초 넘게 멈춘 때 3번\(그중 게임 창을 내려 둔 때 1번\)' -and $x.log -match '저장 900ms') '진단 기록: 이벤트·멈춤·1초마다 저장 장치 응답'
      # 진단 기록의 멈춤마다 줄: 시각·길이·Alt+Tab 근거(직전 기록·멈춘 동안 기록의 맨 앞 창)와 판정
      Expect ($x.log -match '멈춤 0:04 1\.5초 \([\d.]+~[\d.]+초\) · 직전 기록 게임 창 · 멈춘 동안 기록 \d개\(다른 창 0개(, 첫 기록 게임 창)?\) → 게임 멈춤' -and $x.log -match '멈춤 0:17 2\d\dms \([\d.]+~[\d.]+초\) · 직전 기록 다른 창 · [^\r\n]*→ Alt\+Tab · 맨 앞: 점검 프로그램 창\r?\n') '진단 기록: 멈춤마다 근거와 판정(게임 멈춤·Alt+Tab)'
      # 게이트웨이가 핑에 답하지 않음(핑 차단): 응답 없음 판정은 하되 멈춤의 원인(게이트웨이 핑 손실)·그때 상태(핑 손실)로는 안 씀
      Expect ($j.ping.gw.loss -eq 100 -and (HasVerdict $j '^게임 중 게이트웨이 핑 응답 없음') -and -not @($fz | Where-Object { @($_.why) -contains 'net' -or $_.gw -eq -1 }).Count -and $x.console -notmatch '핑 손실') ('핑에 답하지 않는 게이트웨이: 응답 없음 판정만, 멈춤 원인·상태에는 없음 (실제 손실 {0}%: {1})' -f $j.ping.gw.loss, $fzTxt)
    }
    'focus' {
      # 알림 창 셋: 4.6~5.8초 KakaoTalk 은 1초마다 기록도 봄(5초 기록 - 그때 1.2초 멈춤), 나머지 둘은 맨 앞 창 감시만 봄 - 10.3~10.7초 KakaoTalk(0.5초 멈춤),
      #  15.3초 Discord → 15.4초 알림 창을 닫고 바탕 화면(explorer) → 15.6초 게임(1.5초 멈춤). 멈춤 셋 모두 다른 프로그램 창이 잠깐 앞에 온 때(pop - 웹 앱은
      #  흐리게 안 함), 이름은 먼저 앞에 온 프로그램(explorer 아님), 1초 넘는 멈춤은 '문제 아니에요'가 아니라 알림 창 판정을 가리킴. 1초 기록이 본 알림 창 때
      #  (awayPopS)는 '게임 창이 맨 앞에 없었어요' 판정에서 빼고(점검하는 사람이 게임에서 나간 게 아님), 사용률은 그 기록을 빼고 다시 냄
      $ee = ExpExS $x $Seconds
      # 1초 기록 중 알림 창(KakaoTalk 4243)을 본 것: 보통 5초 기록 하나(기록이 0.6초 넘게 밀리면 4초 기록도)
      $kS = @([regex]::Matches([string]$x.log, '(?m)^\[[^\]]+\]\s+\d+\.\d초 CPU .* 앞 4243 FPS')).Count
      Expect ((Between $kS 1 2) -and $j.awayS -eq $kS -and $j.awayPopS -eq $kS -and $null -ne $j.usageExS -and $j.usageExS -ge $kS) ('1초 기록이 본 알림 창: 게임 창이 맨 앞에 없던 초 = 그중 알림 창 때(판정에서 뺌)·사용률은 그 기록을 빼고 (실제 1초 기록 {0}개, awayS {1}, awayPopS {2}, usageExS {3})' -f $kS, $j.awayS, $j.awayPopS, $j.usageExS)
      $zs = @($j.frz | Sort-Object { [int]$_.t }); $z0 = $zs[0]; $z = $zs[1]; $z2 = $zs[2]
      Expect ($j.frzN -eq 3 -and $j.frzAwN -eq 3 -and $zs.Count -eq 3 -and $z0.t -eq 4 -and (Between $z0.ms 1180 1220) -and @($z0.why) -contains 'away' -and $z0.fg -eq 'KakaoTalk' -and $z0.pop -eq 'KakaoTalk' -and $z.t -eq 10 -and (Between $z.ms 480 520) -and @($z.why) -contains 'away' -and $z.fg -eq 'KakaoTalk' -and $z.pop -eq 'KakaoTalk' -and $z2.t -eq 15 -and (Between $z2.ms 1480 1520) -and @($z2.why) -contains 'away' -and $z2.fg -eq 'Discord' -and $z2.pop -eq 'Discord') ('멈춤 3번은 다른 프로그램 창(KakaoTalk 둘·Discord)이 잠깐 앞에 온 때 (실제 {0}번·그중 다른 창 {1}번: {2})' -f $j.frzN, $j.frzAwN, (@($zs | ForEach-Object { '{0}초 {1}ms {2} 맨 앞 {3} 먼저 {4}' -f $_.t, $_.ms, (@($_.why) -join ','), $_.fg, $_.pop }) -join ' / '))
      Expect ($j.fps.freezeN -eq 2 -and $j.frz1N -eq 0 -and $j.frz1Pop -eq 2 -and $null -eq $j.frz1Ms) ('1초 넘는 멈춤 2번은 모두 알림 창 때 (실제 freezeN {0}, frz1N {1}, frz1Pop {2}, frz1Ms {3})' -f $j.fps.freezeN, $j.frz1N, $j.frz1Pop, $j.frz1Ms)
      Expect ($j.fps.stutters -eq 0 -and $j.fps.maxms -le 15 -and $j.fps.low1 -ge 120 -and (ExOk $j $ee) -and (Between $j.fps.exS 4.0 6.0)) ('그 때를 빼고 계산: 끊김 0·최대 15ms 이하·1% 최저 120 이상·뺀 시간은 기록으로 셈한 {2:0.00}초 ±0.15 (실제 끊김 {0}, 최대 {1}ms, 1% 최저 {3}, 뺀 {4}초)' -f $j.fps.stutters, $j.fps.maxms, $ee.ex, $j.fps.low1, $j.fps.exS)
      $fa = @($j.fgApps); $faS = (@($fa | ForEach-Object { '{0} {1}번 {2}초 먼저 {3}' -f $_.n, $_.c, $_.s, $_.b }) -join ' / ')
      Expect ($fa.Count -eq 3 -and $fa[0].n -eq 'KakaoTalk' -and $fa[0].c -eq 2 -and $fa[0].b -eq 2 -and (Between $fa[0].s 1.55 1.65) -and $fa[1].n -eq 'explorer' -and $fa[1].c -eq 1 -and $fa[1].b -eq 0 -and (Between $fa[1].s 0.15 0.25) -and $fa[2].n -eq 'Discord' -and $fa[2].c -eq 1 -and $fa[2].b -eq 1 -and (Between $fa[2].s 0.05 0.15)) ('맨 앞에 온 프로그램 KakaoTalk 2번 1.6초·explorer 0.2초·Discord 0.1초(먼저 앞에 온 것 KakaoTalk 2번·Discord 1번) (실제 {0})' -f $faS)
      Expect ((HasVerdict $j '^측정 중 다른 프로그램 창이 잠깐 게임 창 앞에 왔어요\(KakaoTalk 2번, Discord 1번\) - 알림·팝업 창이 게임 창을 가리면 끊기거나 전체 화면이 풀려요\(FPS·1% 최저·끊김은 그 때를 빼고 계산했어요\)\. 직접 바꾼 게 아니면 그 프로그램의 알림을 끄거나 시작 프로그램에서 빼세요\(안티치트·PC방 관리 프로그램은 빼지 말고 알림 설정만 확인\)$') -and (HasVerdict $j '^게임 화면이 1초 넘게 멈춘 적 2번\(가장 길게 1\.5초\) - 다른 프로그램 창이 잠깐 게임 창 앞에 온 때예요\(아래 판정 참고\)$') -and -not (HasVerdict $j '맨 앞에 없었어요|끊긴 프레임이 전체 시간|1% 최저 .*절반 미만|끊김\(스터터\)|문제 아니에요|Alt\+Tab\) 시간일 수|explorer')) ('판정: 알림 창(먼저 앞에 온 프로그램과 횟수)·1초 넘는 멈춤은 그 판정을 가리킴·게임 창이 맨 앞에 없던 시간 판정 없음 (실제 {0})' -f (@($j.verdicts) -join ' / '))
      Expect ($x.console -match '게임 창 대신 맨 앞에 온 프로그램\(0\.05초마다 확인 · 게임 창이 아닌 때 모두 3번\): KakaoTalk 2번 1\.6초 · explorer\(바탕 화면·작업 표시줄\) 1번 0\.2초 · Discord 1번 0\.1초' -and $x.console -match '게임 창이 뒤에 있던\(Alt\+Tab·다른 프로그램 창\) 때를 앞뒤로 넉넉히 잡아 [\d.]+초는 FPS·1% 최저·끊김 계산에서 뺐어요' -and $x.console -match '멈춤 기록 - 0\.2초 넘게 멈춘 때 3번 \(게임 창이 뒤에 있던 때 3번 포함\):' -and $x.console -match '0:04 1\.2초 멈춤 - 다른 프로그램 창이 잠깐 앞에 옴\(맨 앞: KakaoTalk\)' -and $x.console -match '0:10 \d{3}ms 멈춤 - 다른 프로그램 창이 잠깐 앞에 옴\(맨 앞: KakaoTalk\)' -and $x.console -match '0:15 1\.5초 멈춤 - 다른 프로그램 창이 잠깐 앞에 옴\(맨 앞: Discord\)' -and $x.console -notmatch '게임 창이 뒤에 있었음') '요약: 맨 앞에 온 프로그램(윈도우 셸은 쉬운 이름)·뺀 시간·멈춤 기록(다른 프로그램 창이 잠깐 앞에 옴)'
      # 진단 기록: 감시 요약·구간마다 먼저 앞에 온 프로그램, 감시로만 찾은 다른 창 → 뺄 구간(시각은 첫 1초 기록이 밀린 만큼 늦을 수 있어 숫자를 잡아 비교 -
      #  구간 길이 0.4·0.3초, 뺄 구간 = 앞 0.1초·뒤 0.5초, 시작은 정한 시각부터 0.7초 안. 1초 기록이 본 4.6초 알림 창은 1초 기록의 다른 창 구간으로 빼서
      #  여기에 없음), 멈춤 줄(1초 기록이 본 4초 멈춤은 그냥 Alt+Tab - 기록이 크게 밀리면 감시로), 뺀 FPS
      $fwL = @([regex]::Matches([string]$x.log, '맨 앞 창 감시로만 찾은 다른 창 ([\d.]+)~([\d.]+)초 (\S+) → 뺄 구간 ([\d.]+)~([\d.]+)초') | ForEach-Object { [pscustomobject]@{ a = [double]$_.Groups[1].Value; b = [double]$_.Groups[2].Value; n = $_.Groups[3].Value; lo = [double]$_.Groups[4].Value; hi = [double]$_.Groups[5].Value } })
      $fwOk = $fwL.Count -eq 2
      foreach ($cs in @(@('KakaoTalk', 0.4, 10.3), @('Discord', 0.3, 15.3))) {
        $m = @($fwL | Where-Object { $_.n -eq $cs[0] })
        $fwOk = $fwOk -and $m.Count -eq 1 -and [math]::Abs(($m[0].b - $m[0].a) - $cs[1]) -le 0.015 -and [math]::Abs($m[0].lo - ($m[0].a - 0.1)) -le 0.015 -and [math]::Abs($m[0].hi - ($m[0].b + 0.5)) -le 0.015 -and $m[0].a -ge $cs[2] -and $m[0].a -lt $cs[2] + 0.7
      }
      Expect ($x.log -match '맨 앞 창 감시\(0\.05초마다\): 바뀐 순간 8번 · 게임 창이 아닌 때 3번' -and $x.log -match '초\(1\.20초\) KakaoTalk · 잠깐 앞에 온 다른 프로그램: KakaoTalk' -and $x.log -match '초\(0\.40초\) KakaoTalk · 잠깐 앞에 온 다른 프로그램: KakaoTalk' -and $x.log -match '초\(0\.30초\) Discord → explorer · 잠깐 앞에 온 다른 프로그램: Discord' -and $fwOk -and $x.log -match '멈춤 0:04 1\.2초 [^\r\n]*→ Alt\+Tab(\(맨 앞 창 감시 - 1초 기록은 못 봄\))? · 맨 앞: KakaoTalk · 잠깐 앞에 온 다른 프로그램: KakaoTalk\r?\n' -and $x.log -match '멈춤 0:10 \d{3}ms [^\r\n]*→ Alt\+Tab\(맨 앞 창 감시 - 1초 기록은 못 봄\) · 맨 앞: KakaoTalk · 잠깐 앞에 온 다른 프로그램: KakaoTalk\r?\n' -and $x.log -match '멈춤 0:15 1\.5초 [^\r\n]*→ Alt\+Tab\(맨 앞 창 감시 - 1초 기록은 못 봄\) · 맨 앞: Discord · 잠깐 앞에 온 다른 프로그램: Discord\r?\n' -and $x.log -match ('다른 창 구간 3개\(맨 앞 창 감시로만 찾은 짧은 것 2개\) · Alt\+Tab 멈춤 3개 [^\r\n]* 계산 ' + $calcX)) ('진단 기록: 감시 요약·구간 이름·짧은 다른 창의 뺄 구간·멈춤 줄·뺀 FPS (감시로만 찾은 것: {0})' -f (@($fwL | ForEach-Object { '{0}~{1} {2} → {3}~{4}' -f $_.a, $_.b, $_.n, $_.lo, $_.hi }) -join ' / '))
    }
    'frzmany' {
      # 멈춤이 많음(30초): 0.2초 넘게 멈춘 때 20번(그중 게임 창을 내려 둔 때 4번). 12개만 남길 때 Alt+Tab 이 아닌 멈춤을 9개 이상 먼저(긴 순서),
      #  남는 3자리에 Alt+Tab 멈춤(긴 순서) → 게임 창을 내려 둔 동안의 긴 멈춤(0.42~4초)이 진짜 끊김(0.2~0.3초)을 밀어내지 않음
      $fz = @($j.frz); $fzTxt = (($fz | ForEach-Object { '{0}초 {1}ms [{2}] 저장 {3}' -f $_.t, $_.ms, (@($_.why) -join ','), $_.dlat }) -join ' / ')
      $fzA = @($fz | Where-Object { @($_.why) -contains 'away' }); $fzO = @($fz | Where-Object { @($_.why) -notcontains 'away' })
      Expect ($j.frzN -eq 20 -and $j.frzAwN -eq 4 -and $fz.Count -eq 12) ('멈춤 20번·그중 Alt+Tab 4번·12개만 남김 (실제 {0}번·{1}번·{2}개: {3})' -f $j.frzN, $j.frzAwN, $fz.Count, $fzTxt)
      Expect ((@($fzA | ForEach-Object { [int]$_.ms } | Sort-Object) -join ',') -eq '480,500,4000' -and (@($fzA | ForEach-Object { [int]$_.t } | Sort-Object) -join ',') -eq '5,10,12') ('Alt+Tab 멈춤은 긴 것 3개만(5초 4초·10초 0.5초·12초 0.48초) (실제 {0})' -f ((@($fzA) | ForEach-Object { '{0}초 {1}ms' -f $_.t, $_.ms }) -join ', '))
      Expect ((@($fzO | ForEach-Object { [int]$_.ms } | Sort-Object) -join ',') -eq '245,250,255,260,270,280,290,300,3000') ('Alt+Tab 아닌 멈춤은 긴 순서로 9개 (실제 {0})' -f ((@($fzO) | ForEach-Object { $_.ms }) -join ','))
      $ts = @($fz | ForEach-Object { [int]$_.t }); Expect (($ts -join ',') -eq '5,10,12,15,19,20,21,22,23,24,25,26') ('시작 시각·시간순 (실제 {0})' -f ($ts -join ','))
      # 게임 창을 내려 둔 때를 뺀 다시 계산: Alt+Tab 멈춤 4번만 빠지고 게임 멈춤 16번(다른 창 구간 안에서 끝난 5.4초 0.23초 포함 - keepAt)은 끊김으로 남음,
      #  가장 긴 프레임은 3초 게임 멈춤, 뺀 시간은 1초마다 기록으로 셈한 값(멈춘 동안은 프레임이 없어 빼고, 남긴 멈춤은 안 셈)
      $ee = ExpExS $x 30
      Expect ($j.fps.stutters -eq ($j.frzN - $j.frzAwN) -and $j.fps.maxms -ge 2990 -and (ExOk $j $ee)) ('다시 계산한 FPS: 게임 멈춤은 모두 끊김으로 남음(16번)·가장 긴 3초·뺀 시간은 기록으로 셈한 {3:0.00}초 ±0.15 (실제 끊김 {0}번, 최대 {1}ms, 뺀 {2}초)' -f $j.fps.stutters, $j.fps.maxms, $j.fps.exS, $ee.ex)
      # 15.2초부터 3초 멈춤: 멈춘 뒤 1.6초에 다른 창으로 감 → Alt+Tab 이 아님(멈춤에 대한 반응). 그동안 D: 디스크가 끝난 것 없이 멈춤·그래픽 드라이버·프로그램 응답 없음
      $big = @($fz | Where-Object { $_.ms -eq 3000 })[0]
      # 진단 기록의 근거: 멈추고 처음 잰 기록(16초)은 게임 창, 그 뒤 기록(17초)은 다른 창 → 게임 멈춤(멈춤에 대한 반응은 Alt+Tab 이 아님)
      $okR = $x.log -match '멈춤 0:15 3초 \([\d.]+~[\d.]+초\) · 직전 기록 게임 창 · 멈춘 동안 기록 (\d)개\(다른 창 (\d)개, 첫 기록 게임 창\) → 게임 멈춤\r?\n'
      Expect ($okR -and [int]$matches[2] -ge 1) ('진단 기록: 멈춘 뒤 다른 창으로 간 3초 멈춤은 게임 멈춤 (실제 {0})' -f ([regex]::Match([string]$x.log, '멈춤 0:15[^\r\n]*')).Value)
      Expect ($big -and $big.t -eq 15 -and @($big.why) -notcontains 'away' -and @($big.why) -contains 'drv' -and @($big.why) -contains 'app' -and @($big.why) -contains 'disk' -and (Between $big.dlat 800 1500)) ('3초 멈춤: 15초 시작·Alt+Tab 아님·그래픽 드라이버·프로그램 응답 없음·저장 장치 멈춤 (실제 {0}초 [{1}] 저장 {2}ms)' -f $big.t, (@($big.why) -join ','), $big.dlat)
      # 5.9초에 시작한 4초 멈춤: 직전 기록(5초)은 게임 창이지만 멈추고 처음 잰 기록(6초)이 다른 창 → Alt+Tab 만
      $aw2 = @($fz | Where-Object { $_.ms -eq 4000 })[0]
      Expect ($aw2 -and @($aw2.why).Count -eq 1 -and @($aw2.why)[0] -eq 'away') ('게임 창을 내려 둔 동안의 4초 멈춤은 Alt+Tab 만 (실제 [{0}])' -f (@($aw2.why) -join ','))
      Expect (Between $j.awayS 6 10) ('게임 창이 뒤에 있던 시간 8초 (실제 {0})' -f $j.awayS)
      # CPU 클럭 처음·끝도 게임 창이 맨 앞이던 기록만으로: 다른 창 구간(5~13·16~18초 기록) 12개 안팎을 빼면 30개가 안 돼 비교하지 않음
      #  (전체 30개로는 비교했음 - 그래프는 전체 그대로)
      $clkN = @($j.tl.clk | Where-Object { $_ -gt 0 }).Count
      Expect ($null -ne $j.usageExS -and $j.usageExS -ge 8 -and $null -eq $j.cpu.clockStart -and $null -eq $j.cpu.clockEnd -and $clkN -ge 20 -and @($j.usageExK) -contains 'gu' -and @($j.usageExK) -notcontains 'cclk') ('CPU 클럭 처음·끝은 게임 창이 맨 앞이던 기록만으로(30개 아래라 비교 안 함) (실제 뺀 기록 {0}개, 처음 {1} · 끝 {2}, 그래프 {3}칸, 다시 낸 것 {4})' -f $j.usageExS, $j.cpu.clockStart, $j.cpu.clockEnd, $clkN, (@($j.usageExK) -join ','))
      # 1초 넘는 멈춤 중 Alt+Tab 이 아닌 것(3초)이 있으므로 게임 창이 뒤에 있던 시간이 길어도 Alt+Tab 탓으로 돌리지 않음.
      #  횟수·가장 긴 시간은 게임 창을 내려 둔 때(5초의 4초 멈춤 - 진짜 멈춤 3초보다 김)를 빼고 셈(frz1N·frz1Ms - 웹 앱도 같은 값으로)
      Expect ($j.fps.freezeN -eq 2 -and $j.frz1N -eq 1 -and (Between $j.frz1Ms 2990 3010)) ('1초 넘는 멈춤 2번 중 Alt+Tab 아닌 것 1번·3초 (실제 {0}번 중 {1}번·{2}ms)' -f $j.fps.freezeN, $j.frz1N, $j.frz1Ms)
      Expect (HasVerdict $j '^게임 화면이 1초 넘게 멈춘 적 1번\(가장 길게 3초, 게임 창을 내려 둔 때 1번은 뺌\) - 저장 장치·램 부족·그래픽 드라이버 오류') ('판정: 1초 넘는 멈춤(Alt+Tab 때는 뺌) - 확인할 것 (실제 {0})' -f (@($j.verdicts | Where-Object { $_ -match '1초 넘게' }) -join ' / '))
      Expect (HasVerdict $j '^측정 중 \d+초 동안 게임 창이 맨 앞에 없었어요') '판정: 게임 창이 맨 앞에 없던 시간'
      Expect (HasVerdict $j '^게임 화면이 0\.2초 넘게 멈춘 때 2번이 저장 장치 응답이 느려진 때\(최고 \d+(\.\d)?ms\)와 겹침') ('판정: 멈춤과 겹친 저장 장치 멈춤 2번 (실제 {0})' -f (@($j.verdicts | Where-Object { $_ -match '저장 장치 응답이' }) -join ' / '))
      # 저장 장치: D: 가 멈춘 동안은 그 사이 시간(조회 간격 - 보통 약 1000ms), 기다리는 것이 생긴 첫 조회는 뺌(그때는 C: 0.3ms), USB 메모리(E: 2000ms)·모두 합친 값은 안 씀.
      #  부하로 1초 기록이 늦었다가 따라잡으면 조회 간격이 1초보다 길거나 짧아(예: 1446·549ms) 멈춘 동안의 값은 1~3개·각각 0.1~2초·합 0.9~3.1초(멈춘 3초 중 첫 조회 뒤)로 봄
      $dkv = @($j.tl.disk | Where-Object { $null -ne $_ }); $dkS = @($dkv | Where-Object { $_ -ne 0.3 -and $_ -ne 3 })
      $dkSum = [double](@($dkS | Measure-Object -Sum).Sum)
      Expect ((Between $j.disk.latMax 800 2000) -and (Between $dkS.Count 1 3) -and -not @($dkS | Where-Object { $_ -lt 100 -or $_ -gt 2000 }).Count -and (Between $dkSum 900 3100)) ('저장 장치 응답: 멈춘 D: 조회 간격(보통 약 1000ms)·합 0.9~3.1초, 나머지 3ms(D: 가 쉬던 때 C: 0.3ms) (실제 {0})' -f ($dkv -join ','))
      # 윈도우 이벤트 15묶음 → 12묶음: 종류마다 하나씩 먼저(그래픽 드라이버·프로그램 응답 없음·랜카드 중 오류 수준·CPU 속도 제한), 남는 자리는 중요한 종류부터 이른 것
      $ev = @($j.ev); $evTxt = (($ev | ForEach-Object { '{0}:{1}/{2} {3}초 {4}번' -f $_.k, $_.src, $_.id, $_.t, $_.n }) -join ' · ')
      $nicE = @($ev | Where-Object { $_.k -eq 'nic' })
      Expect ($ev.Count -eq 12 -and $nicE.Count -eq 9 -and @($ev | Where-Object { $_.k -eq 'cpu' }).Count -eq 1 -and @($ev | Where-Object { $_.k -eq 'drv' }).Count -eq 1 -and @($ev | Where-Object { $_.k -eq 'app' }).Count -eq 1) ('12묶음: 랜카드 9·그래픽 드라이버 1·프로그램 1·CPU 속도 제한 1 (실제 {0})' -f $evTxt)
      Expect (@($nicE | Where-Object { $_.src -eq 'ixgbn' -and $_.lv -eq 2 -and $_.t -eq 21 }).Count -eq 1 -and -not @($nicE | Where-Object { $_.t -ge 5 -and $_.src -ne 'ixgbn' }).Count) ('랜카드는 오류 수준(21초)을 먼저, 나머지는 이른 것부터 (실제 {0})' -f ((@($nicE) | ForEach-Object { '{0}/{1} {2}초' -f $_.src, $_.id, $_.t }) -join ', '))
      $ets = @($ev | ForEach-Object { [int]$_.t }); Expect (($ets -join ',') -eq ((@($ets | Sort-Object)) -join ',')) ('시간순 (실제 {0})' -f ($ets -join ','))
      # 종류별 횟수는 12묶음에서 잘린 것까지 서로 다른 초로 셈(랜카드 12가지 → 7번). 응용 프로그램 로그를 끝까지 못 읽음 → 일부만 읽음
      Expect ($j.evN.nic -eq 7 -and $j.evN.drv -eq 1 -and $j.evN.app -eq 1 -and $j.evN.cpu -eq 1 -and @($j.evN.PSObject.Properties).Count -eq 4 -and $j.evErr -eq $true) ('종류별 횟수 랜카드 7·그래픽 드라이버 1·프로그램 1·CPU 1, 일부만 읽음 (실제 {0}, evErr {1})' -f ((@($j.evN.PSObject.Properties) | ForEach-Object { '{0} {1}' -f $_.Name, $_.Value }) -join ' · '), $j.evErr)
      Expect ((HasVerdict $j '^측정 중 랜카드 연결 끊김·재설정 7번') -and (HasVerdict $j '^측정 중 프로그램 응답 없음·오류 종료 1번: TslGame\.exe ') -and (HasVerdict $j '^측정 중 그래픽 드라이버 오류·응답 중지 1번')) '판정: 랜카드 7번·프로그램 응답 없음(이름)·그래픽 드라이버'
      Expect ($x.console -match '측정 중 윈도우 이벤트\(게임 멈춤 관련 경고·오류\): 그래픽 드라이버 1번 · 프로그램 응답 없음·오류 1번 · 랜카드 7번 · CPU 속도 제한 1번 \(일부만 읽음 - 이벤트 로그 서비스가 늦게 답함\)') '요약: 종류별 횟수·일부만 읽음'
      Expect ($x.log -match '윈도우 이벤트: 멈춤 관련 경고·오류 12묶음 · 읽은 기록 15개 · 일부만 읽음 \(1[5-9]\.\d초\)') '진단 기록: 12묶음·일부만 읽음·15초까지만 기다림'
      # 요약: 멈춤 기록 머리(전체·Alt+Tab 횟수)와 Alt+Tab 이 아닌 긴 것 5개(시간순)
      Expect ($x.console -match '멈춤 기록 - 0\.2초 넘게 멈춘 때 20번 \(게임 창을 내려 둔 때 4번 포함\) - 긴 것 5개\(Alt\+Tab 때는 뒤로\):') '요약: 멈춤 기록 머리'
      $cl = @([regex]::Matches($x.console, '(?m)^\s+(\d+:\d\d) (\S+) 멈춤 - ') | ForEach-Object { '{0} {1}' -f $_.Groups[1].Value, $_.Groups[2].Value })
      Expect (($cl -join ', ') -eq '0:15 3초, 0:23 270ms, 0:24 280ms, 0:25 290ms, 0:26 300ms') ('요약: Alt+Tab 이 아닌 긴 것 5개를 시간순으로 (실제 {0})' -f ($cl -join ', '))
    }
    'legacy' {
      # 옛 PresentMon 1.3(결과 파일·PresentMon 시작부터 초 시각·Dropped 열): 측정 시작이 그 시계로 몇 초인지(PresentMon 을 켠 순간 기준)로 맞춤.
      #  마지막 프레임 기준이면 약 1초(-timed 가 측정 시간 + 1초) 어긋남. 끊김 120ms 3번 + 측정 시작부터 6.4초의 1.5초 멈춤
      Expect ((Between $j.fps.avg 124 138) -and $j.fps.stutters -eq 4) ('옛 PresentMon 도 평균·끊김(120ms 3번 + 1.5초 멈춤) (실제 {0}, {1})' -f $j.fps.avg, $j.fps.stutters)
      $sh = $(if ($x.log -match '시각 PresentMon 시작 기준\(측정 시작 (-?\d+\.\d\d)초\)') { [double]$matches[1] } else { $null })
      Expect (Between $sh (-0.3) 0.7) ('시각 기준: PresentMon 을 켠 순간부터 측정 시작까지(마지막 프레임 기준이면 약 1초) (실제 {0})' -f $sh)
      $z = @($j.frz)[0]
      Expect ($j.frzN -eq 1 -and $z.t -eq 6 -and (Between $z.ms 1450 1560)) ('멈춤 기록: 6초에 1.5초 (실제 {0}번, {1}초 {2}ms)' -f $j.frzN, $z.t, $z.ms)
      Expect ($j.present.droppedPct -eq 0 -and $j.present.mode -eq 'Composed: Flip' -and $j.present.modePct -eq 100) ('Dropped 열·표시 방식 (실제 {0}% · {1} {2}%)' -f $j.present.droppedPct, $j.present.mode, $j.present.modePct)
    }
    'pm19' {
      # PresentMon 1.9(한 줄 대시 옵션): 표준 출력(UTF-8·BOM 없음·4KB 버퍼)·QPCTime 열(프레임이 끝난 때) → 측정 시작 기준 시각, 세션은 -terminate_existing 으로 멈춤
      Expect ($x.log -match '시각 QPC\(측정 시작 기준\)') ('시각 기준: QPCTime 열(측정 시작 기준) (실제 {0})' -f ([regex]::Match([string]$x.log, 'PresentMon 결과 파일[^\r\n]*')).Value)
      $z = @($j.frz)[0]
      Expect ($j.frzN -eq 1 -and $z.t -eq 6 -and (Between $z.ms 1450 1560)) ('멈춤 기록: 6초에 1.5초 (실제 {0}번, {1}초 {2}ms)' -f $j.frzN, $z.t, $z.ms)
      Expect ((Between $j.fps.avg 124 138) -and $j.present.droppedPct -eq 0) ('평균·Dropped 열 (실제 {0}fps, {1}%)' -f $j.fps.avg, $j.present.droppedPct)
    }
    'pm20' {
      # PresentMon 2.0: 시각 = 프레임을 시작한 때(CPUStartQPC - 끝난 때로 바꿈), 프레임 시간 = CPUBusy+CPUWait, 화면에 못 나간 프레임은 DisplayedTime 0(5번에 1번)
      Expect ($x.log -match '시각 QPC\(측정 시작 기준\)') ('시각 기준: CPUStartQPC 열(측정 시작 기준) (실제 {0})' -f ([regex]::Match([string]$x.log, 'PresentMon 결과 파일[^\r\n]*')).Value)
      $z = @($j.frz)[0]
      Expect ($j.frzN -eq 1 -and $z.t -eq 6 -and (Between $z.ms 1450 1560)) ('멈춤 기록: 6초에 1.5초 (실제 {0}번, {1}초 {2}ms)' -f $j.frzN, $z.t, $z.ms)
      Expect ((Between $j.fps.avg 128 140) -and (Between $j.present.droppedPct 19 21) -and $null -ne $j.present.displayedFps -and (Between ($j.present.displayedFps / $j.fps.avg) 0.78 0.82)) ('DisplayedTime 0 = 화면에 못 나간 프레임 20%·화면에 나간 FPS 는 평균의 80% (실제 평균 {0}, {1}%, 화면 {2}fps)' -f $j.fps.avg, $j.present.droppedPct, $j.present.displayedFps)
    }
    'away' {
      # 2.6~5.6초 게임 창을 내려 둠(Alt+Tab) - 그동안 게임이 화면을 안 그려 2.6초부터 4.9초 멈춤(돌아오고 1.9초 뒤 첫 프레임). 13.6~15.6초에도 내려 둠(멈춤 없음).
      #  멈춘 동안 기록의 처음 것들(3~5초)은 다른 창, 뒤의 것(6·7초)은 게임 창 → 처음 기록으로 Alt+Tab(멈춘 동안 내내 다른 창일 때만 Alt+Tab 으로 보면 게임 멈춤으로 잘못 봄)
      Expect (Between $j.awayS 4 6) ('게임 창이 뒤에 있던 시간 5초 안팎(3초 + 2초) (실제 {0})' -f $j.awayS)
      $z = @($j.frz)[0]
      Expect ($j.fps.freezeN -eq 1 -and (Between $j.fps.freezeMaxMs 4850 4950) -and $j.frzN -eq 1 -and $j.frzAwN -eq 1 -and @($j.frz).Count -eq 1 -and $z.t -eq 2 -and (@($z.why) -join ',') -eq 'away') ('4.9초 멈춤 1번은 Alt+Tab 만 (실제 {0}번 {1}ms, 기록 {2}번·Alt+Tab {3}번, {4}초 [{5}])' -f $j.fps.freezeN, $j.fps.freezeMaxMs, $j.frzN, $j.frzAwN, $z.t, (@($z.why) -join ','))
      Expect ($j.frz1N -eq 0 -and $null -eq $j.frz1Ms) ('1초 넘는 멈춤 중 Alt+Tab 아닌 것 0번 (실제 {0})' -f $j.frz1N)
      # 게임 창을 내려 둔 때를 뺀 FPS: 4.9초 멈춘 프레임(Alt+Tab)과 다른 창 구간 2개(앞뒤 게임 창 기록까지 - 2~6초·13~16초)에 끝난 프레임을 빼서
      #  끊긴 시간·1% 최저·최대 프레임 시간이 멀쩡함(빼지 않으면 끊긴 시간 24%대·1% 최저 한 자리). 뺀 시간 약 8.6초(0.6 + 4.9 + 3.1).
      #  멈춘 횟수·가장 긴 멈춤은 위처럼 전체 프레임 그대로
      # 사용률·전력·클럭 제한·병목도 게임 창이 맨 앞이던 때만으로(가짜 성능 카운터·nvidia-smi 는 내려 둔 동안 CPU 20%·바쁜 코어 35%·그래픽 12%·전력 38W대·
      #  전력 한도 아님): 빼지 않으면 그래픽 평균 70~80%대·병목이 그래픽이 아님. 프레임 시간 중 그래픽 작업 비율도 뺀 평균 프레임 시간으로(빼지 않으면 70%대)
      Expect ($null -ne $j.usageExS -and (Between $j.usageExS 7 12) -and $j.gpu.utilAvg -ge 95 -and $j.cpu.coreAvg -ge 90 -and $j.cpu.avg -ge 44 -and (Between $j.gpu.powerAvg 104 110) -and $j.gpu.powerCapPct -ge 99 -and $j.gpuBusyPct -ge 93 -and $j.bottleneck -eq '그래픽') ('게임 창이 앞일 때만 사용률·전력·병목 (실제 뺀 기록 {0}개, 그래픽 {1}%, 바쁜 코어 {2}%, CPU {3}%, 전력 {4}W, 전력 한도 {5}%, 그래픽 작업 {6}%, 병목 {7})' -f $j.usageExS, $j.gpu.utilAvg, $j.cpu.coreAvg, $j.cpu.avg, $j.gpu.powerAvg, $j.gpu.powerCapPct, $j.gpuBusyPct, $j.bottleneck)
      # nvidia-smi 줄은 진단 기록의 1초마다 줄로 만든 다른 창 구간의 앞뒤 1초까지(줄 번호 = 초) - 그 수와 똑같이 뺐는지
      $um = [regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 사용률: 1초마다 기록 \d+개 중 \d+개 · nvidia-smi (\d+)줄 중 (\d+)줄 뺌 → [^\r\n]*\(전체로는 CPU [\d.]+% · 바쁜 코어 ([\d.]+)% · 그래픽 ([\d.]+)% · 전력 [\d.]+W\)')
      $nvE = $(if ($um.Success) { ExpNvRows $x $j.durationS ([int]$um.Groups[1].Value) } else { -1 })
      Expect ($um.Success -and $nvE -gt 0 -and [int]$um.Groups[2].Value -eq $nvE -and [double]$um.Groups[3].Value -lt 90 -and [double]$um.Groups[4].Value -lt 90) ('진단 기록: 뺀 사용률 줄 - nvidia-smi 는 다른 창 구간 앞뒤 1초까지 {1}줄, 전체로는 바쁜 코어·그래픽이 낮음 (실제 {0})' -f ([regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 사용률[^\r\n]*')).Value, $nvE)
      Expect ($x.console -match 'CPU 평균 [\d.]+% \(가장 바쁜 코어 평균 [\d.]+%\) · 그래픽 평균 [\d.]+% · 메모리 최고 [\d.]+% \(평균은 게임 창이 맨 앞이던 때만\)') '요약: 사용률 평균은 게임 창이 맨 앞이던 때만'
      # 다시 낸 것(usageExK - 웹 앱 안내): 그래픽 사용률·온도·전력·그래픽 클럭 처음·끝·클럭 제한 시간. CPU 클럭 처음·끝은 20초 측정이라 원래 안 냄
      Expect ((@($j.usageExK) -join ',') -eq 'gu,tmp,pw,gclk,rsn' -and $null -ne $j.gpu.clockStart) ('다시 낸 것: 그래픽 사용률·온도·전력·그래픽 클럭 처음·끝·클럭 제한 시간 (실제 {0}, 그래픽 클럭 {1}→{2})' -f (@($j.usageExK) -join ','), $j.gpu.clockStart, $j.gpu.clockEnd)
      #  뺀 시간은 1초마다 기록으로 셈한 값(기록이 밀리면 구간이 달라짐 - 보통 0.6 + 4.9 + 3.1 = 8.6초)
      $ee = ExpExS $x $Seconds
      Expect ((ExOk $j $ee) -and (Between $j.fps.exS 6 14) -and $j.fps.stutterTimePct -le 1 -and $j.fps.low1 -ge 100 -and (Between $j.fps.avg 135 150) -and $j.fps.maxms -lt 100) ('Alt+Tab 때를 뺀 FPS: 뺀 시간은 1초마다 기록으로 셈한 {5:0.00}초 ±0.15·끊긴 시간 1% 이하·1% 최저 100 이상 (실제 뺀 {0}초, 끊긴 {1}%, 1% 최저 {2}, 평균 {3}, 최대 {4}ms)' -f $j.fps.exS, $j.fps.stutterTimePct, $j.fps.low1, $j.fps.avg, $j.fps.maxms, $ee.ex)
      Expect ((HasVerdict $j '^측정 중 \d초 동안 게임 창이 맨 앞에 없었어요\(Alt\+Tab·다른 창\) - FPS·1% 최저·끊김·사용률·전력은 그 시간을 빼고 계산했어요\(그래프에는 그대로 나와요\)') -and -not (HasVerdict $j '끊긴 프레임이 전체 시간|1% 최저 .*절반 미만') -and $x.console -match '게임 창을 내려 둔\(Alt\+Tab\) 때를 앞뒤로 넉넉히 잡아 [\d.]+초는 FPS·1% 최저·끊김 계산에서 뺐어요' -and $x.log -match '게임 창을 내려 둔 때 뺀 FPS: 다른 창 구간 2개 · Alt\+Tab 멈춤 1개') ('판정·요약·진단 기록: 뺀 시간 안내, 끊김·1% 최저 판정 없음 (실제 {0} / {1})' -f (@($j.verdicts | Where-Object { $_ -match '맨 앞에|끊긴|최저' }) -join ' / '), ([regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 FPS[^\r\n]*')).Value)
      Expect ((HasVerdict $j '^게임 화면이 1초 넘게 멈춘 적 1번\(가장 길게 4\.9초\) - 모두 게임 창을 내려 둔\(Alt\+Tab\) 때라 문제 아니에요') -and (HasVerdict $j '^측정 중 \d초 동안 게임 창이 맨 앞에 없었어요')) ('판정: 멈춤은 모두 Alt+Tab 때·게임 창이 맨 앞에 없던 시간 (실제 {0})' -f (@($j.verdicts | Where-Object { $_ -match '멈춘 적|맨 앞에' }) -join ' / '))
      # 진단 기록: 멈춘 동안 기록에 게임 창도 있고(돌아온 뒤 첫 프레임 전) 첫 기록은 다른 창 → Alt+Tab
      $ok = $x.log -match '멈춤 0:02 4\.9초 \([\d.]+~[\d.]+초\) · 직전 기록 (게임 창|없음) · 멈춘 동안 기록 (\d)개\(다른 창 (\d)개, 첫 기록 다른 창\) → Alt\+Tab · 맨 앞: 점검 프로그램 창\r?\n'
      Expect ($ok -and [int]$matches[2] -gt [int]$matches[3] -and [int]$matches[3] -ge 2) ('진단 기록: 멈춘 동안 기록 중 마지막은 게임 창이어도 첫 기록(다른 창)으로 Alt+Tab (실제 {0})' -f $(if ($ok) { $matches[0].Trim() } else { ([regex]::Match([string]$x.log, '멈춤 0:0\d[^\r\n]*')).Value }))
      Expect ($x.console -match '0:02 4\.9초 멈춤 - 게임 창이 뒤에 있었음\(맨 앞: 점검 프로그램 창\)') '요약: 멈춤 기록(Alt+Tab)'
      Expect ($x.log -match ('게임 창을 내려 둔 때 뺀 FPS: 다른 창 구간 2개 · Alt\+Tab 멈춤 1개 · 뺀 프레임 \d+개\([\d.]+초\) → [^\r\n]* · 계산 {0}\r?\n' -f $calcX)) ('진단 기록: 뺀 FPS 계산 방식 {0} (실제 {1})' -f $calcX, ([regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 FPS[^\r\n]*')).Value)
    }
    'awaybg' {
      # 테두리 없는 창 게임: 2.6~8.6초에 다른 창이 맨 앞이고 게임은 그동안 멈추지 않고 20fps(백그라운드 FPS 제한)로 계속 그림.
      #  그 프레임을 FPS·1% 최저·끊김 계산에서 빼야 함(빼지 않으면 평균 107·1% 최저 20fps). 0.2초 넘게 멈춘 프레임은 없음
      Expect (Between $j.awayS 5 7) ('게임 창이 뒤에 있던 시간 6초 (실제 {0})' -f $j.awayS)
      #  뺀 시간은 1초마다 기록으로 셈한 값(보통 2~9초 기록 사이 7.1초)
      $ee = ExpExS $x $Seconds
      Expect ((ExOk $j $ee) -and (Between $j.fps.exS 5 12) -and (Between $j.fps.avg 138 150) -and $j.fps.low1 -ge 100 -and $j.fps.stutterTimePct -le 1 -and $j.fps.maxms -lt 40) ('다른 창 동안의 20fps 프레임은 뺌: 뺀 시간은 1초마다 기록으로 셈한 {5:0.00}초 ±0.15·평균 138 이상·1% 최저 100 이상 (실제 뺀 {0}초, 평균 {1}, 1% 최저 {2}, 끊긴 {3}%, 최대 {4}ms)' -f $j.fps.exS, $j.fps.avg, $j.fps.low1, $j.fps.stutterTimePct, $j.fps.maxms, $ee.ex)
      Expect ($j.frzN -eq 0 -and $j.fps.freezeN -eq 0) ('멈춤 없음 (실제 {0}번)' -f $j.frzN)
      # 프레임 시간 중 CPU 작업 비율: 다른 창 동안의 20fps 프레임은 대기를 게임 안에서 해 CPU 작업이 프레임 시간의 95%(가짜 PresentMon) →
      #  FPS 를 계산한 프레임만으로 내면 보통 프레임의 60%(그 프레임을 섞으면 90%대)
      Expect ((Between $j.cpuBusyPct 55 65) -and $j.gpuBusyPct -ge 93) ('프레임 시간 중 작업 비율은 남긴 프레임으로: CPU 60% 안팎·그래픽 95% 안팎 (실제 CPU {0}%, 그래픽 {1}%)' -f $j.cpuBusyPct, $j.gpuBusyPct)
      # 사용률·전력·클럭 제한·병목도 게임 창이 맨 앞이던 때만으로(가짜 성능 카운터·nvidia-smi 는 내려 둔 동안 CPU 20%·바쁜 코어 35%·그래픽 12%·전력 38W대·
      #  전력 한도 아님): 빼지 않으면 그래픽 평균 70~80%대·병목이 그래픽이 아님. 프레임 시간 중 그래픽 작업 비율도 뺀 평균 프레임 시간으로(빼지 않으면 70%대)
      Expect ($null -ne $j.usageExS -and (Between $j.usageExS 6 10) -and $j.gpu.utilAvg -ge 95 -and $j.cpu.coreAvg -ge 90 -and $j.cpu.avg -ge 44 -and (Between $j.gpu.powerAvg 104 110) -and $j.gpu.powerCapPct -ge 99 -and $j.gpuBusyPct -ge 93 -and $j.bottleneck -eq '그래픽') ('게임 창이 앞일 때만 사용률·전력·병목 (실제 뺀 기록 {0}개, 그래픽 {1}%, 바쁜 코어 {2}%, CPU {3}%, 전력 {4}W, 전력 한도 {5}%, 그래픽 작업 {6}%, 병목 {7})' -f $j.usageExS, $j.gpu.utilAvg, $j.cpu.coreAvg, $j.cpu.avg, $j.gpu.powerAvg, $j.gpu.powerCapPct, $j.gpuBusyPct, $j.bottleneck)
      # nvidia-smi 줄은 진단 기록의 1초마다 줄로 만든 다른 창 구간의 앞뒤 1초까지(줄 번호 = 초) - 그 수와 똑같이 뺐는지
      $um = [regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 사용률: 1초마다 기록 \d+개 중 \d+개 · nvidia-smi (\d+)줄 중 (\d+)줄 뺌 → [^\r\n]*\(전체로는 CPU [\d.]+% · 바쁜 코어 ([\d.]+)% · 그래픽 ([\d.]+)% · 전력 [\d.]+W\)')
      $nvE = $(if ($um.Success) { ExpNvRows $x $j.durationS ([int]$um.Groups[1].Value) } else { -1 })
      Expect ($um.Success -and $nvE -gt 0 -and [int]$um.Groups[2].Value -eq $nvE -and [double]$um.Groups[3].Value -lt 90 -and [double]$um.Groups[4].Value -lt 90) ('진단 기록: 뺀 사용률 줄 - nvidia-smi 는 다른 창 구간 앞뒤 1초까지 {1}줄, 전체로는 바쁜 코어·그래픽이 낮음 (실제 {0})' -f ([regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 사용률[^\r\n]*')).Value, $nvE)
      Expect ($x.console -match 'CPU 평균 [\d.]+% \(가장 바쁜 코어 평균 [\d.]+%\) · 그래픽 평균 [\d.]+% · 메모리 최고 [\d.]+% \(평균은 게임 창이 맨 앞이던 때만\)') '요약: 사용률 평균은 게임 창이 맨 앞이던 때만'
      # 다시 낸 것(usageExK - 웹 앱 안내): 그래픽 사용률·온도·전력·그래픽 클럭 처음·끝·클럭 제한 시간. CPU 클럭 처음·끝은 20초 측정이라 원래 안 냄
      Expect ((@($j.usageExK) -join ',') -eq 'gu,tmp,pw,gclk,rsn' -and $null -ne $j.gpu.clockStart) ('다시 낸 것: 그래픽 사용률·온도·전력·그래픽 클럭 처음·끝·클럭 제한 시간 (실제 {0}, 그래픽 클럭 {1}→{2})' -f (@($j.usageExK) -join ','), $j.gpu.clockStart, $j.gpu.clockEnd)
      Expect ((HasVerdict $j '^측정 중 \d초 동안 게임 창이 맨 앞에 없었어요\(Alt\+Tab·다른 창\) - FPS·1% 최저·끊김·사용률·전력은 그 시간을 빼고 계산했어요\(그래프에는 그대로 나와요\)') -and -not (HasVerdict $j '1% 최저 .*절반 미만|끊긴 프레임이 전체 시간|끊김\(스터터\)')) ('판정: 뺀 시간 안내, 프레임 급락·끊김 판정 없음 (실제 {0})' -f (@($j.verdicts) -join ' / '))
      $ok = $x.log -match ('게임 창을 내려 둔 때 뺀 FPS: 다른 창 구간 1개 · Alt\+Tab 멈춤 0개 · 뺀 프레임 (\d+)개\([\d.]+초\) → [^\r\n]* · 계산 {0}\r?\n' -f $calcX)
      Expect ($ok -and [int]$matches[1] -ge 120) ('진단 기록: 다른 창 구간 1개·뺀 프레임 120개 이상·계산 방식 {1} (실제 {0})' -f ([regex]::Match([string]$x.log, '게임 창을 내려 둔 때 뺀 FPS[^\r\n]*')).Value, $calcX)
      Expect ($x.console -match '게임 창을 내려 둔\(Alt\+Tab\) 때를 앞뒤로 넉넉히 잡아 [\d.]+초는 FPS·1% 최저·끊김 계산에서 뺐어요') '요약: 뺀 시간 줄'
      # 화면에 나간 FPS 도 뺀 평균으로 다시(평균 × 화면에 나간 비율 - 가짜 PresentMon 은 20프레임마다 하나를 못 내보냄: 95%)
      Expect ((Between $j.present.droppedPct 4.5 5.5) -and $null -ne $j.present.displayedFps -and (Between ($j.present.displayedFps / $j.fps.avg) 0.94 0.96)) ('화면에 나간 FPS 는 뺀 평균 × 화면에 나간 비율 (실제 {0} / {1}, 못 나간 {2}%)' -f $j.present.displayedFps, $j.fps.avg, $j.present.droppedPct)
    }
    'noadmin' {
      Expect ($j.admin -eq $false -and $j.pmNote -match '관리자') ('이유: 관리자 권한 (실제 {0})' -f $j.pmNote)
      Expect ($x.console -match 'FPS: 측정 안 됨 - 관리자') '요약: FPS 못 잰 이유'
    }
    'nopm' { Expect ($j.pmNote -match '내려받지') ('이유: 내려받기 실패 (실제 {0})' -f $j.pmNote) }
    'pmfail' { Expect ($j.pmNote -match '실행하지 못함') ('이유: 실행 실패 (실제 {0})' -f $j.pmNote) }
    'pmexit' { Expect ($j.pmNote -match '종료 코드 1') ('이유: 바로 꺼짐 (실제 {0})' -f $j.pmNote) }
    'nonv' {
      Expect ($null -eq $j.gpu.vramTotal -and $null -eq $j.gpu.tempMax) 'nvidia-smi 없음: 그래픽 온도·VRAM 없음'
      Expect ($j.gpu.utilAvg -ge 90) ('그래픽 사용률은 성능 카운터로 (실제 {0})' -f $j.gpu.utilAvg)
    }
  }
}
# 결과 코드 모아 내보내기(smoke 가 웹 앱에 넣어 봄)
if ($CodesOut) {
  $codes = [ordered]@{}
  foreach ($r in $runs) { if (Test-Path $r.out) { $c = (Get-Content -Raw $r.out | ConvertFrom-Json).code; if ($c) { $codes[$r.s] = $c } } }
  [IO.File]::WriteAllText($CodesOut, ($codes | ConvertTo-Json -Compress))
}
# GTSIM_KEEP=1 이면 시나리오별 결과(JSON - 콘솔·진단 기록 포함)와 시나리오마다의 작업 폴더(gtsim_*·pcsim_* - JSON 의 work)를 지우지 않고 남김(실패 원인 볼 때)
if ($env:GTSIM_KEEP) { Write-Output ('모의 실행 결과를 남김: ' + $tmp) } else { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
if ($fail) { Write-Output ('모의 실행 {0}개 실패' -f $fail); exit 1 }
Write-Output '모의 실행 모두 통과'
