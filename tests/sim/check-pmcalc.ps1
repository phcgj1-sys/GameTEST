# PresentMon 결과 계산 검사(리눅스·맥 pwsh 7 + python3): game-test.ps1 의 C# 계산(PcbPm)과 PowerShell 계산(PmReadPs·PmStatsPs)에
# 똑같은 CSV 를 넣어 값이 전부(프레임 하나하나·집계·통계·그래프) 같은지, 그리고 알려진 상황(끊김·멈춤·숨은 멈춤·FPS 제한)을 맞게 세는지 봐요.
# CSV 는 가짜 PresentMon(fakepm.py)을 기다림 없이(GTSIM_FAST=1) 돌려 만듦: 표준 출력+QPC 시각(2.x 실시간 방식)·파일+초 시각(1.x)·ms 시각·시각 없음,
# 2.0~2.3 열 이름(시각 = 프레임을 시작한 때의 QPC, 프레임 시간 = FrameTime 또는 CPUBusy+CPUWait, 화면에 못 나간 프레임 = DisplayedTime NA 또는 0),
# 1.6~1.10 열 이름(-qpc_time 의 QPCTime 열 = 프레임이 끝난 때, TimeInSeconds 보다 먼저 씀).
# 게임 창을 내려 둔(Alt+Tab) 때를 뺀 통계(StatsEx·PmStatsPs 의 뺄 구간·Alt+Tab 멈춤·남길 게임 멈춤)도 두 계산이 같은지·뺄 것만 빠지는지 봐요.
# 프레임마다 그래픽·CPU 작업 시간(남긴 프레임만으로 작업 비율을 냄)도 두 계산이 같은지·남긴 프레임 것만 더하는지, CPU 클럭 처음·끝(ClkEnds)이 뺀 기록을 건너뛰는지 봐요.
# 게임 창이 맨 앞이던 때만으로 다시 내는 사용률 계산은 프로그램의 그 부분을 그대로 꺼내 돌려 무엇을 다시 냈는지(usageExK)·못 다시 낸 그래픽 클럭을 빼는지 봐요
# 사용: pwsh -NoProfile -File tests/sim/check-pmcalc.ps1   (실패가 있으면 종료 코드 1)
param([string]$Script = '')
$ErrorActionPreference = 'Stop'
if (-not ($IsLinux -or $IsMacOS)) { 'skip 계산 비교(리눅스·맥 pwsh 전용)'; exit 0 }
if (-not (Get-Command python3 -ErrorAction SilentlyContinue)) { 'skip 계산 비교(python3 없음)'; exit 0 }
if (-not $Script) { $Script = Join-Path $PSScriptRoot '../../game-test.ps1' }
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $Script), [ref]$null, [ref]$null)
$asg = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$pmSrc' }, $true)
Add-Type -TypeDefinition $asg.Right.Expression.Value -IgnoreWarnings
$gui = $false
foreach ($fn in @('R1', 'Avg', 'NewAgg', 'PmReadPs', 'PmCorePs', 'PmStatsPs', 'FpsOf', 'ClkEnds', 'Log', 'LogV', 'FgIvOf', 'FgHit', 'FwWin', 'FgMark')) {
  $d = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $fn }, $true)
  if (-not $d) { throw ('function not found: ' + $fn) }
  . ([scriptblock]::Create($d.Extent.Text))
}
$fail = 0
function Expect($cond, [string]$msg) { if ($cond) { Write-Output ('  ok   ' + $msg) } else { Write-Output ('  FAIL ' + $msg); $script:fail++ } }
$inv = [Globalization.CultureInfo]::InvariantCulture
function D($v) { if ($null -eq $v) { return 'null' }; if ($v -is [double]) { return $v.ToString('R', $inv) }; if ($v -is [bool]) { return $v.ToString() }; return [string]$v }
function L($xs) { return ((@($xs) | ForEach-Object { D $_ }) -join ';') }
function M($m) { return ((@($m.Keys) | Sort-Object | ForEach-Object { '{0}={1}' -f $_, $m[$_] }) -join ';') }
function AggS($x) { return ('gb={0} gbn={1} cb={2} cbn={3} modes={4} sync={5}/{6} tear={7}/{8} drop={9}/{10} lat={11} ae={12}/{13}' -f (D $x.gb), $x.gbn, (D $x.cb), $x.cbn, (M $x.modes), $x.sync, $x.syncN, $x.tear, $x.tearN, $x.drop, $x.dispN, (L $x.lat), (D $x.ae), $x.aen) }
function EntryS($e) { return ('ft={0}|ts={1}|gbv={6}|cbv={7}|gapN={2}|nw={3}|a={4}|w={5}' -f (L $e.ft), (L $e.ts), $e.gapN, $e.nw, (AggS $e.a), (AggS $e.w), (L $e.gbv), (L $e.cbv)) }
$stF = @('n', 'w1', 'w01', 'stut', 'smooth', 'rough', 'frz', 'band', 'hid', 'abs', 'useT', 'shift', 'tot', 'med', 'p99', 'max', 's1', 's01', 'stutMs', 'lowMs', 'frzMax', 'gapMs', 'gbS', 'gbN', 'cbS', 'cbN')
# 작업 시간 열이 없는 형식(1.6~1.10)과 비교할 때는 작업 시간 합을 빼고
$stF0 = @($stF | Where-Object { $_ -notin @('gbS', 'gbN', 'cbS', 'cbN') })
function StatS($s, $fl = $stF) { return ((@($fl | ForEach-Object { '{0}={1}' -f $_, (D $s.$_) }) + @('fpsTl=' + (L $s.fpsTl), 'ftMaxTl=' + (L $s.ftMaxTl), 'ftMaxAt=' + (L $s.ftMaxAt))) -join ' ') }
function Diff([string]$a, [string]$b) { $i = 0; $m = [math]::Min($a.Length, $b.Length); while ($i -lt $m -and $a[$i] -eq $b[$i]) { $i++ }; $lo = [math]::Max(0, $i - 60); return ('...{0} <> ...{1}' -f $a.Substring($lo, [math]::Min(140, $a.Length - $lo)), $b.Substring($lo, [math]::Min(140, $b.Length - $lo))) }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('pmcalc_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$fake = Join-Path $PSScriptRoot 'fakepm.py'
function MakeCsv([string]$scen, [string]$mode) {
  $out = Join-Path $tmp ('{0}_{1}.csv' -f $scen, $mode)
  $psi = New-Object Diagnostics.ProcessStartInfo 'python3'
  $psi.ArgumentList.Add($fake)
  $a = @('-timed', '25', '-session_name', ('calc_' + $scen + '_' + $mode))
  if ($mode -eq 'live') { $a = @('-output_stdout', '-qpc_time') + $a; $psi.Environment['GTSIM_STDOUT'] = $out } else { $a = @('-output_file', $out) + $a }
  foreach ($x in $a) { $psi.ArgumentList.Add($x) }
  $psi.Environment['GTSIM_SCEN'] = $scen; $psi.Environment['GTSIM_PID'] = '4242'; $psi.Environment['GTSIM_FAST'] = '1'; $psi.Environment['TMPDIR'] = $tmp
  $psi.UseShellExecute = $false
  $p = [Diagnostics.Process]::Start($psi); if (-not $p.WaitForExit(60000)) { $p.Kill(); throw 'fakepm timeout' }
  return $out
}
# 1.x 처럼 시각 열을 다른 형식으로 바꾼 사본: ms(TimeInMs) 또는 시각 없음.
# v21·v20: 2.1~2.3·2.0 열 이름 - TimeInQPC·MsBetweenPresents 없음(시각은 CPUStartQPC = 그 프레임을 시작한 때),
#  MsBetweenAppStart → FrameTime(2.0 은 FrameTime 도 없어 CPUBusy+CPUWait), MsCPUBusy·MsCPUWait → CPUBusy·CPUWait,
#  MsBetweenDisplayChange → DisplayedTime(화면에 못 나간 프레임: 2.1~2.3 은 NA, 2.0 은 0)
# v19: 1.6~1.10(-qpc_time) 열 - Runtime·Dropped(0/1)·TimeInSeconds(PresentMon 시작부터 초 - 일부러 0.25초 어긋나게)·MsUntilRenderComplete,
#  맨 뒤에 QPCTime(프레임이 끝난 때) → 시각은 QPCTime 으로 읽어야 함(BOM 없는 UTF-8)
function Variant([string]$src, [string]$kind) {
  $lines = [IO.File]::ReadAllLines($src)
  $h = $lines[0].TrimStart([char]0xFEFF).Split(','); $iT = [array]::IndexOf($h, 'TimeInSeconds'); $iC = [array]::IndexOf($h, 'CPUStartTimeInSeconds')
  if ($kind -eq 'v19') {
    $ix = @{}; for ($k = 0; $k -lt $h.Length; $k++) { $ix[$h[$k]] = $k }
    $qf = FirstQpc $src; $outL = New-Object 'System.Collections.Generic.List[string]'
    $outL.Add('Application,ProcessID,SwapChainAddress,Runtime,SyncInterval,PresentFlags,AllowsTearing,PresentMode,Dropped,TimeInSeconds,MsBetweenPresents,MsBetweenDisplayChange,MsInPresentAPI,MsUntilRenderComplete,MsUntilDisplayed,QPCTime')
    for ($n = 1; $n -lt $lines.Length; $n++) {
      $f = $lines[$n].Split(','); $q = [long]$f[$ix['TimeInQPC']]; $dc = $f[$ix['MsBetweenDisplayChange']]; $dr = $(if ($dc -eq 'NA') { '1' } else { '0' })
      $outL.Add((@($f[$ix['Application']], $f[$ix['ProcessID']], $f[$ix['SwapChainAddress']], $f[$ix['PresentRuntime']], $f[$ix['SyncInterval']], $f[$ix['PresentFlags']], $f[$ix['AllowsTearing']], $f[$ix['PresentMode']], $dr,
        (($q - $qf) / 1e9 + 0.25).ToString('0.000000000', $inv), $f[$ix['MsBetweenPresents']], $(if ($dr -eq '1') { '0.000000' } else { $dc }), $f[$ix['MsInPresentAPI']], $f[$ix['MsRenderPresentLatency']], $f[$ix['MsUntilDisplayed']], [string]$q) -join ','))
    }
    $dst = $src -replace '\.csv$', '_v19.csv'; [IO.File]::WriteAllLines($dst, $outL.ToArray()); return $dst
  }
  if ($kind -like 'v2*') {
    $drop = @('TimeInQPC', 'MsBetweenPresents'); if ($kind -eq 'v20') { $drop += 'MsBetweenAppStart' }
    $ren = @{ MsBetweenAppStart = 'FrameTime'; MsCPUBusy = 'CPUBusy'; MsCPUWait = 'CPUWait'; MsBetweenDisplayChange = 'DisplayedTime' }
    $iD = [array]::IndexOf($h, 'MsBetweenDisplayChange')
    $keep = @(for ($k = 0; $k -lt $h.Length; $k++) { if ($drop -notcontains $h[$k]) { $k } })
    $outL = for ($n = 0; $n -lt $lines.Length; $n++) { $f = $lines[$n].TrimStart([char]0xFEFF).Split(','); (@($keep | ForEach-Object { if ($n -eq 0 -and $ren.ContainsKey($f[$_])) { $ren[$f[$_]] } elseif ($n -gt 0 -and $_ -eq $iD -and $kind -eq 'v20' -and $f[$_] -eq 'NA') { '0.000000' } else { $f[$_] } }) -join ',') }
    $dst = $src -replace '\.csv$', ('_' + $kind + '.csv'); [IO.File]::WriteAllLines($dst, [string[]]$outL); return $dst
  }
  $outL = foreach ($ln in $lines) {
    $f = [Collections.Generic.List[string]]$ln.TrimStart([char]0xFEFF).Split(',')
    if ($kind -eq 'ms') { if ($ln -eq $lines[0]) { $f[$iT] = 'TimeInMs' } else { $f[$iT] = ([double]::Parse($f[$iT], $inv) * 1000).ToString('R', $inv) }; $f.RemoveAt($iC) }
    else { $f.RemoveAt([math]::Max($iT, $iC)); $f.RemoveAt([math]::Min($iT, $iC)) }
    $f -join ','
  }
  $dst = $src -replace '\.csv$', ('_' + $kind + '.csv'); [IO.File]::WriteAllLines($dst, [string[]]$outL); return $dst
}
function FirstQpc([string]$path) {
  $sr = New-Object IO.StreamReader($path, [Text.Encoding]::UTF8, $true)
  try { $h = $sr.ReadLine().TrimStart([char]0xFEFF).Split(','); $i = [array]::IndexOf($h, 'TimeInQPC'); $mn = [long]::MaxValue
    while ($null -ne ($ln = $sr.ReadLine())) { $q = [long]$ln.Split(',')[$i]; if ($q -lt $mn) { $mn = $q } }; return $mn } finally { $sr.Close() }
}

$Sec = 20; $Pre = 122.0; $F = 1e9; $statBy = @{}
$cases = New-Object System.Collections.ArrayList
foreach ($sc in @('basic', 'pause', 'hitch', 'longfreeze', 'copyvsync', 'capped')) { $p = MakeCsv $sc 'live'; [void]$cases.Add(@{ name = ($sc + ' (표준 출력·QPC)'); scen = $sc; path = $p; q0 = (FirstQpc $p) + 1500000000 }) }
$fb = MakeCsv 'basic' 'file'
[void]$cases.Add(@{ name = 'basic (파일·초 시각, 옛 PresentMon)'; scen = 'basic'; path = $fb; q0 = [long]0 })
[void]$cases.Add(@{ name = 'basic (ms 시각)'; scen = 'basic'; path = (Variant $fb 'ms'); q0 = [long]0 })
[void]$cases.Add(@{ name = 'basic (시각 열 없음)'; scen = 'basic'; path = (Variant $fb 'none'); q0 = [long]0 })
$fl = MakeCsv 'longfreeze' 'file'
[void]$cases.Add(@{ name = 'longfreeze (파일·초 시각)'; scen = 'longfreeze'; path = $fl; q0 = [long]0 })
# 시계가 맞지 않는 경우(측정 시작 QPC 와 동떨어진 값): 마지막 프레임 기준으로 바뀌어야 함
$pl = ($cases | Where-Object { $_.scen -eq 'basic' })[0].path
[void]$cases.Add(@{ name = 'basic (QPC 시계 어긋남)'; scen = 'basic-skew'; path = $pl; q0 = (FirstQpc $pl) - 900000000000 })
# 2.0~2.3 열(시각 = 프레임을 시작한 때): 끝난 때로 바꿔야 1.5초 멈춤이 8초 칸에서 끝나고 그 앞에 숨은 멈춤이 생기지 않음(표준 출력·QPC 와 같은 결과)
$hl = @($cases | Where-Object { $_.scen -eq 'hitch' })[0].path; $hq = (FirstQpc $hl) + 1500000000
[void]$cases.Add(@{ name = 'hitch (2.1~2.3 열·프레임 시작 QPC)'; scen = 'hitch'; path = (Variant $hl 'v21'); q0 = $hq })
[void]$cases.Add(@{ name = 'hitch (2.0 열·CPU 시간 합·프레임 시작 QPC)'; scen = 'hitch'; path = (Variant $hl 'v20'); q0 = $hq })
# 1.6~1.10(-qpc_time): 시각은 QPCTime 열(TimeInSeconds 는 일부러 어긋나게) → 표준 출력·QPC 와 통계·그래프가 똑같아야 함
[void]$cases.Add(@{ name = 'hitch (1.6~1.10 열·QPCTime, 시각 QPC)'; scen = 'hitch'; path = (Variant $hl 'v19'); q0 = $hq; same = 'hitch (표준 출력·QPC)' })
# 화면에 못 나간 프레임: 2.1~2.3 은 DisplayedTime NA, 2.0 은 0 → 둘 다 셈(4번에 1번)
$cl = @($cases | Where-Object { $_.scen -eq 'copyvsync' })[0].path; $cq = (FirstQpc $cl) + 1500000000
[void]$cases.Add(@{ name = 'copyvsync (2.1~2.3 열·DisplayedTime NA)'; scen = 'copyvsync'; path = (Variant $cl 'v21'); q0 = $cq })
[void]$cases.Add(@{ name = 'copyvsync (2.0 열·DisplayedTime 0)'; scen = 'copyvsync'; path = (Variant $cl 'v20'); q0 = $cq })
# 옛 PresentMon(시각 = PresentMon 시작부터 초): 측정 시작이 그 시계로 몇 초인지(rel0 - PresentMon 을 켠 순간 기준) 알면 그걸로
#  (멈출 때까지는 끝내려고 게임에서 나온 마지막 몇 초를 빼서 마지막 프레임 기준이면 어긋남). 프레임 시각과 맞지 않는 값이면 마지막 프레임 기준
$fh = MakeCsv 'hitch' 'file'
[void]$cases.Add(@{ name = 'hitch (파일·초 시각, 측정 시작 1.5초)'; scen = 'hitch'; path = $fh; q0 = [long]0; rel0 = 1.5 })
[void]$cases.Add(@{ name = 'hitch (파일·초 시각, 측정 시작 값이 안 맞음)'; scen = 'hitch-relskew'; path = $fh; q0 = [long]0; rel0 = 900.0 })

foreach ($c in $cases) {
  Write-Output ('[계산 비교: {0}]' -f $c.name)
  $byC = [PcbPm]::Read($c.path, [long]$c.q0, $F, $Sec); $absC = [PcbPm]::TsAbs
  $rp = PmReadPs $c.path ([long]$c.q0) $F $Sec; $byP = $rp.by
  $kc = @($byC.Keys | Sort-Object); $kp = @($byP.Keys | Sort-Object)
  Expect (($kc -join ',') -eq ($kp -join ',') -and $absC -eq $rp.tsAbs) ('창 목록·시각 기준 같음 ({0}개, 측정 시작 기준 {1})' -f $kc.Count, $absC)
  foreach ($k in $kc) { $sa = EntryS $byC[$k]; $sb = EntryS $byP[$k]; Expect ($sa -eq $sb) ('읽기 같음: {0} ({1}프레임)' -f ($k -split '\|')[0], $byC[$k].ft.Count) + $(if ($sa -ne $sb) { ' ' + (Diff $sa $sb) } else { '' }) }
  $main = @($kc | Where-Object { $_ -like 'TslGame*' })[0]
  if (-not $main) { Expect $false '게임 창 찾음'; continue }
  $eC = $byC[$main]; $eP = $byP[$main]
  $r0 = $(if ($c.ContainsKey('rel0')) { [double]$c.rel0 } else { [double]::NaN })
  $live = $c.name -like '*QPC)*'
  # 점검 프로그램처럼 프레임마다 작업 시간도 넘김(작업 비율 = FPS 를 계산한 프레임의 작업 시간 평균 ÷ 프레임 시간 평균)
  $sC = [PcbPm]::StatsEx($eC.ft.ToArray(), $eC.ts.ToArray(), $absC, $Sec, $Pre, $r0, $null, $null, $null, $null, $eC.gbv.ToArray(), $eC.cbv.ToArray())
  $sP = PmStatsPs $eP.ft.ToArray() $eP.ts.ToArray() $rp.tsAbs $Sec $Pre $r0 $null $null $null $null $eP.gbv.ToArray() $eP.cbv.ToArray()
  $xa = StatS $sC; $xb = StatS $sP
  Expect ($xa -eq $xb) ('통계·그래프 같음 (프레임 {0}, 끊김 {1}, 멈춤 {2}, 숨은 멈춤 {3}, 그래프 {4}칸, 작업 시간 그래픽 {5}·CPU {6}프레임)' -f $sC.n, $sC.stut, $sC.frz, $sC.hid, @($sC.fpsTl).Count, $sC.gbN, $sC.cbN) + $(if ($xa -ne $xb) { ' ' + (Diff $xa $xb) } else { '' })
  # 뺄 것이 없으면 작업 시간 합은 측정 시간 안의 프레임 모음(w - 시각이 측정 시작 기준) 또는 전체(a - 시각을 못 씀)와 똑같음, 표준 출력·QPC 는 작업 시간 열이 있음
  $agC = $(if ($sC.abs) { $eC.w } elseif (-not $sC.useT) { $eC.a } else { $null })
  if ($agC) { Expect ($sC.gbS -eq $agC.gb -and $sC.gbN -eq $agC.gbn -and $sC.cbS -eq $agC.cb -and $sC.cbN -eq $agC.cbn -and ($c.name -notlike '*(표준 출력·QPC)' -or ($sC.gbN -gt 0 -and $sC.cbN -gt 0))) ('작업 시간 합 = {0} 모음 (그래픽 {1}개 {2:0.0}ms · CPU {3}개 {4:0.0}ms)' -f $(if ($sC.abs) { '측정 시간 안' } else { '전체' }), $sC.gbN, $sC.gbS, $sC.cbN, $sC.cbS) }
  $statBy[$c.name] = StatS $sC $stF0
  # 같은 프레임을 다른 형식(열 이름·시각 열)으로 쓴 경우: 결과가 원래 형식과 똑같아야 함
  if ($c.ContainsKey('same')) { $ref = $statBy[$c.same]; $x0 = $statBy[$c.name]; Expect ($null -ne $ref -and $x0 -eq $ref) ('통계·그래프가 {0} 와 똑같음(작업 시간 열은 이 형식에 없음)' -f $c.same) + $(if ($ref -and $x0 -ne $ref) { ' ' + (Diff $x0 $ref) } else { '' }) }
  # 1초마다 가장 긴 프레임이 끝난 시각(멈춤 기록의 시작 시각 계산용): 그 초 안(프레임이 없던 초는 0)
  $mxA = @($sC.ftMaxTl); $atA = @($sC.ftMaxAt); $bad = @()
  for ($k = 0; $k -lt $mxA.Count; $k++) { $at = $(if ($k -lt $atA.Count) { [double]$atA[$k] } else { $null }); if ($mxA[$k] -gt 0) { if ($null -eq $at -or $at -lt $k -or $at -ge $k + 1) { $bad += ('{0}:{1}' -f $k, $at) } } elseif ($at) { $bad += ('{0}:{1}(빈 칸)' -f $k, $at) } }
  Expect ($atA.Count -eq $mxA.Count -and -not $bad.Count) ('가장 긴 프레임이 끝난 시각은 그 초 안 ({0}칸{1})' -f $atA.Count, $(if ($bad.Count) { ' - 어긋남 ' + (($bad | Select-Object -First 5) -join ', ') } else { '' }))
  # 상황별로 맞게 세는지
  if ($live) { Expect ($sC.abs -and @($sC.fpsTl).Count -eq $Sec) ('측정 시작 기준 시각, 그래프 {0}칸' -f $Sec) }
  switch ($c.scen) {
    'basic' { Expect ($sC.stut -eq 3 -and $sC.frz -eq 0 -and $sC.hid -eq 0) ('끊김 3번(120ms)·멈춤 없음 (실제 {0}·{1})' -f $sC.stut, $sC.frz)
      if ($c.name -like '*없음*') { Expect (-not $sC.abs -and @($sC.fpsTl).Count -ge $Sec) '시각 열 없음: 프레임 시간을 더해 그래프' } }
    'basic-skew' { Expect (-not $sC.abs -and @($sC.fpsTl).Count -eq $Sec) ('시계가 어긋나면 마지막 프레임 기준으로 {0}초 (실제 abs={1}, {2}칸)' -f $Sec, $sC.abs, @($sC.fpsTl).Count) }
    'pause' { Expect ($sC.frz -eq 1 -and $sC.gapMs -ge 6990 -and $sC.stut -eq 0) ('7초 공백 1번, 끊김에 안 섞임 (실제 멈춤 {0}, 공백 {1}ms)' -f $sC.frz, $sC.gapMs)
      Expect (@($sC.fpsTl | Where-Object { $_ -eq 0 }).Count -ge 5) '그래프에 멈춘 초는 0' }
    'hitch' { Expect ($sC.frz -eq 1 -and $sC.gapMs -eq 0 -and $sC.max -ge 1400 -and $sC.hid -eq 0) ('1.5초 멈춤은 프레임으로 셈·숨은 멈춤 없음 (실제 멈춤 {0}, 최대 {1}ms, 숨은 멈춤 {2})' -f $sC.frz, $sC.max, $sC.hid)
      # 가짜 PresentMon 은 시작 8초에 1.5초 멈춤 = 측정 시작(첫 프레임 + 1.5초, 옛 PresentMon 은 그 시계로 1.5초)부터 6.5초에 시작해 8초에 끝남
      if ($live -or $c.ContainsKey('rel0')) { $bH = [array]::IndexOf([double[]]$mxA, [double]($mxA | Measure-Object -Maximum).Maximum); $x0 = [double]$atA[$bH] - [double]$mxA[$bH] / 1000
        Expect ($bH -eq 8 -and $x0 -ge 6.45 -and $x0 -le 6.56 -and $sC.abs -eq $live -and @($sC.fpsTl).Count -eq $Sec) ('멈춘 프레임: {0}초 칸에서 끝남, 시작 {1:0.000}초(6.5초), 측정 시작 기준 시각 {2}, 그래프 {3}칸' -f $bH, $x0, $sC.abs, @($sC.fpsTl).Count) } }
    'hitch-relskew' { $bH = [array]::IndexOf([double[]]$mxA, [double]($mxA | Measure-Object -Maximum).Maximum)
      # 마지막 프레임(PresentMon 시작부터 25초)을 측정 끝(20초)으로 → 9.5초에 끝난 멈춤은 4.5초
      Expect (-not $sC.abs -and $bH -eq 4 -and @($sC.fpsTl).Count -eq $Sec -and $sC.frz -eq 1) ('측정 시작 값이 프레임 시각과 안 맞으면 마지막 프레임을 측정 끝으로 (4초 칸에서 끝남, 실제 {0}초 칸, abs={1})' -f $bH, $sC.abs) }
    'longfreeze' { Expect ($sC.hid -eq 1 -and $sC.frz -eq 1 -and $sC.frzMax -ge 5900 -and $sC.frzMax -le 6100 -and $sC.gapMs -ge 5900) ('줄 없이 6초 건너뜀 → 숨은 멈춤 1번 6초 (실제 {0}번, {1}ms)' -f $sC.hid, [int]$sC.frzMax)
      Expect (@($sC.fpsTl | Where-Object { $_ -eq 0 }).Count -ge 5) ('그래프에 멈춘 초는 0 (0인 칸 {0})' -f @($sC.fpsTl | Where-Object { $_ -eq 0 }).Count) }
    'capped' { $cap = [int][math]::Round(1000.0 / $sC.med); Expect ($sC.band -ge $sC.n * 0.9 -and $cap -eq 117) ('프레임 시간이 일정 → 제한값 117 (실제 {0}, 고른 비율 {1}%)' -f $cap, [int]($sC.band * 100 / [math]::Max(1, $sC.n))) }
    'copyvsync' { $w = $(if ($sC.abs) { $eC.w } else { $eC.a }); Expect ($w.dispN -gt 0 -and $w.drop * 4 -ge $w.dispN * 0.9 -and $w.drop * 4 -le $w.dispN * 1.1) ('화면에 못 나간 프레임 4번에 1번 (실제 {0}/{1})' -f $w.drop, $w.dispN) }
  }
}
# (PowerShell 은 쉼표가 +·- 보다 먼저라 배열 안 계산은 괄호로)
# 게임 창을 내려 둔 때를 뺀 통계: hitch(표준 출력·QPC - 측정 시작 기준 시각, 144fps, 6.5~8초 1.5초 멈춤)로
#  1) 멈춘 프레임을 Alt+Tab 으로 + 2~4초 구간 2) 구간이 멈춘 프레임 끝(8초)을 덮어도 게임 멈춤이면 남김 3) 겹치는 구간·측정 끝을 넘는 구간 4) 전체 구간(남는 프레임 없음)
#  구간은 0.1초 칸으로 표시(lo~hi 가 든 칸 전부): 2~4초 → 2.0~4.1초에 끝난 프레임
Write-Output '[계산 비교: 게임 창을 내려 둔 때 빼기 (hitch, 표준 출력·QPC)]'
$hc = @($cases | Where-Object { $_.name -eq 'hitch (표준 출력·QPC)' })[0]
$byC = [PcbPm]::Read($hc.path, [long]$hc.q0, $F, $Sec); $absC = [PcbPm]::TsAbs; $rp = PmReadPs $hc.path ([long]$hc.q0) $F $Sec
$main = @($byC.Keys | Where-Object { $_ -like 'TslGame*' })[0]; $eC = $byC[$main]; $eP = $rp.by[$main]
$s0 = [PcbPm]::Stats($eC.ft.ToArray(), $eC.ts.ToArray(), $absC, $Sec, $Pre, [double]::NaN)
$mx0 = @($s0.ftMaxTl); $b0 = [array]::IndexOf([double[]]$mx0, [double]($mx0 | Measure-Object -Maximum).Maximum); $x1 = [double]@($s0.ftMaxAt)[$b0]
$fpsN = 1000.0 / $s0.med   # 멈춘 1.5초가 섞인 평균 말고 보통 프레임 기준 초당 프레임 수
$exCases = @(
  @{ name = 'Alt+Tab 멈춤 + 2~4초 구간'; lo = @(2.0); hi = @(4.0); ex = @($x1); kp = @(); dn = @((2.1 * $fpsN + 1 - 15), (2.1 * $fpsN + 1 + 15)); big = $false },
  @{ name = '구간이 멈춘 프레임 끝을 덮어도 게임 멈춤이면 남김'; lo = @(7.5); hi = @(9.0); ex = @(); kp = @($x1); dn = @((1.1 * $fpsN - 15), (1.1 * $fpsN + 15)); big = $true },
  @{ name = '겹치는 구간·측정 끝을 넘는 구간'; lo = @(1.0, 1.5, 18.0); hi = @(3.0, 2.0, 30.0); ex = @(); kp = @(); dn = @((4.1 * $fpsN - 20), (4.1 * $fpsN + 20)); big = $true },
  @{ name = '전체 구간'; lo = @(0.0); hi = @([double]$Sec); ex = @(); kp = @(); dn = @($s0.n, $s0.n); big = $false }
)
Expect ($s0.frz -eq 1 -and $s0.max -ge 1400 -and $b0 -eq 8 -and $s0.useT) ('빼기 전: 1.5초 멈춤 1번, 8초 칸에서 끝남 (멈춤 {0}, 칸 {1}, 시각으로 나눔 {2})' -f $s0.frz, $b0, $s0.useT)
# 뺀 프레임 수 기대값(같은 CSV 로 직접 셈): 프레임이 끝난 시각(tk = ts - shift)이 측정 안(0 이상 Sec 미만)이고, exAt 과 같거나(마이크로초)
#  lo~hi 가 든 0.1초 칸(floor(10·lo) ~ min(10·Sec, floor(10·hi)) - hi 가 든 칸도 넣음)에 끝났으면서 keepAt 이 아닌 것(hitch 에는 숨은 멈춤이 없음)
function ExpDn($e, [double]$shift, $lo, $hi, $ex, $kp) {
  $cut = @{}
  for ($i = 0; $i -lt @($lo).Count; $i++) { for ($c = [int][math]::Floor($lo[$i] * 10); $c -le [int][math]::Min($Sec * 10, [math]::Floor($hi[$i] * 10)); $c++) { $cut[$c] = 1 } }
  $exU = @{}; foreach ($v in @($ex)) { $exU[[long][math]::Round($v * 1e6)] = 1 }
  $kpU = @{}; foreach ($v in @($kp)) { $kpU[[long][math]::Round($v * 1e6)] = 1 }
  $n = 0
  foreach ($t in $e.ts) { $tk = $t - $shift; if ($tk -lt 0 -or $tk -ge $Sec) { continue }; $u = [long][math]::Round($tk * 1e6); if ($exU.ContainsKey($u) -or ($cut.ContainsKey([int][math]::Floor($tk * 10)) -and -not $kpU.ContainsKey($u))) { $n++ } }
  return $n
}
# 남긴 실제 프레임(5초 이하)의 작업 시간 합·개수 기대값(ExpDn 과 같은 규칙으로 남긴 프레임)
function ExpBusy($e, [double]$shift, $lo, $hi, $ex, $kp) {
  $cut = @{}
  for ($i = 0; $i -lt @($lo).Count; $i++) { for ($c = [int][math]::Floor($lo[$i] * 10); $c -le [int][math]::Min($Sec * 10, [math]::Floor($hi[$i] * 10)); $c++) { $cut[$c] = 1 } }
  $exU = @{}; foreach ($v in @($ex)) { $exU[[long][math]::Round($v * 1e6)] = 1 }
  $kpU = @{}; foreach ($v in @($kp)) { $kpU[[long][math]::Round($v * 1e6)] = 1 }
  $o = @{ gbS = 0.0; gbN = 0; cbS = 0.0; cbN = 0 }
  for ($k = 0; $k -lt $e.ts.Count; $k++) {
    $tk = $e.ts[$k] - $shift; if ($tk -lt 0 -or $tk -ge $Sec -or $e.ft[$k] -gt 5000) { continue }
    $u = [long][math]::Round($tk * 1e6); if ($exU.ContainsKey($u) -or ($cut.ContainsKey([int][math]::Floor($tk * 10)) -and -not $kpU.ContainsKey($u))) { continue }
    if (-not [double]::IsNaN($e.gbv[$k])) { $o.gbS += $e.gbv[$k]; $o.gbN++ }; if (-not [double]::IsNaN($e.cbv[$k])) { $o.cbS += $e.cbv[$k]; $o.cbN++ }
  }
  return $o
}
foreach ($xc in $exCases) {
  $lo = [double[]]$xc.lo; $hi = [double[]]$xc.hi; $ex = [double[]]$xc.ex; $kp = [double[]]$xc.kp
  $sC = [PcbPm]::StatsEx($eC.ft.ToArray(), $eC.ts.ToArray(), $absC, $Sec, $Pre, [double]::NaN, $lo, $hi, $ex, $kp, $eC.gbv.ToArray(), $eC.cbv.ToArray())
  $sP = PmStatsPs $eP.ft.ToArray() $eP.ts.ToArray() $rp.tsAbs $Sec $Pre ([double]::NaN) $lo $hi $ex $kp $eP.gbv.ToArray() $eP.cbv.ToArray()
  $eb = ExpBusy $eC $s0.shift $lo $hi $ex $kp
  Expect ($sC.gbN -eq $eb.gbN -and $sC.cbN -eq $eb.cbN -and [math]::Abs($sC.gbS - $eb.gbS) -lt 1e-6 -and [math]::Abs($sC.cbS - $eb.cbS) -lt 1e-6 -and ($sC.n -eq 0 -or $sC.gbN -gt 0)) ('작업 시간 합은 남긴 프레임 것만: {0} (그래픽 {1}개·CPU {2}개, CSV 로 셈한 {3}개·{4}개)' -f $xc.name, $sC.gbN, $sC.cbN, $eb.gbN, $eb.cbN)
  $xa = StatS $sC; $xb = StatS $sP; $dn = $s0.n - $sC.n; $dnE = ExpDn $eC $s0.shift $lo $hi $ex $kp
  Expect ($xa -eq $xb) ('뺀 통계 같음: {0} (프레임 {1} → {2})' -f $xc.name, $s0.n, $sC.n) + $(if ($xa -ne $xb) { ' ' + (Diff $xa $xb) } else { '' })
  Expect ($dn -eq $dnE -and $dn -ge $xc.dn[0] -and $dn -le $xc.dn[1] -and ($sC.n -eq 0 -or ($sC.max -ge 1400) -eq $xc.big) -and ($sC.n -eq 0 -or $sC.frz -eq [int]$xc.big)) ('뺀 프레임 {0}개(CSV 로 셈한 {5}개, 대략 {1:0}~{2:0}), 1.5초 멈춤 {3} (기대 {4})' -f $dn, $xc.dn[0], $xc.dn[1], $(if ($sC.max -ge 1400) { '남음' } else { '빠짐' }), $(if ($xc.big) { '남음' } else { '빠짐' }), $dnE)
}
# 뺄 것이 없으면(빈 배열·null) 빼기 전과 똑같음
$sC = [PcbPm]::StatsEx($eC.ft.ToArray(), $eC.ts.ToArray(), $absC, $Sec, $Pre, [double]::NaN, (New-Object 'double[]' 0), (New-Object 'double[]' 0), (New-Object 'double[]' 0), $null)
$sP = PmStatsPs $eP.ft.ToArray() $eP.ts.ToArray() $rp.tsAbs $Sec $Pre ([double]::NaN) (New-Object 'double[]' 0) (New-Object 'double[]' 0) $null (New-Object 'double[]' 0)
Expect ((StatS $sC) -eq (StatS $s0) -and (StatS $sP) -eq (StatS $s0)) '뺄 것이 없으면 빼기 전과 같음'
# 5초 넘게 멈춘 프레임(쉰 시간 - tot 에 안 넣고 gapMs 로 셈)을 Alt+Tab 으로 빼면 gapMs 에서도 빠짐 → 점검 프로그램의 뺀 시간(fps.exS = tot + gapMs 의 차이)에
#  그 6초가 들어감(전체 화면 게임을 5초 넘게 내려 둔 때). longfreeze(파일·초 시각): 줄 없이 6초 건너뜀 = 숨은 멈춤(가짜 프레임)
Write-Output '[계산 비교: 5초 넘는 멈춤을 Alt+Tab 으로 빼기 (longfreeze, 파일·초 시각)]'
$lc = @($cases | Where-Object { $_.name -eq 'longfreeze (파일·초 시각)' })[0]
$byL = [PcbPm]::Read($lc.path, [long]$lc.q0, $F, $Sec); $absL = [PcbPm]::TsAbs; $rl = PmReadPs $lc.path ([long]$lc.q0) $F $Sec
$mL = @($byL.Keys | Where-Object { $_ -like 'TslGame*' })[0]; $eL = $byL[$mL]; $eLP = $rl.by[$mL]
$l0 = [PcbPm]::Stats($eL.ft.ToArray(), $eL.ts.ToArray(), $absL, $Sec, $Pre, [double]::NaN)
$mxL = @($l0.ftMaxTl); $bL = [array]::IndexOf([double[]]$mxL, [double]($mxL | Measure-Object -Maximum).Maximum); $xL = [double]@($l0.ftMaxAt)[$bL]
$none = New-Object 'double[]' 0
$lC = [PcbPm]::StatsEx($eL.ft.ToArray(), $eL.ts.ToArray(), $absL, $Sec, $Pre, [double]::NaN, $none, $none, ([double[]]@($xL)), $none)
$lP = PmStatsPs $eLP.ft.ToArray() $eLP.ts.ToArray() $rl.tsAbs $Sec $Pre ([double]::NaN) $none $none ([double[]]@($xL)) $none
$exL = (($l0.tot + $l0.gapMs) - ($lC.tot + $lC.gapMs)) / 1000
Expect ((StatS $lC) -eq (StatS $lP)) ('뺀 통계 같음: 5초 넘는 숨은 멈춤을 Alt+Tab 으로' + $(if ((StatS $lC) -ne (StatS $lP)) { ' ' + (Diff (StatS $lC) (StatS $lP)) } else { '' }))
# 점검 프로그램이 쓰는 뺀 시간 식(game-test.ps1 의 $fps.exS = ... 를 그대로 꺼내 이 통계로 계산)
$exAsg = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$fps.exS' }, $true)
# (멈출 때까지 끝낸 때는 끝 구간만 뺀 통계 $stT 가 기준 - 여기는 끝 구간이 없어 빼기 전 통계와 같음)
$pmSt = $l0; $stT = $l0; $stG = $lC; $exG = $(if ($exAsg) { . ([scriptblock]::Create($exAsg.Right.Extent.Text)) } else { $null })
Expect ($null -ne $exG -and $exG -ge 5.9 -and $exG -le 6.3) ('점검 프로그램의 뺀 시간 식(fps.exS)도 5초 넘는 멈춤을 셈: {0}초' -f $exG)
# 멈출 때까지 끝낸 때: 끝 구간(마지막 1초)만 뺀 통계가 기준 - 빼기 전 통계를 기준으로 하면 끝 구간까지 뺀 시간에 들어감(6초 → 7초)
$tW0 = [double[]]@($Sec - 1); $tW1 = [double[]]@([double]$Sec)
$tT = [PcbPm]::StatsEx($eL.ft.ToArray(), $eL.ts.ToArray(), $absL, $Sec, $Pre, [double]::NaN, $tW0, $tW1, $none, $none)
$tG = [PcbPm]::StatsEx($eL.ft.ToArray(), $eL.ts.ToArray(), $absL, $Sec, $Pre, [double]::NaN, $tW0, $tW1, ([double[]]@($xL)), $none)
$pmSt = $l0; $stT = $tT; $stG = $tG; $exT = $(if ($exAsg) { . ([scriptblock]::Create($exAsg.Right.Extent.Text)) } else { $null })
Expect ($null -ne $exT -and $exT -ge 5.9 -and $exT -le 6.3 -and $l0.n - $tT.n -ge 100) ('뺀 시간 식은 끝 구간만 뺀 통계가 기준: {0}초 (끝 구간으로 뺀 프레임 {1}개는 안 셈)' -f $exT, ($l0.n - $tT.n))
# 다시 계산한 FPS 로 바꿔 쓰는 값(game-test.ps1 의 복사 줄을 그대로 꺼내 씀): 쉰 시간(pauseS)도 뺀 통계로 - 안 바꾸면 Alt+Tab 으로 뺀 6초가
#  '5초 넘게 멈춘 …초' 줄과 뺀 시간 줄에 두 번 나옴
$cpy = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.ForEachStatementAst] -and $n.Body.Extent.Text -match '\$fps\[\$k\] = \$fG\[\$k\]' }, $true)
$fps = FpsOf $l0; $p0 = $fps.pauseS; $fG = FpsOf $lC
if ($cpy) { . ([scriptblock]::Create($cpy.Extent.Text)) }
Expect ($cpy -and $p0 -ge 5.9 -and $fps.pauseS -eq 0 -and $fps.frames -eq $lC.n -and $fps.avg -eq $fG.avg) ('다시 계산한 FPS 로 바꿔 쓰는 값에 쉰 시간도 들어감 (쉰 시간 {0} → {1}초, 프레임 {2} → {3})' -f $p0, $fps.pauseS, $l0.n, $fps.frames)
# (그래서 점검 프로그램은 쉰 시간(pauseS)을 뺀 뒤 남은 gapMs 로 내서 '5초 넘게 멈춘 …초' 줄과 뺀 시간 줄이 같은 6초를 두 번 세지 않음)
Expect ($l0.useT -and $l0.gapMs -ge 5900 -and $lC.gapMs -eq 0 -and $lC.frz -eq 0 -and $lC.hid -eq 0 -and $exL -ge 5.9 -and $exL -le 6.3) ('5초 넘는 멈춤을 빼면 쉰 시간에서도 빠짐: 뺀 시간(tot + gapMs 차이) {0:0.00}초 (쉰 시간 {1} → {2}ms, 멈춤 {3}번, 숨은 멈춤 {4}번, 시각으로 나눔 {5})' -f $exL, [int]$l0.gapMs, [int]$lC.gapMs, $lC.frz, $lC.hid, $l0.useT)
# 숨은 멈춤의 끝이 다른 창 구간 안: 게임 멈춤으로 봤으면(keepAt) 남고(쉰 시간 6초·숨은 멈춤 1번 그대로), 아니면 빠짐
$wL = [double[]]@([math]::Max(0.0, $xL - 1)); $wH = [double[]]@($xL + 1)
foreach ($kc in @(@{ kp = ([double[]]@($xL)); keep = $true; name = '게임 멈춤이면 남김' }, @{ kp = $none; keep = $false; name = '아니면 빠짐' })) {
  $hC = [PcbPm]::StatsEx($eL.ft.ToArray(), $eL.ts.ToArray(), $absL, $Sec, $Pre, [double]::NaN, $wL, $wH, $none, $kc.kp)
  $hP = PmStatsPs $eLP.ft.ToArray() $eLP.ts.ToArray() $rl.tsAbs $Sec $Pre ([double]::NaN) $wL $wH $none $kc.kp
  Expect ((StatS $hC) -eq (StatS $hP)) ('뺀 통계 같음: 숨은 멈춤 끝이 구간 안 - {0}' -f $kc.name) + $(if ((StatS $hC) -ne (StatS $hP)) { ' ' + (Diff (StatS $hC) (StatS $hP)) } else { '' })
  $okK = $(if ($kc.keep) { $hC.hid -eq 1 -and $hC.gapMs -eq $l0.gapMs -and $hC.n -lt $l0.n } else { $hC.hid -eq 0 -and $hC.gapMs -eq 0 })
  Expect $okK ('숨은 멈춤 끝이 구간 안 - {0} (숨은 멈춤 {1}번, 쉰 시간 {2}ms, 프레임 {3} → {4})' -f $kc.name, $hC.hid, [int]$hC.gapMs, $l0.n, $hC.n)
}

