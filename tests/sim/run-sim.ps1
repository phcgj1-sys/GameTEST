# 실전 게임 테스트 모의 실행(리눅스·맥 pwsh 7 전용): 윈도우에만 있는 명령(CIM·네트워크·Start-Process·관리자 확인)을
# 가짜로 바꾸고 game-test.ps1 전체를 콘솔 모드로 끝까지 실행해 결과 코드(JSON)를 꺼내요.
# 가짜 PresentMon(fakepm.py)·nvidia-smi(fake-nvidia-smi.py)·clip(fake-clip.sh)이 실제 시간에 맞춰 기록해요.
# 사용: pwsh -NoProfile -File tests/sim/run-sim.ps1 -Scenario basic -Seconds 20 [-Out 결과.json]
# 시나리오: basic copyvsync pause hitch longfreeze capped away legacy lowhz hzaway desk60 stretch qhdlink bgload procfail nogame noadmin nopm pmfail pmexit nonv dup (check-sim.ps1 참고)
# 이름 끝에 -ps 를 붙이면(basic-ps 등) C# 대신 PowerShell 로 PresentMon 결과를 계산(두 방식 결과가 같은지 검사용)
param([string]$Script = '', [string]$Scenario = 'basic', [int]$Seconds = 20, [int]$Delay = 2, [string]$Out = '')
$ErrorActionPreference = 'Stop'
$simDir = $PSScriptRoot
$base = $Scenario -replace '-ps$', ''
if ($base -ne $Scenario) { $env:PCB_PM_PS = '1' } else { Remove-Item Env:PCB_PM_PS -ErrorAction SilentlyContinue }
if (-not $Script) { $Script = Join-Path $simDir '../../game-test.ps1' }
$work = Join-Path ([IO.Path]::GetTempPath()) ('gtsim_' + $Scenario + '_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$bin = Join-Path $work 'bin'
New-Item -ItemType Directory -Path $work, $bin, (Join-Path $work 'home/Desktop'), (Join-Path $work 'temp') -Force | Out-Null
# 가짜 프로그램: 윈도우 이름(.exe) 그대로 PATH 에 둠(nonv: NVIDIA 그래픽카드 없음)
if ($base -ne 'nonv') { Copy-Item (Join-Path $simDir 'fake-nvidia-smi.py') (Join-Path $bin 'nvidia-smi.exe') }
Copy-Item (Join-Path $simDir 'fake-clip.sh') (Join-Path $bin 'clip.exe')
# PresentMon: 진짜처럼 이 폴더(bat 옆)에 둠. -h(도움말)·세션 멈추기는 game-test.ps1 이 직접 실행함
# nogame: PresentMon 도 그래픽 엔진 성능 카운터도 없는 PC(게임을 맨 앞 창으로만 알 수 있음)
if ($base -notin @('nopm', 'nogame')) { Copy-Item (Join-Path $simDir 'fakepm.py') (Join-Path $work 'PresentMon-2.6.1-x64.exe') }
& chmod +x (Join-Path $bin '*') (Join-Path $work '*.exe')

$src = [IO.File]::ReadAllText($Script)
function Patch([string]$old, [string]$new) {
  if (-not $script:src.Contains($old)) { throw ('patch target not found: ' + $old.Substring(0, [math]::Min(60, $old.Length))) }
  $script:src = $script:src.Replace($old, $new)
}
# 관리자 권한 확인(WindowsIdentity)은 리눅스에서 안 되므로 그 한 줄만 바꿈
$adminLine = 'try { $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch {}'
if ($base -eq 'noadmin') { Patch $adminLine '$isAdmin = $false' } else { Patch $adminLine '$isAdmin = $true' }
# 리눅스 pwsh 는 System.Drawing 형식 상수를 컴파일할 때 오류가 나서(윈도우에서는 정상) 문자열로 바꿈
Patch '[System.Drawing.FontStyle]::Bold' "'Bold'"
# 맨 앞 창 조회(user32)·인터넷 받기는 아래 가짜 함수로
Patch 'function FgPid {' 'function FgPid_real {'
Patch 'function NetGet(' 'function NetGet_real('
# 시나리오를 동시에 돌리므로 '한 번에 하나만' 잠금 이름을 시나리오마다 다르게
Patch "'Local\pcbang_game_test'" ("'Local\pcbang_game_test_" + $Scenario + "'")
$copy = Join-Path $work 'game-test.ps1'
[IO.File]::WriteAllText($copy, $src, (New-Object System.Text.UTF8Encoding($true)))

$env:TEMP = Join-Path $work 'temp'; $env:TMPDIR = $env:TEMP; $env:HOME = Join-Path $work 'home'; $env:CLIP_OUT = Join-Path $work 'clip.txt'
$env:PATH = $bin + ':' + $env:PATH; Remove-Item Env:PCB_BAT, Env:PCB_HIDE, Env:PCB_MAYHIDE, Env:GTSIM_FAST -ErrorAction SilentlyContinue
# 게임 프로세스 대신 잠자는 프로세스(그래픽 사용률·게임 서버 연결·맨 앞 창의 주인으로 씀)
$game = [Diagnostics.Process]::Start('sleep', '600')
$env:GTSIM_SCEN = $base; $env:GTSIM_PID = [string]$game.Id
$global:gtsimPid = $game.Id; $global:gtsimScenario = $base; $global:gtsimFg = 0; $global:gtsimProcs = New-Object System.Collections.ArrayList
$global:gtsimCalls = New-Object System.Collections.ArrayList; $global:gtsimMeasure = $false
# 프로세스별 누적 CPU 시간(성능 카운터) 가짜 값의 시계
$global:gtsimSw = [Diagnostics.Stopwatch]::StartNew()

# 화면 모드(user32 EnumDisplaySettings): game-test.ps1 은 PcbDispGt 형식이 이미 있으면 만들지 않으므로 같은 이름의 가짜 형식을 먼저 둠
#  → 진짜 DispCur·DispReg·DispMax(맨 앞 창 모니터·문자열 나누기·값 검사)가 그대로 돎. 값은 시나리오마다 아래에서 바꿈
#  Cur: 지금 모드(게임 창이 뒤에 있으면 바탕 화면 모드), Reg: 저장된 바탕 화면 모드, MaxAt: 그 해상도 최고|어느 해상도든 최고
Add-Type -TypeDefinition @'
public static class PcbDispGt {
  public static string Prim = @"\\.\DISPLAY1", Game = "1920|1080|144", Desk = "1920|1080|144", RegMode = "1920|1080|144", MaxGame = "144|144", MaxOther = "60|144";
  public static int GameW = 1920, GameH = 1080;
  public static bool Away;
  public static string Primary() { return Prim; }
  public static string Fg() { return Prim; }
  public static string Cur(string dev) { return Away ? Desk : Game; }
  public static string Reg(string dev) { return RegMode; }
  public static string MaxAt(string dev, int w, int h) { return (w == GameW && h == GameH) ? MaxGame : MaxOther; }
}
'@
# 보통 1920x1080 144Hz(모니터 최고 144Hz). lowhz: 전체 화면 게임이 60Hz로 바꿈(바탕 화면 144Hz), hzaway: lowhz 인데 측정 대부분 다른 창이 맨 앞
#  (그동안은 바탕 화면 144Hz - 게임 창이 맨 앞일 때 읽은 값만 써야 함), desk60: 바탕 화면이 60Hz(창 모드 게임이 따라감, 저장된 바탕 화면 모드를
#  못 읽어 측정 전에 읽은 값으로), stretch: 늘린 1280x960 은 모니터가 60Hz까지만(바탕 화면 1920x1080 144Hz),
#  qhdlink: QHD 기본 해상도에서 케이블 한계로 60Hz(1080p 는 144Hz), nogame: 화면 모드를 못 읽음(그래픽 정보의 주사율로)
switch ($base) {
  { $_ -in @('lowhz', 'hzaway') } { [PcbDispGt]::Game = '1920|1080|60' }
  'desk60' { [PcbDispGt]::Game = '1920|1080|60'; [PcbDispGt]::Desk = '1920|1080|60'; [PcbDispGt]::RegMode = '' }
  'stretch' { [PcbDispGt]::Game = '1280|960|60'; [PcbDispGt]::GameW = 1280; [PcbDispGt]::GameH = 960; [PcbDispGt]::MaxGame = '60|144' }
  'qhdlink' { [PcbDispGt]::Game = '2560|1440|60'; [PcbDispGt]::Desk = '2560|1440|60'; [PcbDispGt]::RegMode = '2560|1440|60'; [PcbDispGt]::GameW = 2560; [PcbDispGt]::GameH = 1440; [PcbDispGt]::MaxGame = '60|144' }
  'nogame' { [PcbDispGt]::Prim = '' }
}
# 모의 함수는 game-test.ps1 의 스크립트 범위에서 불리므로 $global: 로만 상태를 씀
function FgPid {
  $global:gtsimFg++
  # away: 3~8번째 초, hzaway: 3~16번째 초에 다른 창(이 pwsh)이 맨 앞 - 그동안 화면은 바탕 화면 모드
  $hi = @{ away = 8; hzaway = 16 }[$global:gtsimScenario]
  $aw = [bool]($hi -and $global:gtsimFg -ge 3 -and $global:gtsimFg -le $hi)
  [PcbDispGt]::Away = $aw
  if ($aw) { return $PID }
  return $global:gtsimPid
}
function NetGet { param($url, $file, $timeoutS) throw 'sim: no network' }
# 프로세스별 CPU 비율(전체 CPU 의 r×100%): 성능 카운터(Win32_PerfRawData_PerfProc_Process)·procfail 의 프로세스 목록(Get-Process)이 같이 씀
#  bgload·procfail: 백신 검사 25%, 브라우저 두 프로세스 3%+3%(이름별로 합쳐 6%), 안티치트 12%(끄라고 하면 안 됨), 인스턴트 리플레이 1%,
#  넥슨 게임 보안 11%·게임가드 6%(실행 파일이 .aes·.des 라 프로세스 이름에 확장자가 남음 - 안티치트로 알아봐야 함)
function SimRows {
  $rows = @(@{ id = $global:gtsimPid; n = 'TslGame'; r = 0.6 }, @{ id = $PID; n = 'pwsh'; r = 0.1 }, @{ id = 900; n = 'explorer'; r = 0.005 }, @{ id = 901; n = 'WmiPrvSE'; r = 0.08 }, @{ id = 902; n = 'svchost'; r = 0.04 })
  if ($global:gtsimScenario -in @('bgload', 'procfail')) { $rows += @(@{ id = 910; n = 'MsMpEng'; r = 0.25 }, @{ id = 911; n = 'chrome'; r = 0.03 }, @{ id = 912; n = 'chrome#1'; r = 0.03 }, @{ id = 913; n = 'vgc'; r = 0.12 }, @{ id = 914; n = 'NVIDIA Share'; r = 0.01 }, @{ id = 915; n = 'BlackCipher64.aes'; r = 0.11 }, @{ id = 916; n = 'GameMon64.des'; r = 0.06 }) }
  return $rows
}
# Get-Process: procfail(성능 카운터가 고장 난 PC)에서만 프로세스 목록을 가짜로(누적 CPU 시간 초 = 경과 시간×r×논리 코어 수), 나머지는 진짜
function Get-Process {
  [CmdletBinding()] param([Parameter(Position = 0)][string[]]$Name, [int[]]$Id)
  if ($global:gtsimScenario -eq 'procfail' -and -not $Name -and -not $Id) {
    $t = $global:gtsimSw.Elapsed.TotalSeconds; $lp = [Environment]::ProcessorCount
    foreach ($x in (SimRows)) { [pscustomobject]@{ Id = $x.id; ProcessName = ($x.n -replace '#\d+$', ''); CPU = $t * $x.r * $lp } }
    return
  }
  Microsoft.PowerShell.Management\Get-Process @PSBoundParameters
}
function Get-CimInstance {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$ClassName, [string]$Filter, [int]$OperationTimeoutSec)
  switch ($ClassName) {
    'Win32_PerfFormattedData_PerfOS_Processor' { @([pscustomobject]@{ Name = '_Total'; PercentProcessorTime = 45 }) + @(0..7 | ForEach-Object { [pscustomobject]@{ Name = [string]$_; PercentProcessorTime = $(if ($_ -eq 3) { 92 } else { 40 }) } }) }
    'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' {
      # nogame: 그래픽 엔진 성능 카운터가 없는 윈도우(1709 이전 이미지 등)
      if ($global:gtsimScenario -eq 'nogame') { throw 'sim: Invalid class' }
      [pscustomobject]@{ Name = ('pid_{0}_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D' -f $global:gtsimPid); UtilizationPercentage = $(if ($global:gtsimScenario -eq 'capped') { 45 } elseif ($global:gtsimScenario -in @('lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink')) { 40 } else { 96 }) }
      [pscustomobject]@{ Name = 'pid_1234_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D'; UtilizationPercentage = 2 }
      # 영상 인코더: bgload·procfail 은 NVIDIA 인스턴트 리플레이(914)가 8%, 게임 자신(녹화 기능)이 1%(게임이라 빠져야 함)
      if ($global:gtsimScenario -in @('bgload', 'procfail')) { [pscustomobject]@{ Name = 'pid_914_luid_0x00000000_0x0000D1A2_phys_0_eng_5_engtype_VideoEncode'; UtilizationPercentage = 8 }; [pscustomobject]@{ Name = ('pid_{0}_luid_0x00000000_0x0000D1A2_phys_0_eng_5_engtype_VideoEncode' -f $global:gtsimPid); UtilizationPercentage = 1 } }
    }
    # 프로세스별 누적 CPU 시간(100ns, 모든 코어 합)과 그 시각: 초당 r×논리 코어 수만큼 늘어 전체 CPU의 r×100% 를 쓴 것처럼 보임
    'Win32_PerfRawData_PerfProc_Process' {
      # procfail: 성능 카운터가 고장 난 PC → 프로세스 목록(Get-Process)으로 대신 셈
      if ($global:gtsimScenario -eq 'procfail') { throw 'sim: Invalid class' }
      $t = [double]$global:gtsimSw.Elapsed.Ticks; $lp = [Environment]::ProcessorCount
      foreach ($x in (SimRows)) { [pscustomobject]@{ IDProcess = $x.id; Name = $x.n; PercentProcessorTime = [uint64]($t * $x.r * $lp); Timestamp_Sys100NS = [uint64]$t } }
      [pscustomobject]@{ IDProcess = 0; Name = 'Idle'; PercentProcessorTime = [uint64]($t * $lp * 0.2); Timestamp_Sys100NS = [uint64]$t }
      [pscustomobject]@{ IDProcess = 0; Name = '_Total'; PercentProcessorTime = [uint64]($t * $lp); Timestamp_Sys100NS = [uint64]$t }
    }
    'Win32_PerfFormattedData_Counters_ProcessorInformation' { [pscustomobject]@{ Name = '_Total'; ProcessorFrequency = 2500; PercentProcessorPerformance = 176 } }
    'Win32_OperatingSystem' { [pscustomobject]@{ FreePhysicalMemory = 7000000; TotalVisibleMemorySize = 16000000 } }
    'Win32_VideoController' { [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 4060'; CurrentRefreshRate = 144; CurrentHorizontalResolution = 1920; CurrentVerticalResolution = 1080 } }
    'Win32_Processor' { [pscustomobject]@{ Name = '12th Gen Intel(R) Core(TM) i5-12400F   ' } }
    'Win32_PhysicalMemory' { [pscustomobject]@{ Capacity = 8GB }; [pscustomobject]@{ Capacity = 8GB } }
    default { $null }
  }
}
# 클립보드: 보통은 Set-Clipboard, nonv 에서는 실패시켜 clip.exe 대체 경로를 탐
function Set-Clipboard { [CmdletBinding()] param([Parameter(ValueFromPipeline = $true)]$Value) if ($global:gtsimScenario -eq 'nonv') { throw 'sim: clipboard busy' }; [IO.File]::WriteAllText($env:CLIP_OUT, [string]$Value) }
function Get-NetRoute { [CmdletBinding()] param($DestinationPrefix, $PolicyStore) [pscustomobject]@{ NextHop = '127.0.0.1'; RouteMetric = 0; ifIndex = 1 } }
function Get-NetIPInterface { [CmdletBinding()] param($InterfaceIndex, $AddressFamily) [pscustomobject]@{ InterfaceMetric = 25 } }
function Get-NetTCPConnection { [CmdletBinding()] param($OwningProcess, $State) [pscustomobject]@{ RemoteAddress = '203.0.113.10'; RemotePort = 7086 } }
# Start-Process: 윈도우 PowerShell 5.1 처럼 -RedirectStandardOutput/-Error 파일을 만들고, 배열 인수는 그대로 띄어 씀(따옴표는 직접)
function Start-Process {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$FilePath, [Parameter(Position = 1)][object[]]$ArgumentList, [string]$WindowStyle, [switch]$PassThru, [string]$Verb,
    [switch]$NoNewWindow, [string]$RedirectStandardOutput, [string]$RedirectStandardError)
  $a = @($ArgumentList | ForEach-Object { ([string]$_).Trim('"') })
  [void]$global:gtsimCalls.Add([pscustomobject]@{ file = [IO.Path]::GetFileName($FilePath); args = ($a -join ' '); nnw = [bool]$NoNewWindow; out = [bool]$RedirectStandardOutput; err = [bool]$RedirectStandardError })
  foreach ($rf in @($RedirectStandardOutput, $RedirectStandardError)) { if ($rf) { [IO.File]::WriteAllBytes($rf, [byte[]]@()) } }
  $psi = $null
  if ($FilePath -like '*PresentMon*') {
    if ($global:gtsimScenario -eq 'pmfail') { throw 'sim: blocked by antivirus' }
    $psi = New-Object Diagnostics.ProcessStartInfo 'python3'
    $psi.ArgumentList.Add((Join-Path $simDir 'fakepm.py')); foreach ($x in $a) { $psi.ArgumentList.Add($x) }
    # 진짜 PresentMon 은 표준 출력·오류가 파일이면 UTF-16 으로 씀 → 가짜는 이 경로에 그렇게 씀
    if ($a -contains '-output_stdout' -and $RedirectStandardOutput) { $psi.Environment['GTSIM_STDOUT'] = $RedirectStandardOutput }
    if ($RedirectStandardError) { $psi.Environment['GTSIM_STDERR'] = $RedirectStandardError }
  } elseif ($FilePath -like '*nvidia-smi*') {
    $psi = New-Object Diagnostics.ProcessStartInfo $FilePath
    foreach ($x in $a) { $psi.ArgumentList.Add($x) }
  } else { throw ('Start-Process not mocked: ' + $FilePath) }
  $psi.UseShellExecute = $false
  $p = [Diagnostics.Process]::Start($psi); [void]$global:gtsimProcs.Add($p)
  return $p
}

# dup: 다른 실행이 이미 잠금을 갖고 있는 상태(측정 중에 또 실행)
$holder = $null
if ($base -eq 'dup') {
  $flag = Join-Path $work 'held.flag'
  $hs = ('$m = New-Object System.Threading.Mutex($false, ''Local\pcbang_game_test_{0}''); [void]$m.WaitOne(0); [IO.File]::WriteAllText(''{1}'', ''1''); Start-Sleep -Seconds 120' -f $Scenario, $flag)
  $holder = [Diagnostics.Process]::Start((Get-Process -Id $PID).Path, @('-NoProfile', '-Command', $hs))
  $w = [Diagnostics.Stopwatch]::StartNew(); while (-not (Test-Path $flag) -and $w.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 100 }
}

$sw = [Diagnostics.Stopwatch]::StartNew()
$ErrorActionPreference = 'Continue'
$con = Join-Path $work 'console.txt'
$Error.Clear()
& $copy -NoGui -Seconds $Seconds -Delay $Delay -Seat 7 *> $con
$exitCode = $LASTEXITCODE
$sw.Stop()
# 스크립트가 조용히 넘긴 오류(try/catch·SilentlyContinue 도 $Error 에는 남음): 모의 환경 탓(리눅스·가짜 명령·일부러 낸 sim: 오류)은 빼고 남김
$errs = @($Error | ForEach-Object {
  $ln = $null; try { $ln = $_.InvocationInfo.ScriptLineNumber } catch {}
  $sc = $null; try { $sc = [IO.Path]::GetFileName($_.InvocationInfo.ScriptName) } catch {}
  [pscustomobject]@{ line = $ln; file = $sc; msg = ([string]$_.Exception.Message).Split("`n")[0].Trim() }
} | Where-Object { $_.file -eq 'game-test.ps1' -and $_.msg -notmatch '^sim: |user32|kernel32|DllNotFound|Unable to load (shared library|DLL)|GetConsoleWindow|Beep|does not support Linux|Cannot find path .*(pcbang_|PresentMon\S*\.tmp)|nvidia-smi\.exe. is not recognized|exception occurred during a Ping|TypeData "System\.Array"' })
# 이 실행이 띄운 프로세스만 정리(여러 시나리오를 동시에 돌려도 서로 건드리지 않게). 아직 살아 있던 것은 기록(측정 도구가 남으면 안 됨)
$left = @(); foreach ($p in @($global:gtsimProcs)) { try { if (-not $p.HasExited) { $left += $p.StartInfo.FileName; $p.Kill() } } catch {} }
foreach ($p in @($game, $holder)) { try { if ($p -and -not $p.HasExited) { $p.Kill() } } catch {} }
$res = Get-ChildItem (Join-Path $work 'home/Desktop') -Filter 'game-seat-7-*.txt' | Select-Object -First 1
$o = $null; $codeLen = 0; $txt = ''
if ($res) { $txt = [IO.File]::ReadAllText($res.FullName).Trim(); $codeLen = $txt.Length; $o = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($txt.Substring(9))) | ConvertFrom-Json }
$clip = ''; if (Test-Path $env:CLIP_OUT) { $clip = ([IO.File]::ReadAllText($env:CLIP_OUT)).Trim() }
# 임시 폴더에 남은 측정 파일(정리돼야 함)
$tmpLeft = @(Get-ChildItem $env:TEMP -Filter 'pcbang_*' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
$outObj = [pscustomobject]@{ scenario = $Scenario; exit = $exitCode; secs = [math]::Round($sw.Elapsed.TotalSeconds, 1); work = $work; resultFile = [bool]$res; code = $txt; codeLen = $codeLen; clipSame = ($clip -and $res -and $clip -eq $txt); console = ([IO.File]::ReadAllText($con)); calls = @($global:gtsimCalls); procsLeft = $left; tmpLeft = $tmpLeft; errors = $errs; json = $o }
$js = $outObj | ConvertTo-Json -Depth 10
if ($Out) { [IO.File]::WriteAllText($Out, $js) } else { $js }
