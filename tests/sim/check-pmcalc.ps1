# PresentMon 결과 계산 검사(리눅스·맥 pwsh 7 + python3): game-test.ps1 의 C# 계산(PcbPm)과 PowerShell 계산(PmReadPs·PmStatsPs)에
# 똑같은 CSV 를 넣어 값이 전부(프레임 하나하나·집계·통계·그래프) 같은지, 그리고 알려진 상황(끊김·멈춤·숨은 멈춤·FPS 제한)을 맞게 세는지 봐요.
# CSV 는 가짜 PresentMon(fakepm.py)을 기다림 없이(GTSIM_FAST=1) 돌려 만듦: 표준 출력+QPC 시각(2.x 실시간 방식)·파일+초 시각(1.x)·ms 시각·시각 없음,
# 2.0~2.3 열 이름(시각 = 프레임을 시작한 때의 QPC, 프레임 시간 = FrameTime 또는 CPUBusy+CPUWait, 화면에 못 나간 프레임 = DisplayedTime NA 또는 0),
# 1.6~1.10 열 이름(-qpc_time 의 QPCTime 열 = 프레임이 끝난 때, TimeInSeconds 보다 먼저 씀)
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
foreach ($fn in @('NewAgg', 'PmReadPs', 'PmCorePs', 'PmStatsPs')) {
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
function EntryS($e) { return ('ft={0}|ts={1}|gapN={2}|nw={3}|a={4}|w={5}' -f (L $e.ft), (L $e.ts), $e.gapN, $e.nw, (AggS $e.a), (AggS $e.w)) }
$stF = @('n', 'w1', 'w01', 'stut', 'smooth', 'rough', 'frz', 'band', 'hid', 'abs', 'useT', 'shift', 'tot', 'med', 'p99', 'max', 's1', 's01', 'stutMs', 'lowMs', 'frzMax', 'gapMs')
function StatS($s) { return ((@($stF | ForEach-Object { '{0}={1}' -f $_, (D $s.$_) }) + @('fpsTl=' + (L $s.fpsTl), 'ftMaxTl=' + (L $s.ftMaxTl), 'ftMaxAt=' + (L $s.ftMaxAt))) -join ' ') }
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
  $sC = [PcbPm]::Stats($eC.ft.ToArray(), $eC.ts.ToArray(), $absC, $Sec, $Pre, $r0)
  $sP = PmStatsPs $eP.ft.ToArray() $eP.ts.ToArray() $rp.tsAbs $Sec $Pre $r0
  $xa = StatS $sC; $xb = StatS $sP
  Expect ($xa -eq $xb) ('통계·그래프 같음 (프레임 {0}, 끊김 {1}, 멈춤 {2}, 숨은 멈춤 {3}, 그래프 {4}칸)' -f $sC.n, $sC.stut, $sC.frz, $sC.hid, @($sC.fpsTl).Count) + $(if ($xa -ne $xb) { ' ' + (Diff $xa $xb) } else { '' })
  $statBy[$c.name] = $xa
  # 같은 프레임을 다른 형식(열 이름·시각 열)으로 쓴 경우: 결과가 원래 형식과 똑같아야 함
  if ($c.ContainsKey('same')) { $ref = $statBy[$c.same]; Expect ($null -ne $ref -and $xa -eq $ref) ('통계·그래프가 {0} 와 똑같음' -f $c.same) + $(if ($ref -and $xa -ne $ref) { ' ' + (Diff $xa $ref) } else { '' }) }
  # 1초마다 가장 긴 프레임이 끝난 시각(멈춤 기록의 시작 시각 계산용): 그 초 안(프레임이 없던 초는 0)
  $mxA = @($sC.ftMaxTl); $atA = @($sC.ftMaxAt); $bad = @()
  for ($k = 0; $k -lt $mxA.Count; $k++) { $at = $(if ($k -lt $atA.Count) { [double]$atA[$k] } else { $null }); if ($mxA[$k] -gt 0) { if ($null -eq $at -or $at -lt $k -or $at -ge $k + 1) { $bad += ('{0}:{1}' -f $k, $at) } } elseif ($at) { $bad += ('{0}:{1}(빈 칸)' -f $k, $at) } }
  Expect ($atA.Count -eq $mxA.Count -and -not $bad.Count) ('가장 긴 프레임이 끝난 시각은 그 초 안 ({0}칸{1})' -f $atA.Count, $(if ($bad.Count) { ' - 어긋남 ' + (($bad | Select-Object -First 5) -join ', ') } else { '' }))
  # 상황별로 맞게 세는지
  $live = $c.name -like '*QPC)*'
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
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { Write-Output ('계산 비교 {0}개 실패' -f $fail); exit 1 }
Write-Output '계산 비교 모두 통과'