# CPU 클럭 처음·끝(ClkEnds): 다른 창을 보던 끝 10초(쉬어서 2000MHz)를 빼면 그대로 4400 → 떨어짐 판정 없음, 안 빼면 끝이 낮음,
#  빼고 남는 기록이 30개 아래면 비교 안 함, 처음 칸이 비어 있으면 둘 다 없음
Write-Output '[계산 비교: CPU 클럭 처음·끝 (ClkEnds)]'
$ck = @(for ($i = 0; $i -lt 40; $i++) { if ($i -ge 30) { 2000 } else { 4400 } })
$dk = @{}; for ($i = 30; $i -lt 40; $i++) { $dk[$i] = $true }
$dk2 = @{}; for ($i = 29; $i -lt 40; $i++) { $dk2[$i] = $true }
$c1 = @(ClkEnds $ck $dk); $c2 = @(ClkEnds $ck $null); $c3 = @(ClkEnds $ck $dk2)
$ck4 = @(for ($i = 0; $i -lt 50; $i++) { if ($i -ge 4 -and $i -le 17) { $null } else { 4400 } }); $c4 = @(ClkEnds $ck4 $null)
Expect ($c1.Count -eq 2 -and $c1[0] -eq 4400 -and $c1[1] -eq 4400) ('뺀 기록을 건너뜀: 처음 {0} · 끝 {1}MHz' -f $c1[0], $c1[1])
Expect ($c2.Count -eq 2 -and $c2[0] -eq 4400 -and $c2[1] -lt 4400 * 0.85) ('안 빼면 끝이 낮음: 처음 {0} · 끝 {1}MHz' -f $c2[0], $c2[1])
Expect (-not $c3.Count -and -not $c4.Count) ('남는 기록이 30개 아래·처음 칸이 비면 없음 ({0}개 · {1}개)' -f $c3.Count, $c4.Count)

