# PresentMon 결과 계산 검사(리눅스·맥 pwsh 7 + python3): game-test.ps1 의 C# 계산(PcbPm)과 PowerShell 계산(PmReadPs·PmStatsPs)에
# 똑같은 CSV 를 넣어 값이 전부(프레임 하나하나·집계·통계·그래프) 같은지, 그리고 알려진 상황(끊김·멈춤·숨은 멈춤·FPS 제한)을 맞게 세는지 봐요.
# CSV 는 가짜 PresentMon(fakepm.py)을 기다림 없이(GTSIM_FAST=1) 돌려 만듦: 표준 출력+QPC 시각(2.x 실시간 방식)·파일+초 시각(1.x)·ms 시각·시각 없음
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
$stF = @('n', 'w1', 'w01', 'stut', 'smooth', 'rough', 'frz', 'band', 'hid', 'abs', 'tot', 'med', 'p99', 'max', 's1', 's01', 'stutMs', 'lowMs', 'frzMax', 'gapMs')
function StatS($s) { return ((@($stF | ForEach-Object { '{0}={1}' -f $_, (D $s.$_) }) + @('fpsTl=' + (L $s.fpsTl), 'ftMaxTl=' + (L $s.ftMaxTl))) -join ' ') }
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
# 1.x 처럼 시각 열을 다른 형식으로 바꾼 사본: ms(TimeInMs) 또는 시각 없음
function Variant([string]$src, [string]$kind) {
  $lines = [IO.File]::ReadAllLines($src)
  $h = $lines[0].TrimStart([char]0xFEFF).Split(','); $iT = [array]::IndexOf($h, 'TimeInSeconds'); $iC = [array]::IndexOf($h, 'CPUStartTimeInSeconds')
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

$Sec = 20; $Pre = 122.0; $F = 1e9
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
  $sC = [PcbPm]::Stats($eC.ft.ToArray(), $eC.ts.ToArray(), $absC, $Sec, $Pre)
  $sP = PmStatsPs $eP.ft.ToArray() $eP.ts.ToArray() $rp.tsAbs $Sec $Pre
  $xa = StatS $sC; $xb = StatS $sP
  Expect ($xa -eq $xb) ('통계·그래프 같음 (프레임 {0}, 끊김 {1}, 멈춤 {2}, 숨은 멈춤 {3}, 그래프 {4}칸)' -f $sC.n, $sC.stut, $sC.frz, $sC.hid, @($sC.fpsTl).Count) + $(if ($xa -ne $xb) { ' ' + (Diff $xa $xb) } else { '' })
  # 상황별로 맞게 세는지
  $live = $c.name -like '*QPC)*'
  if ($live) { Expect ($sC.abs -and @($sC.fpsTl).Count -eq $Sec) ('측정 시작 기준 시각, 그래프 {0}칸' -f $Sec) }
  switch ($c.scen) {
    'basic' { Expect ($sC.stut -eq 3 -and $sC.frz -eq 0 -and $sC.hid -eq 0) ('끊김 3번(120ms)·멈춤 없음 (실제 {0}·{1})' -f $sC.stut, $sC.frz)
      if ($c.name -like '*없음*') { Expect (-not $sC.abs -and @($sC.fpsTl).Count -ge $Sec) '시각 열 없음: 프레임 시간을 더해 그래프' } }
    'basic-skew' { Expect (-not $sC.abs -and @($sC.fpsTl).Count -eq $Sec) ('시계가 어긋나면 마지막 프레임 기준으로 {0}초 (실제 abs={1}, {2}칸)' -f $Sec, $sC.abs, @($sC.fpsTl).Count) }
    'pause' { Expect ($sC.frz -eq 1 -and $sC.gapMs -ge 6990 -and $sC.stut -eq 0) ('7초 공백 1번, 끊김에 안 섞임 (실제 멈춤 {0}, 공백 {1}ms)' -f $sC.frz, $sC.gapMs)
      Expect (@($sC.fpsTl | Where-Object { $_ -eq 0 }).Count -ge 5) '그래프에 멈춘 초는 0' }
    'hitch' { Expect ($sC.frz -eq 1 -and $sC.gapMs -eq 0 -and $sC.max -ge 1400) ('1.5초 멈춤은 프레임으로 셈 (실제 멈춤 {0}, 최대 {1}ms)' -f $sC.frz, $sC.max) }
    'longfreeze' { Expect ($sC.hid -eq 1 -and $sC.frz -eq 1 -and $sC.frzMax -ge 5900 -and $sC.frzMax -le 6100 -and $sC.gapMs -ge 5900) ('줄 없이 6초 건너뜀 → 숨은 멈춤 1번 6초 (실제 {0}번, {1}ms)' -f $sC.hid, [int]$sC.frzMax)
      Expect (@($sC.fpsTl | Where-Object { $_ -eq 0 }).Count -ge 5) ('그래프에 멈춘 초는 0 (0인 칸 {0})' -f @($sC.fpsTl | Where-Object { $_ -eq 0 }).Count) }
    'capped' { $cap = [int][math]::Round(1000.0 / $sC.med); Expect ($sC.band -ge $sC.n * 0.9 -and $cap -eq 117) ('프레임 시간이 일정 → 제한값 117 (실제 {0}, 고른 비율 {1}%)' -f $cap, [int]($sC.band * 100 / [math]::Max(1, $sC.n))) }
    'copyvsync' { $w = $(if ($sC.abs) { $eC.w } else { $eC.a }); Expect ($w.dispN -gt 0 -and $w.drop * 4 -ge $w.dispN * 0.9 -and $w.drop * 4 -le $w.dispN * 1.1) ('화면에 못 나간 프레임 4번에 1번 (실제 {0}/{1})' -f $w.drop, $w.dispN) }
  }
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { Write-Output ('계산 비교 {0}개 실패' -f $fail); exit 1 }
Write-Output '계산 비교 모두 통과'
