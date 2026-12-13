# 실전 게임 테스트 모의 실행 검사(리눅스·맥 pwsh 7 + python3): 시나리오를 동시에 돌리고 결과 코드를 확인해요.
# PC 점검 프로그램(pc-check.ps1) 시나리오는 pc- 로 시작해요(run-pccheck.ps1).
# 사용: pwsh -NoProfile -File tests/sim/check-sim.ps1 [-Seconds 20] [-Only basic,pause] [-CodesOut 결과코드.json]   (실패가 있으면 종료 코드 1)
param([int]$Seconds = 20, [string[]]$Only = @(), [string]$CodesOut = '')
$ErrorActionPreference = 'Stop'
if (-not ($IsLinux -or $IsMacOS)) { 'skip 모의 실행(리눅스·맥 pwsh 전용)'; exit 0 }
if (-not (Get-Command python3 -ErrorAction SilentlyContinue)) { 'skip 모의 실행(python3 없음)'; exit 0 }
# -ps: 같은 시나리오를 PowerShell 계산 방식으로(C# 이 안 되는 PC 의 경로. 두 계산이 똑같은지는 check-pmcalc.ps1 이 같은 CSV 로 봄)
# pmcalc: C#·PowerShell 계산 비교(check-pmcalc.ps1)
$all = @('basic', 'copyvsync', 'pause', 'hitch', 'longfreeze', 'capped', 'away', 'legacy', 'lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink', 'bgload', 'procfail', 'nogame', 'noadmin', 'nopm', 'pmfail', 'pmexit', 'nonv', 'dup', 'basic-ps', 'pause-ps', 'longfreeze-ps', 'pmcalc', 'pc-basic', 'pc-good', 'pc-diskless', 'pc-amd', 'pc-laptop')
# -File 로 부르면 'basic,pause' 가 한 문자열로 와서 쉼표로 나눔. 모르는 이름은 알려 줌(조용히 건너뛰지 않게)
$Only = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$bad = @($Only | Where-Object { $all -notcontains $_ }); if ($bad.Count) { Write-Output ('  FAIL 모르는 시나리오: ' + ($bad -join ', ') + ' (가능: ' + ($all -join ', ') + ')'); exit 1 }
$scen = @($all | Where-Object { -not $Only.Count -or $Only -contains $_ })
$pw = (Get-Process -Id $PID).Path
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('gtcheck_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$runs = foreach ($s in $scen) {
  $o = Join-Path $tmp ($s + '.json'); $lg = Join-Path $tmp ($s + '.log')
  $psi = New-Object Diagnostics.ProcessStartInfo $pw
  $runArgs = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'run-sim.ps1'), '-Scenario', $s, '-Seconds', $Seconds, '-Out', $o)
  if ($s -like 'pc-*') { $runArgs = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'run-pccheck.ps1'), '-Scenario', ($s -replace '^pc-', ''), '-Out', $o) }
  if ($s -eq 'pmcalc') { $runArgs = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'check-pmcalc.ps1')) }
  foreach ($a in $runArgs) { $psi.ArgumentList.Add([string]$a) }
  $psi.Environment['POWERSHELL_TELEMETRY_OPTOUT'] = '1'
  $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $p = [Diagnostics.Process]::Start($psi)
  # 출력 버퍼가 차서 멈추지 않게 비동기로 읽어 둠
  [pscustomobject]@{ s = $s; out = $o; log = $lg; p = $p; so = $p.StandardOutput.ReadToEndAsync(); se = $p.StandardError.ReadToEndAsync() }
}
$deadline = [DateTime]::Now.AddSeconds($Seconds + 90)
foreach ($r in $runs) {
  $left = [int]([math]::Max(1, ($deadline - [DateTime]::Now).TotalMilliseconds))
  if (-not $r.p.WaitForExit($left)) { try { $r.p.Kill($true) } catch {} }
}