# 게임 창이 맨 앞이던 때만으로 다시 낸 사용률(game-test.ps1 의 사용률 계산 블록·CPU 클럭 처음·끝 판정을 꺼내 그대로 돌림):
#  1초 기록 t = 1..n(다른 창이던 기록 aw - 그동안 CPU 20%·바쁜 코어 35%·그래픽 12%·CPU 클럭 2000), nvidia-smi 줄 번호 = 초(다른 창이던 초는 온도 60·전력 38W·
#  클럭 1400·전력 한도 아님), 다른 창 구간은 앞뒤 게임 창 기록까지(프로그램과 같게)
Write-Output '[계산 비교: 게임 창이 맨 앞이던 때만으로 다시 낸 사용률·클럭 (usageExK)]'
$usTry = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.TryStatementAst] -and $n.Body.Extent.Text -match '\$usageExS = \$tl\.Count - \$tlK\.Count' }, $true)
$ceAsg = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$ce' }, $true)
$ceIf = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -eq '$ce.Count -eq 2' }, $true)
Expect ($usTry -and $ceAsg -and $ceIf) '사용률 계산 블록·CPU 클럭 처음·끝 계산을 찾음'
function UsageCase([int]$n, [int[]]$aw, [int]$nvN, [bool]$utilNA, [bool]$noGpu = $false, [bool]$noPow = $false) {
  $tl = New-Object System.Collections.ArrayList
  for ($i = 1; $i -le $n; $i++) { $a = $aw -contains $i; [void]$tl.Add([ordered]@{ t = [double]$i; cpu = $(if ($a) { 20 } else { 50 }); core = $(if ($a) { 35 } else { 92 }); gpu = $(if ($noGpu) { $null } elseif ($a) { 12 } else { 97 }); clk = $(if ($a) { 2000 } else { 4400 }) }) }
  $awLo = New-Object System.Collections.Generic.List[double]; $awHi = New-Object System.Collections.Generic.List[double]
  $awLo.Add([double]($aw[0] - 1)); $awHi.Add([double]($aw[-1] + 1))
  $nvT = @(); $nvU = @(); $nvP = @(); $nvC = @(); $nvR = @(); $nvM = @(); $nvMc = @()
  for ($r = 0; $r -lt $nvN; $r++) { $a = $aw -contains $r; $nvT += $(if ($a) { 60 } else { 75 }); $nvU += $(if ($utilNA) { $null } elseif ($a) { 12 } else { 97 }); $nvP += $(if ($noPow) { $null } elseif ($a) { 38.0 } else { 107.0 }); $nvC += $(if ($a) { 1400 } else { 1900 }); $nvR += $(if ($a) { 0 } else { 4 }) }
  $cpuA = @($tl | ForEach-Object { $_.cpu }); $coreA = @($tl | ForEach-Object { $_.core }); $gpuA = @($tl | ForEach-Object { $_.gpu })
  $gpuUseNv = [bool]@($nvU | Where-Object { $null -ne $_ }).Count
  $gpu = [ordered]@{ utilAvg = (Avg $(if ($gpuUseNv) { $nvU } else { $gpuA })); utilMax = 97 }
  if ($nvN) {
    $gpu.tempAvg = Avg $nvT; $gpu.tempMax = 75; $gpu.powerAvg = Avg $nvP
    $third = [math]::Max(1, [int][math]::Floor($nvC.Count / 3))
    if ($nvC.Count -ge 6) { $gpu.clockStart = Avg ($nvC[0..($third - 1)]); $gpu.clockEnd = Avg ($nvC[($nvC.Count - $third)..($nvC.Count - 1)]) }
    $gpu.powerCapPct = R1 (@($nvR | Where-Object { ($_ -band 0x4) -ne 0 }).Count * 100.0 / $nvN); $gpu.thermalPct = 0.0; $gpu.hwSlowPct = 0.0
  }
  $clk0 = $gpu.clockStart; $pw0 = $gpu.powerAvg
  $cpuAvgU = Avg $cpuA; $coreAvgU = Avg $coreA; $usageExS = $null; $tlDrop = @{}; $rsnU = $false; $usageExK = New-Object System.Collections.Generic.List[string]
  . ([scriptblock]::Create($usTry.Extent.Text))
  $verd = New-Object System.Collections.ArrayList
  $clkA = @($tl | ForEach-Object { $_.clk }); $clkStart = $null; $clkEnd = $null
  . ([scriptblock]::Create($ceAsg.Extent.Text))
  . ([scriptblock]::Create($ceIf.Extent.Text))
  return [pscustomobject]@{ k = (@($usageExK) -join ','); exS = $usageExS; gclk = $(if ($gpu.Contains('clockStart')) { '{0}→{1}' -f $gpu.clockStart, $gpu.clockEnd } else { '' }); clk0 = $clk0
    pw = $gpu.powerAvg; pw0 = $pw0; cclk = $(if ($null -ne $clkStart) { '{0}→{1}' -f $clkStart, $clkEnd } else { '' }); verd = $verd.Count; util = $gpu.utilAvg; core = $coreAvgU; cap = $gpu.powerCapPct }
}
# NVIDIA·40초·다른 창 10~15초: 모두 다시 냄(그래픽 클럭 처음·끝은 다른 창 때 1400 을 빼 1900 그대로, CPU 클럭 처음·끝도 남는 기록 32개로)
$uA = UsageCase 40 (10..15) 40 $false
Expect ($uA.k -eq 'gu,tmp,pw,gclk,rsn,cclk' -and $uA.exS -eq 8 -and $uA.gclk -eq '1900→1900' -and $uA.clk0 -lt 1850 -and $uA.cclk -eq '4400→4400' -and $uA.verd -eq 0 -and $uA.util -eq 97 -and $uA.core -eq 92 -and $uA.pw -eq 107 -and $uA.cap -eq 100) ('NVIDIA: 모두 다시 냄 (다시 낸 것 {0}, 뺀 기록 {1}, 그래픽 클럭 {2}(전체 처음 {3}), CPU 클럭 {4}, 그래픽 {5}% · 바쁜 코어 {6}% · 전력 {7}W · 전력 한도 {8}%)' -f $uA.k, $uA.exS, $uA.gclk, $uA.clk0, $uA.cclk, $uA.util, $uA.core, $uA.pw, $uA.cap)
# NVIDIA 아님: 그래픽 사용률(성능 카운터)·CPU 클럭 처음·끝만
$uB = UsageCase 40 (10..15) 0 $false
Expect ($uB.k -eq 'gu,cclk' -and $uB.exS -eq 8 -and $uB.gclk -eq '' -and $uB.util -eq 97 -and $uB.cclk -eq '4400→4400') ('NVIDIA 아님: 그래픽 사용률·CPU 클럭만 (다시 낸 것 {0}, 그래픽 {1}%, CPU 클럭 {2})' -f $uB.k, $uB.util, $uB.cclk)
# nvidia-smi 사용률 [N/A]·남는 줄 3개: 그래픽 사용률은 성능 카운터로 다시 내고 온도·전력·클럭 제한은 전체 그대로, 그래픽 클럭 처음·끝(다른 창 때가 섞임)은 뺌
$uC = UsageCase 20 (3..5) 8 $true
Expect ($uC.k -eq 'gu' -and $uC.exS -eq 5 -and $uC.gclk -eq '' -and $null -ne $uC.clk0 -and $uC.pw -eq $uC.pw0 -and $uC.cclk -eq '') ('nvidia-smi 줄이 적음: 그래픽 사용률만 다시 내고 그래픽 클럭 처음·끝은 뺌 (다시 낸 것 {0}, 그래픽 클럭 {1}(전에 {2}), 전력 {3}W(전체 {4}W))' -f $uC.k, $uC.gclk, $uC.clk0, $uC.pw, $uC.pw0)
# 남는 nvidia-smi 줄이 딱 5개: 온도·전력·클럭 제한은 다시 내지만 그래픽 클럭 처음·끝(6줄 필요)은 뺌
$uD = UsageCase 20 (5..15) 18 $false
Expect ($uD.k -eq 'gu,tmp,pw,rsn' -and $uD.exS -eq 13 -and $uD.gclk -eq '' -and $null -ne $uD.clk0 -and $uD.pw -eq 107 -and $uD.cap -eq 100) ('남는 줄 5개: 온도·전력·클럭 제한만, 그래픽 클럭 처음·끝은 뺌 (다시 낸 것 {0}, 그래픽 클럭 {1}(전에 {2}), 전력 {3}W, 전력 한도 {4}%)' -f $uD.k, $uD.gclk, $uD.clk0, $uD.pw, $uD.cap)
# 그래픽 사용률 값이 없는 PC(NVIDIA 아님·성능 카운터 없음): 그래픽 사용률은 다시 냈다고 하지 않음
$uE = UsageCase 40 (10..15) 0 $false $true
Expect ($uE.k -eq 'cclk' -and $uE.exS -eq 8 -and $null -eq $uE.util) ('그래픽 사용률이 없으면 gu 없음 (다시 낸 것 {0}, 그래픽 {1})' -f $uE.k, $uE.util)
# 전력 값이 없는 그래픽카드(nvidia-smi 전력 [N/A] - GT 710·730·노트북 등): 온도는 다시 내지만 전력은 다시 냈다고 하지 않음
$uF = UsageCase 40 (10..15) 40 $false $false $true
Expect ($uF.k -eq 'gu,tmp,gclk,rsn,cclk' -and $null -eq $uF.pw) ('전력 값이 없으면 pw 없음 (다시 낸 것 {0}, 전력 {1})' -f $uF.k, $uF.pw)
# 콘솔의 다른 창 판정 문구(프로그램 줄을 그대로 꺼내 돌림): 전력은 다시 냈을 때만 '사용률·전력'
$uwAsg = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$uW' }, $true)
$awIf = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -eq '$null -ne $awayS -and $awayS - $awayPopS -ge 3' }, $true)
function AwayV([string]$k, [bool]$withFps, [int]$popS = 0) {
  $usageExK = New-Object System.Collections.Generic.List[string]; foreach ($x in @($k -split ',' | Where-Object { $_ })) { $usageExK.Add($x) }
  $usageExS = 8; $awayS = 6; $awayPopS = $popS; $fps = $(if ($withFps) { @{ exS = 2.0 } } else { $null }); $verd = New-Object System.Collections.ArrayList
  . ([scriptblock]::Create($uwAsg.Extent.Text)); . ([scriptblock]::Create($awIf.Extent.Text))
  return (@($verd) -join ' / ')
}
$vA = $(if ($uwAsg -and $awIf) { AwayV $uA.k $true } else { '' }); $vB = $(if ($uwAsg -and $awIf) { AwayV $uB.k $true } else { '' })
$vF = $(if ($uwAsg -and $awIf) { AwayV $uF.k $false } else { '' })
Expect ($vA -match '- FPS·1% 최저·끊김·사용률·전력은 그 시간을 빼고 계산했어요' -and $vB -match '- FPS·1% 최저·끊김·사용률은 그 시간을 빼고 계산했어요' -and $vF -match '- 사용률은 그 시간을 빼고 계산했어요\. ') ('콘솔 다른 창 판정: 다시 낸 것만(NVIDIA 사용률·전력, NVIDIA 아님 사용률, 전력 값 없음·FPS 없음 사용률) ({0} | {1} | {2})' -f $vA, $vB, $vF)
# 다른 프로그램 창이 잠깐 앞에 온(알림 창) 때 찍힌 1초 기록($awayPopS)은 빼고 3초 이상일 때만(문구의 초는 전체 - 6초 중 4초가 알림 창 때면 판정 없음, 3초면 있음)
$vP = $(if ($uwAsg -and $awIf) { AwayV $uA.k $true 4 } else { 'x' }); $vP3 = $(if ($uwAsg -and $awIf) { AwayV $uA.k $true 3 } else { '' })
Expect ($vP -eq '' -and $vP3 -match '^측정 중 6초 동안 게임 창이 맨 앞에 없었어요') ('다른 창 판정은 알림 창 때 기록을 빼고 3초 이상 (4초 뺌 → {0} | 3초 뺌 → {1})' -f $vP, $vP3)

