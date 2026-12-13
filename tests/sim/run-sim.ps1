# 실전 게임 테스트 모의 실행(리눅스·맥 pwsh 7 전용): 윈도우에만 있는 명령(CIM·네트워크·Start-Process·관리자 확인)을
# 가짜로 바꾸고 game-test.ps1 전체를 콘솔 모드로 끝까지 실행해 결과 코드(JSON)를 꺼내요.
# 가짜 PresentMon(fakepm.py)·nvidia-smi(fake-nvidia-smi.py)·clip(fake-clip.sh)이 실제 시간에 맞춰 기록해요.
# 사용: pwsh -NoProfile -File tests/sim/run-sim.ps1 -Scenario basic -Seconds 20 [-Out 결과.json]
# 시나리오: basic copyvsync pause hitch longfreeze capped away legacy noadmin nopm pmfail pmexit nonv dup (check-sim.ps1 참고)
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
if ($base -ne 'nopm') { Copy-Item (Join-Path $simDir 'fakepm.py') (Join-Path $work 'PresentMon-2.6.1-x64.exe') }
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

# 모의 함수는 game-test.ps1 의 스크립트 범위에서 불리므로 $global: 로만 상태를 씀
function FgPid {
  $global:gtsimFg++
  # away: 3~8번째 초에 다른 창(이 pwsh)이 맨 앞
  if ($global:gtsimScenario -eq 'away' -and $global:gtsimFg -ge 3 -and $global:gtsimFg -le 8) { return $PID }
  return $global:gtsimPid
}
function NetGet { param($url, $file, $timeoutS) throw 'sim: no network' }
function Get-CimInstance {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$ClassName, [string]$Filter, [int]$OperationTimeoutSec)
  switch ($ClassName) {
    'Win32_PerfFormattedData_PerfOS_Processor' { @([pscustomobject]@{ Name = '_Total'; PercentProcessorTime = 45 }) + @(0..7 | ForEach-Object { [pscustomobject]@{ Name = [string]$_; PercentProcessorTime = $(if ($_ -eq 3) { 92 } else { 40 }) } }) }
    'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' { [pscustomobject]@{ Name = ('pid_{0}_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D' -f $global:gtsimPid); UtilizationPercentage = $(if ($global:gtsimScenario -eq 'capped') { 45 } else { 96 }) }; [pscustomobject]@{ Name = 'pid_1234_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D'; UtilizationPercentage = 2 } }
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
& $copy -NoGui -Seconds $Seconds -Delay $Delay -Seat 7 *> $con
$exitCode = $LASTEXITCODE
$sw.Stop()
# 이 실행이 띄운 프로세스만 정리(여러 시나리오를 동시에 돌려도 서로 건드리지 않게). 아직 살아 있던 것은 기록(측정 도구가 남으면 안 됨)
$left = @(); foreach ($p in @($global:gtsimProcs)) { try { if (-not $p.HasExited) { $left += $p.StartInfo.FileName; $p.Kill() } } catch {} }
foreach ($p in @($game, $holder)) { try { if ($p -and -not $p.HasExited) { $p.Kill() } } catch {} }
$res = Get-ChildItem (Join-Path $work 'home/Desktop') -Filter 'game-seat-7-*.txt' | Select-Object -First 1
$o = $null; $codeLen = 0; $txt = ''
if ($res) { $txt = [IO.File]::ReadAllText($res.FullName).Trim(); $codeLen = $txt.Length; $o = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($txt.Substring(9))) | ConvertFrom-Json }
$clip = ''; if (Test-Path $env:CLIP_OUT) { $clip = ([IO.File]::ReadAllText($env:CLIP_OUT)).Trim() }
# 임시 폴더에 남은 측정 파일(정리돼야 함)
$tmpLeft = @(Get-ChildItem $env:TEMP -Filter 'pcbang_*' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
$outObj = [pscustomobject]@{ scenario = $Scenario; exit = $exitCode; secs = [math]::Round($sw.Elapsed.TotalSeconds, 1); work = $work; resultFile = [bool]$res; code = $txt; codeLen = $codeLen; clipSame = ($clip -and $res -and $clip -eq $txt); console = ([IO.File]::ReadAllText($con)); calls = @($global:gtsimCalls); procsLeft = $left; tmpLeft = $tmpLeft; json = $o }
$js = $outObj | ConvertTo-Json -Depth 10
if ($Out) { [IO.File]::WriteAllText($Out, $js) } else { $js }
