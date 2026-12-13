# 실전 게임 테스트 모의 실행 검사(리눅스·맥 pwsh 7 + python3): 시나리오를 동시에 돌리고 결과 코드를 확인해요.
# 사용: pwsh -NoProfile -File tests/sim/check-sim.ps1 [-Seconds 20] [-Only basic,pause]   (실패가 있으면 종료 코드 1)
param([int]$Seconds = 20, [string[]]$Only = @())
$ErrorActionPreference = 'Stop'
if (-not ($IsLinux -or $IsMacOS)) { 'skip 모의 실행(리눅스·맥 pwsh 전용)'; exit 0 }
if (-not (Get-Command python3 -ErrorAction SilentlyContinue)) { 'skip 모의 실행(python3 없음)'; exit 0 }
# -ps: 같은 시나리오를 PowerShell 계산 방식으로(C# 방식과 결과가 똑같아야 함)
$all = @('basic', 'copyvsync', 'pause', 'hitch', 'away', 'noadmin', 'nopm', 'pmfail', 'pmexit', 'nonv', 'basic-ps', 'copyvsync-ps', 'pause-ps')
$scen = @($all | Where-Object { -not $Only.Count -or $Only -contains $_ })
$pw = (Get-Process -Id $PID).Path
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('gtcheck_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$runs = foreach ($s in $scen) {
  $o = Join-Path $tmp ($s + '.json'); $lg = Join-Path $tmp ($s + '.log')
  $psi = New-Object Diagnostics.ProcessStartInfo $pw
  foreach ($a in @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'run-sim.ps1'), '-Scenario', $s, '-Seconds', $Seconds, '-Out', $o)) { $psi.ArgumentList.Add([string]$a) }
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
  Write-Output ('[{0}]' -f $r.s)
  if (-not (Test-Path $r.out)) {
    Expect $false ('결과 없음 (시간 초과 또는 오류) ' + ($r.so.Result + $r.se.Result).Trim().Substring(0, [math]::Min(400, ($r.so.Result + $r.se.Result).Trim().Length)))
    continue
  }
  $x = Get-Content -Raw $r.out | ConvertFrom-Json
  $j = $x.json
  Expect ($x.exit -eq 0) ('종료 코드 0 (실제 {0}, {1}초)' -f $x.exit, $x.secs)
  Expect ($x.resultFile -and $j) '바탕 화면 결과 파일·결과 코드'
  Expect $x.clipSame '클립보드(clip.exe 대체)에 같은 결과 코드'
  if (-not $j) { continue }
  Expect ($j.kind -eq 'game' -and $j.seat -eq 7 -and $j.durationS -eq $Seconds) '종류·좌석·측정 시간'
  Expect (@($j.tl.cpu).Count -eq $Seconds) ('CPU 시간축 {0}칸 (실제 {1})' -f $Seconds, @($j.tl.cpu).Count)
  Expect ($x.console -notmatch 'Exception|오류가 발생|is not recognized') '콘솔에 예외 없음'
  $base = $r.s -replace '-ps$', ''
  $hasFps = $base -in @('basic', 'copyvsync', 'pause', 'hitch', 'away', 'nonv')
  if ($hasFps) {
    Expect ($null -ne $j.fps) 'FPS 측정됨'
    Expect (Between @($j.tl.fps).Count ($Seconds - 2) ($Seconds + 1)) ('FPS 시간축 {0}±2칸 (실제 {1})' -f $Seconds, @($j.tl.fps).Count)
    Expect ($j.app -eq 'TslGame.exe') ('게임 이름 TslGame.exe (실제 {0})' -f $j.app)
    Expect ($j.ping.gsHost -eq '203.0.113.10') '게임 서버 연결 찾음'
    Expect ($x.fast -eq ($base -eq $r.s)) ('계산 방식: {0}' -f $(if ($x.fast) { 'C#' } else { 'PowerShell' }))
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
# C# 방식과 PowerShell 방식의 결과가 똑같은지(프레임에서 나온 값 전부)
foreach ($r in @($runs | Where-Object { $_.s -match '-ps$' })) {
  $b = $r.s -replace '-ps$', ''
  $pa = Join-Path $tmp ($b + '.json'); $pb = $r.out
  if (-not (Test-Path $pa) -or -not (Test-Path $pb)) { continue }
  $ja = (Get-Content -Raw $pa | ConvertFrom-Json).json; $jb = (Get-Content -Raw $pb | ConvertFrom-Json).json
  $pick = { param($j) [ordered]@{ fps = $j.fps; present = $j.present; latency = $j.latency; gpuBusyPct = $j.gpuBusyPct; cpuBusyPct = $j.cpuBusyPct; tlFps = $j.tl.fps; tlFt = $j.tl.ftMax } | ConvertTo-Json -Depth 6 -Compress }
  $sa = & $pick $ja; $sb = & $pick $jb
  Write-Output ('[{0} = {1}]' -f $b, $r.s)
  Expect ($sa -eq $sb) ('C# 계산과 PowerShell 계산 결과가 같음' + $(if ($sa -ne $sb) { ': ' + $sa.Substring(0, [math]::Min(300, $sa.Length)) + ' <> ' + $sb.Substring(0, [math]::Min(300, $sb.Length)) } else { '' }))
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { Write-Output ('모의 실행 {0}개 실패' -f $fail); exit 1 }
Write-Output '모의 실행 모두 통과'