# 맨 앞 창 감시(0.05초마다 바뀐 순간) → 게임 창이 아닌 구간(FgIvOf)·멈춤과 겹친 구간(FgHit)·1초 기록이 못 본 짧은 구간의 뺄 구간(FwWin).
#  시각은 측정 시작 = 1000, 1초 = 100(Stopwatch 값 대신). 게임 4242, UWP 게임 창 주인 777, 이 점검 프로그램 99, 측정 20초
function FwEv($xs) {
  $q = New-Object 'System.Collections.Generic.List[long]'; $p = New-Object 'System.Collections.Generic.List[int]'; $n = New-Object 'System.Collections.Generic.List[string]'
  foreach ($x in $xs) { $q.Add([long][math]::Round(1000 + $x[0] * 100)); $p.Add([int]$x[1]); $n.Add([string]$x[2]) }
  return @{ q = $q.ToArray(); p = $p.ToArray(); n = $n.ToArray(); err = $null }
}
function FwR($v) { return (D ([math]::Round([double]$v, 2))) }
function IvS($ivs) { return ((@($ivs) | ForEach-Object { '{0}~{1} {2} [{3}]' -f (FwR $_.a), (FwR $_.b), $_.n, ((@($_.seg) | ForEach-Object { '{0}@{1}~{2}' -f $_.n, (FwR $_.a), (FwR $_.b) }) -join ',') }) -join ' / ') }
# 측정 전에 끝난 다른 창(버림)·측정 시작에 걸친 다른 창(0초부터)·맨 앞 창 없음(0 - 앞 상태를 이어 감)·한 구간에 프로그램 둘(먼저 앞에 온 것이 이름 -
#  더 오래 앞이던 것이 아님)·UWP 게임 창 주인(게임)·이 점검 프로그램 창·이름 모름·같은 프로세스 되풀이(무시)·꼭 3초 앞이던 다른 창·작업 전환(explorer)을
#  거쳐 간 다른 프로그램(그 프로그램이 이름)·바탕 화면만(explorer - 먼저 온 프로그램 없음, 이름은 그것)·측정 끝까지 이어진 다른 창(측정 끝에서 자름)
$fwE = FwEv @(@(-3, 500, 'KakaoTalk'), @(-2, 4242, 'TslGame'), @(-0.5, 500, 'KakaoTalk'), @(0.5, 4242, 'TslGame'), @(2.0, 0, ''), @(2.1, 4242, 'TslGame'),
  @(3.0, 500, 'KakaoTalk'), @(3.2, 0, ''), @(3.4, 501, 'Discord'), @(4.4, 4242, 'TslGame'), @(6.0, 777, 'ApplicationFrameHost'), @(7.0, 99, 'pwsh'), @(7.3, 4242, 'TslGame'),
  @(8.0, 600, ''), @(8.5, 600, ''), @(9.0, 4242, 'TslGame'), @(10.0, 502, 'chrome'), @(13.0, 4242, 'TslGame'), @(15.0, 503, 'explorer'), @(15.2, 501, 'Discord'), @(15.5, 4242, 'TslGame'),
  @(16.0, 503, 'explorer'), @(16.4, 4242, 'TslGame'), @(19.5, 500, 'KakaoTalk'), @(25.0, 4242, 'TslGame'))