$fail = 0
function Expect($cond, [string]$msg) {
  if ($cond) { Write-Output ('  ok   ' + $msg) } else { Write-Output ('  FAIL ' + $msg); $script:fail++ }
}
function HasVerdict($j, [string]$pat) { @($j.verdicts | Where-Object { $_ -match $pat }).Count -gt 0 }
function Between($v, $lo, $hi) { $null -ne $v -and [double]$v -ge $lo -and [double]$v -le $hi }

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
    Expect (-not @($x.calls).Count) ('측정 도구를 띄우지 않음 (실제 {0}개)' -f @($x.calls).Count)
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
        foreach ($pat in @('60Hz로 설정됨', '고성능으로', 'XMP', '재부팅 대기', '여유 공간', '드라이버가 오래됨', 'PL1', '포인터 정밀도', 'CPU를 많이 씀: xmrig')) { W1 $pat }
        Expect ($ws.Count -eq 9) ('손볼 곳은 위 9개뿐 (실제 {0}개: {1})' -f $ws.Count, ($ws -join ' / '))
        Expect ($j.ramRatedSrc -eq 'pn') 'XMP 정격은 제품 번호(F4-3200)에서'
        foreach ($pat in @('보안 부팅 켜짐 · TPM 2\.0', '외부 핑 \d+ms', '유선 랜 1000Mbps')) { OkLine $pat }
      }
      'pc-good' {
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
  Expect ($j.kind -eq 'game' -and $j.seat -eq 7 -and $j.durationS -eq $Seconds) '종류·좌석·측정 시간'
  Expect (@($j.tl.cpu).Count -eq $Seconds) ('CPU 시간축 {0}칸 (실제 {1})' -f $Seconds, @($j.tl.cpu).Count)
  Expect ($x.console -notmatch 'Exception|오류가 발생|is not recognized') '콘솔에 예외 없음'
  Expect (-not @($x.procsLeft).Count) ('끝난 뒤 측정 도구가 남지 않음' + $(if (@($x.procsLeft).Count) { ': ' + (@($x.procsLeft) -join ', ') } else { '' }))
  Expect (-not @($x.tmpLeft).Count) ('임시 파일 정리' + $(if (@($x.tmpLeft).Count) { ': ' + (@($x.tmpLeft) -join ', ') } else { '' }))
  # try/catch 로 조용히 넘긴 오류가 없어야 함(새 기능이 실제 PC 에서 몰래 빠지는 것을 잡음)
  Expect (-not @($x.errors).Count) ('숨은 오류 없음' + $(if (@($x.errors).Count) { ': ' + ((@($x.errors) | Select-Object -First 6 | ForEach-Object { '{0}줄 {1}' -f $_.line, $_.msg }) -join ' / ') } else { '' }))
  $base = $r.s -replace '-ps$', ''
  $hasFps = $base -in @('basic', 'copyvsync', 'pause', 'hitch', 'longfreeze', 'capped', 'away', 'legacy', 'lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink', 'bgload', 'procfail', 'nonv')
  # PresentMon 실행 방식: 새 버전은 표준 출력(측정 중에도 읽힘)+QPC 시각, 옛 버전(legacy)은 결과 파일. 둘 다 이 콘솔에서 창 없이(보안 경고 창 없음)
  $pmc = @($x.calls | Where-Object { $_.file -like 'PresentMon*' })
  if ($base -in @('noadmin', 'nopm', 'nogame')) { Expect (-not $pmc.Count) 'PresentMon 실행 안 함' }
  elseif ($base -eq 'pmexit') { Expect ($pmc.Count -eq 1 -and $pmc[0].args -match '-output_file') ('도움말이 안 나오는 PresentMon 은 결과 파일 방식 (실제 {0})' -f $pmc[0].args) }
  elseif ($base -eq 'legacy') { Expect ($pmc.Count -eq 1 -and $pmc[0].args -match '-output_file' -and $pmc[0].args -notmatch 'output_stdout|qpc_time' -and $pmc[0].nnw) ('옛 PresentMon: 결과 파일 방식 (실제 {0})' -f $pmc[0].args) }
  elseif ($base -ne 'pmfail') { Expect ($pmc.Count -eq 1 -and $pmc[0].args -match '^-output_stdout -qpc_time ' -and $pmc[0].args -match '-session_name pcbang_game' -and $pmc[0].nnw -and $pmc[0].out -and $pmc[0].err) ('PresentMon: 표준 출력·QPC 시각·전용 세션·창 없이 (실제 {0})' -f $pmc[0].args) }
  if ($hasFps) {
    Expect ($null -ne $j.fps) 'FPS 측정됨'
    if ($base -eq 'legacy') { Expect (Between @($j.tl.fps).Count ($Seconds - 2) ($Seconds + 1)) ('FPS 시간축 {0}±2칸 (실제 {1})' -f $Seconds, @($j.tl.fps).Count) }
    else { Expect (@($j.tl.fps).Count -eq $Seconds -and @($j.tl.ftMax).Count -eq $Seconds) ('FPS 시간축이 측정 시간과 딱 맞음 {0}칸 (실제 {1})' -f $Seconds, @($j.tl.fps).Count) }
    Expect ($j.app -eq 'TslGame.exe') ('게임 이름 TslGame.exe (실제 {0})' -f $j.app)
    Expect ($j.ping.gsHost -eq '203.0.113.10') '게임 서버 연결 찾음'
    Expect ($j.pmCalc -eq $(if ($base -eq $r.s) { 'cs' } else { 'ps' })) ('계산 방식: {0}' -f $j.pmCalc)
    Expect ($j.pmMode -eq $(if ($base -eq 'legacy') { 'file' } else { 'live' })) ('PresentMon 방식 기록: {0}' -f $j.pmMode)
    if ($base -ne 'legacy') { Expect ($x.console -match '\| FPS\s+[1-9]\d* \|') '측정 중 실시간 FPS 표시' }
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
    'legacy' {
      Expect ((Between $j.fps.avg 135 146) -and $j.fps.stutters -eq 3) ('옛 PresentMon 도 평균·끊김 (실제 {0}, {1})' -f $j.fps.avg, $j.fps.stutters)
    }
    'away' {
      Expect (Between $j.awayS 5 7) ('게임 창이 뒤에 있던 시간 6초 (실제 {0})' -f $j.awayS)
      Expect (HasVerdict $j 'Alt\+Tab') '판정: 게임 창이 맨 앞에 없었음'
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
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { Write-Output ('모의 실행 {0}개 실패' -f $fail); exit 1 }
Write-Output '모의 실행 모두 통과'