$fwIvT = @(FgIvOf $fwE 1000 100.0 20 @(4242) @{ 777 = 1 } 99)
$fwS = IvS $fwIvT
Expect ($fwS -eq '0~0.5 KakaoTalk [KakaoTalk@0~0.5] / 3~4.4 KakaoTalk [KakaoTalk@3~3.4,Discord@3.4~4.4] / 7~7.3 점검 프로그램 창 [점검 프로그램 창@7~7.3] / 8~9 알 수 없음 [알 수 없음@8~9] / 10~13 chrome [chrome@10~13] / 15~15.5 Discord [explorer@15~15.2,Discord@15.2~15.5] / 16~16.4 explorer [explorer@16~16.4] / 19.5~20 KakaoTalk [KakaoTalk@19.5~20]') ('맨 앞 창 감시 → 게임 창이 아닌 구간 (실제 {0})' -f $fwS)
# 감시가 측정보다 일찍 끝나면(스레드 오류 등 - e) 이어지던 구간은 그때 닫음. e 가 없거나(0) 측정 끝 뒤면 측정 끝에서
$fwX = FwEv @(@(1.0, 4242, 'TslGame'), @(3.0, 500, 'KakaoTalk'), @(3.5, 501, 'Discord'))
$fwX.e = [long]1650; $eA = IvS @(FgIvOf $fwX 1000 100.0 20 @(4242) $null 99)
$fwX.e = [long]0; $eB = IvS @(FgIvOf $fwX 1000 100.0 20 @(4242) $null 99)
$fwX.e = [long]3500; $eC = IvS @(FgIvOf $fwX 1000 100.0 20 @(4242) $null 99)
Expect ($eA -eq '3~6.5 KakaoTalk [KakaoTalk@3~3.5,Discord@3.5~6.5]' -and $eB -eq '3~20 KakaoTalk [KakaoTalk@3~3.5,Discord@3.5~20]' -and $eC -eq $eB) ('감시가 끝난 때에서 닫음 (실제 {0} | e 없음 {1} | 측정 끝 뒤 {2})' -f $eA, $eB, $eC)
Expect (@(FgIvOf $null 1000 100.0 20 @(4242) $null 99).Count -eq 0 -and @(FgIvOf (FwEv @(, @(1.0, 4242, 'TslGame'))) 1000 100.0 20 @(4242) $null 99).Count -eq 0) '감시 기록 없음·게임 창만: 구간 없음'
# 멈춤(x0 초에 시작)과 겹친 구간: 시작하고 0.25초 안에 다른 창이 왔거나 멈추기 0.5초 전까지 다른 창이었으면 그 구간, 이름은 멈춘 때(없으면 그 뒤 처음) 맨 앞이던
#  것부터 윈도우 셸이 아닌 첫 것(15.1초 - explorer 를 거쳐 온 Discord, 16.2초 - 바탕 화면만이면 이름 없음)
$fwH = @(@(3.1, 'KakaoTalk'), @(3.5, 'Discord'), @(2.8, 'KakaoTalk'), @(2.7, $null), @(4.85, 'Discord'), @(4.95, $null), @(6.9, '점검 프로그램 창'), @(9.9, 'chrome'), @(15.1, 'Discord'), @(15.3, 'Discord'), @(16.2, ''), @(19.9, 'KakaoTalk')) | ForEach-Object {
  $h = FgHit $fwIvT ([double]$_[0]); $got = $(if ($h) { [string]$h.n } else { $null })
  if ($got -ne $_[1]) { '{0}초 → {1}(기대 {2})' -f $_[0], (D $got), (D $_[1]) }
}
Expect (-not @($fwH).Count -and $null -eq (FgHit @() 3.0)) ('멈춤과 겹친 감시 구간·그때 맨 앞 프로그램 (틀린 것: {0})' -f (@($fwH) -join ', '))
# 1초 기록의 다른 창 구간(6.5~8.2초)과 겹친 것은 빼고, 남은 것은 앞 0.1초·뒤 0.5초 넓힘(0초·측정 끝에서 자름). 끝내려고 나간 끝 구간이 있으면 끝까지 이어진 것도 뺌
$fwW1 = (@(FwWin $fwIvT @(6.5) @(8.2) $null 20.0) | ForEach-Object { '{0}~{1} {2}' -f (FwR $_.lo), (FwR $_.hi), $_.iv.n }) -join ' / '
$fwW2 = (@(FwWin $fwIvT @(6.5) @(8.2) 19.0 20.0) | ForEach-Object { '{0}~{1} {2}' -f (FwR $_.lo), (FwR $_.hi), $_.iv.n }) -join ' / '
$fwW3 = @(FwWin $fwIvT @() @() $null 20.0).Count
Expect ($fwW1 -eq '0~1 KakaoTalk / 2.9~4.9 KakaoTalk / 9.9~13.5 chrome / 14.9~16 Discord / 15.9~16.9 explorer / 19.4~20 KakaoTalk' -and $fwW2 -eq '0~1 KakaoTalk / 2.9~4.9 KakaoTalk / 9.9~13.5 chrome / 14.9~16 Discord / 15.9~16.9 explorer' -and $fwW3 -eq 8) ('감시로만 찾은 짧은 다른 창의 뺄 구간 (실제 {0} | 끝 구간 있으면 {1} | 1초 기록 구간 없으면 {2}개)' -f $fwW1, $fwW2, $fwW3)
# 잠깐 앞에 온 것(-: 3초 아래, 1초 기록이 봤든 못 봤든)·그중 다른 프로그램이 먼저 앞에 온 것(*: 이 점검 프로그램 창·explorer 만 있던 것은 아님).
#  꼭 3초는 잠깐이 아님, 끝내려고 나간 끝 구간(19초부터 끝까지)도 아님, 빈 목록·없음은 그냥 넘어감
function FmS($ivs) { return ((@($ivs) | ForEach-Object { '{0}{1}' -f $_.n, $(if ($_.pop) { '*' } elseif ($_.br) { '-' } else { '' }) }) -join ' / ') }
FgMark $fwIvT $null 20.0; $fmS1 = FmS $fwIvT
FgMark $fwIvT 19.0 20.0; $fmS2 = FmS $fwIvT
$fmE = $true; try { FgMark @() $null 20.0; FgMark $null $null 20.0 } catch { $fmE = $false }
Expect ($fmS1 -eq 'KakaoTalk* / KakaoTalk* / 점검 프로그램 창- / 알 수 없음* / chrome / Discord* / explorer- / KakaoTalk*' -and $fmS2 -eq 'KakaoTalk* / KakaoTalk* / 점검 프로그램 창- / 알 수 없음* / chrome / Discord* / explorer- / KakaoTalk' -and $fmE) ('잠깐 앞에 온 것·다른 프로그램이 먼저 앞에 온 것 (실제 {0} | 끝 구간 있으면 {1} | 빈 목록 {2})' -f $fmS1, $fmS2, $fmE)

# 멈춤과 겹친 구간이 여럿이면 x0 에 가장 가까운 것(품은 것, 없으면 가까운 것 - 같으면 x0 뒤에 시작한 것: 포커스를 뺏겨 멈춤), 이름은 윈도우 셸(작업 전환·
#  바탕 화면·시작 메뉴)을 건너뛴 첫 프로그램(셸만 있던 구간은 이름 없음 - 멈춤 기록에는 Alt+Tab 으로 나옴)
$fhE = FwEv @(@(-1, 4242, 'TslGame'), @(1.9, 503, 'explorer'), @(2.3, 502, 'chrome'), @(3.0, 4242, 'TslGame'), @(5.6, 504, 'StartMenuExperienceHost'), @(5.9, 4242, 'TslGame'),
  @(6.2, 500, 'KakaoTalk'), @(6.6, 4242, 'TslGame'), @(9.5, 500, 'KakaoTalk'), @(9.8, 4242, 'TslGame'), @(10.1, 501, 'Discord'), @(10.5, 4242, 'TslGame'),
  @(13.0, 500, 'KakaoTalk'), @(13.9, 4242, 'TslGame'), @(14.1, 501, 'Discord'), @(14.4, 4242, 'TslGame'))
$fhIv = @(FgIvOf $fhE 1000 100.0 20 @(4242) $null 99)
$fhH = @(@(2.0, 'chrome'), @(6.1, 'KakaoTalk'), @(6.2, 'KakaoTalk'), @(5.7, ''), @(10.1, 'Discord'), @(14.0, 'Discord')) | ForEach-Object {
  $h = FgHit $fhIv ([double]$_[0]); $got = $(if ($h) { [string]$h.n } else { $null })
  if ($null -eq $h -or $got -ne $_[1]) { '{0}초 → {1}(기대 {2})' -f $_[0], (D $got), (D $_[1]) }
}
FgMark $fhIv $null 20.0; $fhP = FgHit $fhIv 6.1
Expect ($fhIv.Count -eq 7 -and -not @($fhH).Count -and $fhP -and $fhP.iv.pop -and $fhP.iv.k -eq 'KakaoTalk') ('멈춤과 겹친 구간이 여럿이면 가장 가까운 것·셸을 건너뛴 이름 (구간 {0}개, 틀린 것: {1})' -f $fhIv.Count, (@($fhH) -join ', '))
# 게임 창이 아직 맨 앞에 안 왔을 때 시작한 구간(pre - 카운트다운이 끝날 때 앞에 있던 런처 등)은 잠깐 앞에 온 것이 아님. 게임 창이 온 뒤의 알림 창은 그대로
$fpIv = @(FgIvOf (FwEv @(@(-0.5, 600, 'Battle.net'), @(1.6, 4242, 'TslGame'), @(5.0, 500, 'KakaoTalk'), @(5.5, 4242, 'TslGame'))) 1000 100.0 20 @(4242) $null 99)
FgMark $fpIv $null 20.0; $fpS = FmS $fpIv
Expect ($fpS -eq 'Battle.net / KakaoTalk*' -and $fpIv.Count -eq 2 -and $fpIv[0].pre -and -not $fpIv[1].pre) ('게임 창이 오기 전에 시작한 구간은 알림 창이 아님 (실제 {0}, pre {1}/{2})' -f $fpS, $fpIv[0].pre, $fpIv[1].pre)
# 감시 구간이 많아도(반으로 나눠 찾음) 하나씩 다 보는 것과 같은 구간
function FgHitLin($ivs, [double]$x0) {
  $hit = $null; $hd = [double]::MaxValue
  foreach ($iv in @($ivs)) {
    $a = [double]$iv.a; $b = [double]$iv.b
    if ($a -gt $x0 + 0.25 -or $b -le $x0 - 0.5) { continue }
    $d = $(if ($a -le $x0 -and $b -gt $x0) { 0.0 } elseif ($a -gt $x0) { $a - $x0 } else { $x0 - $b + 1e-6 })
    if ($d -lt $hd) { $hit = $iv; $hd = $d }
  }
  return $hit
}
$fbEv = @(, @(-1, 4242, 'TslGame')); $fbT = 0.5
for ($i = 0; $i -lt 60; $i++) { $ln = 0.1 + (($i * 5) % 4) * 0.1; $gp = 0.1 + (($i * 7) % 6) * 0.1; $fbEv += , @($fbT, (5000 + $i % 3), ('App' + ($i % 3))); $fbEv += , @(($fbT + $ln), 4242, 'TslGame'); $fbT += $ln + $gp }
$fbIv = @(FgIvOf (FwEv $fbEv) 1000 100.0 60 @(4242) $null 99)
$fbBad = 0; $fbHit = 0
for ($c = 0; $c -le 800; $c++) {
  $x0 = $c * 0.05; $h1 = FgHit $fbIv $x0; $h2 = FgHitLin $fbIv $x0
  if ($h1) { $fbHit++ }
  if (-not (($null -eq $h1 -and $null -eq $h2) -or ($h1 -and $h2 -and [object]::ReferenceEquals($h1.iv, $h2)))) { $fbBad++ }
}
Expect ($fbIv.Count -eq 60 -and $fbBad -eq 0 -and $fbHit -gt 300) ('감시 구간 60개: 반으로 나눠 찾은 것 = 하나씩 본 것 (구간 {0}개, 틀린 것 {1}개, 찾은 것 {2}개/801)' -f $fbIv.Count, $fbBad, $fbHit)

# 프로그램 본문(맨 앞 창 감시 표시·알림 창 때 기록·멈춤 후보·뺄 구간·fgApps·판정)을 파일 순서대로 그대로 꺼내 돌림: 알림 창 판정·멈춤 문구·
#  게임 창이 맨 앞에 없던 시간 판정이 함께 맞는지(함수만이 아니라 그것을 쓰는 본문 줄 - 차례·변수 이름이 바뀌어도 잡힘)
foreach ($fn in @('Mmss', 'FrzLen', 'FrzWin')) { $d = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $fn }, $true); . ([scriptblock]::Create($d.Extent.Text)) }
$fgTop = @($ast.EndBlock.Statements)
function TopAt($pred) { $ln = @($fgTop | Where-Object { & $pred $_ } | ForEach-Object { $_.Extent.StartLineNumber }); return @($fgTop | Where-Object { $ln -contains $_.Extent.StartLineNumber }) }
$SA = [System.Management.Automation.Language.AssignmentStatementAst]; $ST = [System.Management.Automation.Language.TryStatementAst]; $SI = [System.Management.Automation.Language.IfStatementAst]
$fgSel = @(
  @('$bgAcRx', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$bgAcRx' }),
  @('$tailLo', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$tailLo' }),
  @('FgMark', { param($s) $s -is $ST -and $s.Extent.Text.StartsWith('try { FgMark') }),
  @('$awayPopS', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$awayPopS' }),
  @('$apIv', { param($s) $s -is $ST -and $s.Extent.Text.Contains('$apIv = ') }),
  @('$frzList', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$frzList' }),
  @('멈춤 후보', { param($s) $s -is $ST -and $s.Extent.Text.Contains('if ($fps -and $ftMaxTl.Count)') }),
  @('$awLo', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$awLo' }),
  @('다른 창 구간', { param($s) $s -is $ST -and $s.Extent.Text.Contains('$kn = @($tl') }),
  @('$fwLo', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$fwLo' }),
  @('FwWin', { param($s) $s -is $ST -and $s.Extent.Text.Contains('FwWin $fgIv') }),
  @('$fgSw', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$fgSw' }),
  @('fgApps', { param($s) $s -is $SI -and $s.Clauses[0].Item1.Extent.Text -eq '$fgW -and $gameIds.Count' }),
  @('$uW', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$uW' }),
  @('다른 창 판정', { param($s) $s -is $SI -and $s.Clauses[0].Item1.Extent.Text -eq '$null -ne $awayS -and $awayS - $awayPopS -ge 3' }),
  @('$popBig', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$popBig' }),
  @('$fgPopA', { param($s) $s -is $SA -and $s.Left.Extent.Text -eq '$fgPopA' }),
  @('알림 창 판정', { param($s) $s -is $SI -and $s.Clauses[0].Item1.Extent.Text -eq '$fgPopA.Count' }))
$fgMiss = New-Object System.Collections.ArrayList; $fgSt = @{}
foreach ($p in $fgSel) { $m = @(TopAt $p[1]); if (-not $m.Count) { [void]$fgMiss.Add($p[0]) }; foreach ($s in $m) { $fgSt[$s.Extent.StartOffset] = $s } }
$fq = $ast.Find({ param($n) $n -is $SI -and $n.Clauses[0].Item1.Extent.Text -eq '$fps.freezeN -ge 1' }, $true)
if ($fq) { $fgSt[$fq.Extent.StartOffset] = $fq } else { [void]$fgMiss.Add('멈춤 판정') }
$fgBody = @($fgSt.Keys | Sort-Object | ForEach-Object { $fgSt[$_] })
Expect (-not $fgMiss.Count) ('본문에서 꺼낼 줄을 모두 찾음 ({0}개, 못 찾은 것: {1})' -f $fgBody.Count, (@($fgMiss) -join ', '))
# $evs 감시 @(초, 번호, 이름), $tlFg 1초 기록의 맨 앞(초 → 번호, 없으면 게임 4242), $frz @(멈추기 시작한 초, ms), 이 점검 프로그램 99
function FgRun($evs, [int]$sec, $tlFg, $frz, $tCutV, $awayV) {
  $qpc0 = 1000; $qpcF = 100.0; $Seconds = $sec; $tCut = $tCutV; $awayS = $awayV; $gameIds = @(4242); $uwp = @{}; $evRaw = @(); $gwDead = $false; $nvT = @(); $nvM = @(); $gpu = [ordered]@{}
  $verd = New-Object System.Collections.ArrayList; $usageExK = $null; $usageExS = $null; $cand = $null
  $fgW = FwEv $evs; $fgIv = @(FgIvOf $fgW $qpc0 $qpcF $Seconds $gameIds $uwp 99)
  $tl = New-Object System.Collections.ArrayList
  for ($s = 0; $s -lt $Seconds; $s++) { [void]$tl.Add([ordered]@{ t = [double]$s; cpu = 45; mem = 56; dlat = 3; gw = 0; fg = $(if ($tlFg.ContainsKey($s)) { $tlFg[$s] } else { 4242 }) }) }
  $ftMaxTl = @(for ($b = 0; $b -lt $Seconds; $b++) { 7.0 }); $ftMaxAt = @(for ($b = 0; $b -lt $Seconds; $b++) { $b + 0.9 }); $big = 0; $mx = 7
  foreach ($z in @($frz)) { $x1 = [double]$z[0] + $z[1] / 1000.0; $b = [int][math]::Floor($x1); $ftMaxTl[$b] = [double]$z[1]; $ftMaxAt[$b] = $x1; if ($z[1] -ge 1000) { $big++ }; if ($z[1] -gt $mx) { $mx = $z[1] } }
  $fps = [ordered]@{ freezeN = $big; freezeMaxMs = $mx; exS = 1.0 }
  foreach ($st in $fgBody) { . ([scriptblock]::Create($st.Extent.Text)) }
  return [pscustomobject]@{ sw = $fgSw; brief = $fgBrief; apps = ((@($fgApps) | ForEach-Object { '{0}:{1}' -f $_.n, $_.b }) -join ','); pop1 = $frz1Pop; n1 = $frz1N; apop = $awayPopS; pb = ((@($fgApps) | Where-Object { $_.pb } | ForEach-Object { $_.n }) -join ','); verd = (@($verd) -join ' / ') }
}
$G = 'TslGame'
# 1초 기록도 본 알림 창(12.6~13.8초 Steam, 13초 기록): 잠깐 앞에 온 것(fgBrief·fgApps.b·판정), 그 1초는 다른 창 판정에서 뺌, 그때 1.2초 멈춤은 '문제 아니에요'가 아님
$rS = FgRun @(@(0.0, 4242, $G), @(12.6, 4246, 'Steam'), @(13.8, 4242, $G)) 20 @{ 13 = 4246 } @(, @(12.7, 1200)) $null 1
Expect ($rS.brief -eq 1 -and $rS.apps -eq 'Steam:1' -and $rS.pop1 -eq 1 -and $rS.apop -eq 1 -and $rS.verd -match '1초 넘게 멈춘 적 1번\(가장 길게 1\.2초\) - 다른 프로그램 창이 잠깐 게임 창 앞에 온 때예요\(아래 판정 참고\)' -and $rS.verd -match '잠깐 게임 창 앞에 왔어요\(Steam 1번\)' -and $rS.verd -notmatch '문제 아니에요|맨 앞에 없었어요') ('본문: 1초 기록도 본 알림 창 - 알림 창 판정·그때 멈춤 (실제 brief {0}, {1}, pop {2}, 뺀 1초 {3}: {4})' -f $rS.brief, $rS.apps, $rS.pop1, $rS.apop, $rS.verd)
# 1초 넘는 멈춤 둘: Alt+Tab(이 점검 프로그램 창 2.6~5.6초, 1초 기록이 봄) 1번 + 감시로만 본 KakaoTalk 알림 창 1번 → 섞인 문구. 게임 멈춤 1번 더 → '게임 창이 뒤에 있던 때 2번은 뺌'
$evM = @(@(0.0, 4242, $G), @(2.6, 99, 'pwsh'), @(5.6, 4242, $G), @(10.3, 4243, 'KakaoTalk'), @(10.7, 4242, $G))
$rM = FgRun $evM 20 @{ 3 = 99; 4 = 99; 5 = 99 } @(@(3.2, 1500), @(10.3, 1500)) $null 3
$rM3 = FgRun $evM 20 @{ 3 = 99; 4 = 99; 5 = 99 } @(@(3.2, 1500), @(10.3, 1500), @(16.2, 1200)) $null 3
Expect ($rM.pop1 -eq 1 -and $rM.n1 -eq 0 -and $rM.verd -match '1초 넘게 멈춘 적 2번\(가장 길게 1\.5초\) - 모두 게임 창이 뒤에 있던 때예요\(그중 1번은 다른 프로그램 창이 잠깐 게임 창 앞에 온 때 - 아래 판정 참고, 나머지는 게임 창을 내려 둔\(Alt\+Tab\) 때라 문제 아니에요\)' -and $rM3.verd -match '1초 넘게 멈춘 적 1번\(가장 길게 1\.2초, 게임 창이 뒤에 있던 때 2번은 뺌\) - 저장 장치') ('본문: 알림 창·Alt+Tab 이 섞인 1초 넘는 멈춤 문구 (실제 {0} | {1})' -f $rM.verd, $rM3.verd)
# 멈출 때까지 끝낸 때 끝 구간(게임이 20.5초에 꺼지고 런처가 맨 앞, 마지막 게임 창 기록 20초, 측정 21초)은 알림 창이 아님 - 본문이 $tailLo 를 FgMark 전에 정해야 함
$rT = FgRun @(@(0.0, 4242, $G), @(20.5, 600, 'Launcher')) 21 @{} @() 20.0 0
Expect ($rT.sw -eq 1 -and $rT.brief -eq 0 -and $rT.apps -eq 'Launcher:0' -and $rT.verd -notmatch '잠깐 게임 창 앞에') ('본문: 끝 구간의 런처는 잠깐 앞에 온 것 아님 (실제 sw {0}, brief {1}, {2}: {3})' -f $rT.sw, $rT.brief, $rT.apps, $rT.verd)
# 프로그램 9개: 알림 창(가장 짧음 - KakaoTalk 0.3초)도 8개 안에 남아 판정에 나옴
$ev9 = @(, @(0.0, 4242, $G)); $k9 = 0; foreach ($nm in @('A1', 'A2', 'A3', 'A4', 'A5', 'A6', 'A7', 'A8')) { $a0 = 2 + 6 * $k9; $ev9 += , @($a0, (5000 + $k9), $nm); $ev9 += , @(($a0 + 3.5), 4242, $G); $k9++ }
$ev9 += , @(50.0, 4243, 'KakaoTalk'); $ev9 += , @(50.3, 4242, $G)
$r9 = FgRun $ev9 60 @{} @() $null 0
Expect ($r9.sw -eq 9 -and @($r9.apps -split ',').Count -eq 8 -and $r9.apps -match 'KakaoTalk:1' -and $r9.verd -match '잠깐 게임 창 앞에 왔어요\(KakaoTalk 1번\)') ('본문: 프로그램 9개 중 알림 창은 8개 안에 (실제 {0}: {1})' -f $r9.apps, $r9.verd)
# 1초 기록이 알림 창을 세 번 봄(KakaoTalk 0.5초씩 - 5·10·15초 기록): 알림 창 판정만, 게임 창이 맨 앞에 없던 시간 판정('측정 중에는 게임만 하세요')은 아님.
#  그 밖에 Alt+Tab(이 점검 프로그램 창 1.6~4.4초 - 2·3·4초 기록)이 더 있으면 알림 창 때를 뺀 3초로 다른 창 판정(문구의 초는 전체 6초)
$evK = @(@(0.0, 4242, $G), @(4.8, 4243, 'KakaoTalk'), @(5.3, 4242, $G), @(9.8, 4243, 'KakaoTalk'), @(10.3, 4242, $G), @(14.8, 4243, 'KakaoTalk'), @(15.3, 4242, $G))
$rK = FgRun $evK 20 @{ 5 = 4243; 10 = 4243; 15 = 4243 } @() $null 3
$rK2 = FgRun (@(@(0.0, 4242, $G), @(1.6, 99, 'pwsh'), @(4.4, 4242, $G)) + @($evK | Select-Object -Skip 1)) 20 @{ 2 = 99; 3 = 99; 4 = 99; 5 = 4243; 10 = 4243; 15 = 4243 } @() $null 6
Expect ($rK.sw -eq 3 -and $rK.brief -eq 3 -and $rK.apps -eq 'KakaoTalk:3' -and $rK.apop -eq 3 -and $rK.verd -match '잠깐 게임 창 앞에 왔어요\(KakaoTalk 3번\)' -and $rK.verd -notmatch '맨 앞에 없었어요' -and $rK2.apop -eq 3 -and $rK2.verd -match '측정 중 6초 동안 게임 창이 맨 앞에 없었어요' -and $rK2.verd -match '\(KakaoTalk 3번\)') ('본문: 1초 기록이 본 알림 창은 다른 창 판정에서 뺌 (실제 뺀 1초 {0}: {1} | Alt+Tab 더하면 뺀 1초 {2}: {3})' -f $rK.apop, $rK.verd, $rK2.apop, $rK2.verd)
# 측정 시작 때 앞에 있던 런처(Battle.net - 카운트다운 동안 게임 창이 아직 안 옴, 0·1초 기록)는 알림 창이 아님
$rP = FgRun @(@(-0.5, 600, 'Battle.net'), @(1.6, 4242, $G)) 20 @{ 0 = 600; 1 = 600 } @() $null 2
Expect ($rP.sw -eq 1 -and $rP.brief -eq 0 -and $rP.apps -eq 'Battle.net:0' -and $rP.apop -eq 0 -and $rP.verd -notmatch '잠깐 게임 창 앞에|맨 앞에 없었어요') ('본문: 측정 시작 때 앞에 있던 런처는 알림 창 아님 (실제 sw {0}, brief {1}, {2}: {3})' -f $rP.sw, $rP.brief, $rP.apps, $rP.verd)
# 알림 창 판정 차례: 1초 넘는 멈춤을 낸 프로그램(Discord 1번 - 그때 1.5초 멈춤) 먼저, 그다음 많은 것(KakaoTalk 2번)·같으면 오래 앞이던 것. 안티치트는
#  확장자(.des)를 떼고 이름에 표시(3개까지 - vgtray 는 넷째). fgApps 의 pb 는 그 멈춤을 낸 프로그램에만(웹 앱이 같은 차례로)
$evB = @(@(0.0, 4242, $G), @(3.2, 4243, 'KakaoTalk'), @(3.6, 4242, $G), @(8.2, 4243, 'KakaoTalk'), @(8.6, 4242, $G), @(12.3, 4244, 'Discord'), @(12.7, 4242, $G),
  @(18.2, 4245, 'GameMon64.des'), @(18.6, 4242, $G), @(24.2, 4246, 'vgtray'), @(24.5, 4242, $G))
$rB = FgRun $evB 30 @{} @(, @(12.3, 1500)) $null 0
$rA = FgRun @(@(0.0, 4242, $G), @(5.2, 4246, 'vgtray'), @(5.5, 4242, $G)) 20 @{} @() $null 0
Expect ($rB.brief -eq 5 -and $rB.pb -eq 'Discord' -and $rB.verd -match '잠깐 게임 창 앞에 왔어요\(Discord 1번, KakaoTalk 2번, GameMon64\.des\(안티치트\) 1번\)' -and $rA.pb -eq '' -and $rA.verd -match '잠깐 게임 창 앞에 왔어요\(vgtray\(안티치트\) 1번\)' -and $rA.verd -match '안티치트·PC방 관리 프로그램은 빼지 말고 알림 설정만 확인') ('본문: 알림 창 차례(1초 넘게 멈춘 프로그램 먼저)·pb·안티치트 표시 (실제 brief {0}, pb {1}: {2} | pb {3}: {4})' -f $rB.brief, $rB.pb, $rB.verd, $rA.pb, $rA.verd)
# 감시 기록이 가득 참(4000개 - full, e 는 그때 시각): 열린 구간은 e 에서 닫고, 진단 기록 줄에 그 뒤로는 1초 기록으로만이라고(프로그램 줄을 그대로 꺼내 돌림)
$fwF = FwEv @(@(0.0, 4242, $G), @(6.0, 4243, 'KakaoTalk')); $fwF.full = $true; $fwF.e = [long](1000 + 8.5 * 100)
$fIv = @(FgIvOf $fwF 1000 100.0 20 @(4242) $null 99)
$fLog = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.Extent.Text.StartsWith("Log ('맨 앞 창 감시(0.05초마다)") }, $true)
$fOut = $(if ($fLog) { & { $fgW = $fwF; $fgIv = $fIv; $qpc0 = 1000; $qpcF = 100.0; $script:fLogT = $null; function Log($t) { $script:fLogT = [string]$t }; . ([scriptblock]::Create($fLog.Extent.Text)) }; $script:fLogT } else { '진단 기록 줄 못 찾음' })
Expect ($fIv.Count -eq 1 -and (FwR $fIv[0].b) -eq 8.5 -and $fOut -match '게임 창이 아닌 때 1번 · 기록이 가득 차 8\.5초 뒤로는 1초마다 기록으로만') ('감시 기록이 가득 참: 구간은 그때 닫고 진단 기록에 표시 (실제 {0} | {1})' -f (IvS $fIv), $fOut)
# 측정 중 예기치 않은 오류(측정 반복 밖 catch 본문을 그대로 꺼내 돌림): 측정 시간은 그때까지 잰 만큼(멈출 때까지는 최대 60분이 아님, 정한 시간도 그때까지 -
#  아니면 결과의 측정 시간·맨 앞 창 감시 구간이 그때까지 늘어남), 잰 것이 없으면 그대로
$ceTry = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.TryStatementAst] -and $n.CatchClauses.Count -and $n.CatchClauses[0].Body.Extent.Text.Contains('$script:measErr = $_') }, $true)
function CeRun([bool]$us, [int]$sec, [int]$n) {
  $untilStop = $us; $untilMax = 3600; $Seconds = $sec; $tl = New-Object System.Collections.ArrayList; for ($s = 0; $s -lt $n; $s++) { [void]$tl.Add(@{ t = [double]$s }) }
  try { throw 'sim: 측정 중 오류' } catch { foreach ($st in $ceTry.CatchClauses[0].Body.Statements) { . ([scriptblock]::Create($st.Extent.Text)) } }
  return $Seconds
}
$script:measErr = $null
$ce = $(if ($ceTry) { @((CeRun $true 3600 21), (CeRun $false 60 21), (CeRun $false 60 0), (CeRun $false 20 20)) -join ',' } else { 'catch 못 찾음' })
Expect ($ce -eq '21,21,60,20' -and [string]$script:measErr -eq 'sim: 측정 중 오류') ('측정 중 오류: 측정 시간은 그때까지 잰 만큼 (멈출 때까지 21초·정한 60초 중 21초·잰 것 없음·정한 20초 다 잼 → {0}, 오류 {1})' -f $ce, $script:measErr)

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { Write-Output ('계산 비교 {0}개 실패' -f $fail); exit 1 }
Write-Output '계산 비교 모두 통과'
