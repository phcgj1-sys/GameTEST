# 실전 게임 테스트 모의 실행(리눅스·맥 pwsh 7 전용): 윈도우에만 있는 명령(CIM·네트워크·Start-Process·관리자 확인)을
# 가짜로 바꾸고 game-test.ps1 전체를 콘솔 모드로 끝까지 실행해 결과 코드(JSON)를 꺼내요.
# 가짜 PresentMon(fakepm.py)·nvidia-smi(fake-nvidia-smi.py)·clip(fake-clip.sh)이 실제 시간에 맞춰 기록해요.
# 사용: pwsh -NoProfile -File tests/sim/run-sim.ps1 -Scenario basic -Seconds 20 [-Out 결과.json]
# 시나리오: basic copyvsync pause hitch away noadmin nopm pmfail pmexit nonv (check-sim.ps1 참고)
# 이름 끝에 -ps 를 붙이면(basic-ps 등) C# 대신 PowerShell 로 PresentMon 결과를 계산(두 방식 결과가 같은지 검사용)
param([string]$Script = '', [string]$Scenario = 'basic', [int]$Seconds = 20, [string]$Out = '')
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
& chmod +x (Join-Path $bin '*')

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
# 맨 앞 창 조회(user32)는 아래 가짜 FgPid 로
Patch 'function FgPid {' 'function FgPid_real {'
$copy = Join-Path $work 'game-test.ps1'
[IO.File]::WriteAllText($copy, $src, (New-Object System.Text.UTF8Encoding($true)))
if ($base -ne 'nopm') { [IO.File]::WriteAllBytes((Join-Path $work 'PresentMon-2.6.1-x64.exe'), [byte[]](1..10)) }

$env:TEMP = Join-Path $work 'temp'; $env:HOME = Join-Path $work 'home'; $env:CLIP_OUT = Join-Path $work 'clip.txt'
$env:PATH = $bin + ':' + $env:PATH; Remove-Item Env:PCB_BAT -ErrorAction SilentlyContinue
# 게임 프로세스 대신 잠자는 프로세스(그래픽 사용률·게임 서버 연결·맨 앞 창의 주인으로 씀)
$game = [Diagnostics.Process]::Start('sleep', '600')
$global:gtsimPid = $game.Id; $global:gtsimScenario = $base; $global:gtsimFg = 0; $global:gtsimProcs = New-Object System.Collections.ArrayList

# 모의 함수는 game-test.ps1 의 스크립트 범위에서 불리므로 $global: 로만 상태를 씀
function FgPid {
  $global:gtsimFg++
  # away: 3~8번째 초에 다른 창(이 pwsh)이 맨 앞
  if ($global:gtsimScenario -eq 'away' -and $global:gtsimFg -ge 3 -and $global:gtsimFg -le 8) { return $PID }
  return $global:gtsimPid
}
function Get-CimInstance {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$ClassName, [string]$Filter, [int]$OperationTimeoutSec)
  switch ($ClassName) {
    'Win32_PerfFormattedData_PerfOS_Processor' { @([pscustomobject]@{ Name = '_Total'; PercentProcessorTime = 45 }) + @(0..7 | ForEach-Object { [pscustomobject]@{ Name = [string]$_; PercentProcessorTime = $(if ($_ -eq 3) { 92 } else { 40 }) } }) }
    'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' { [pscustomobject]@{ Name = ('pid_{0}_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D' -f $global:gtsimPid); UtilizationPercentage = 96 }; [pscustomobject]@{ Name = 'pid_1234_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D'; UtilizationPercentage = 2 } }
    'Win32_PerfFormattedData_Counters_ProcessorInformation' { [pscustomobject]@{ Name = '_Total'; ProcessorFrequency = 2500; PercentProcessorPerformance = 176 } }
    'Win32_OperatingSystem' { [pscustomobject]@{ FreePhysicalMemory = 7000000; TotalVisibleMemorySize = 16000000 } }
    'Win32_VideoController' { [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 4060'; CurrentRefreshRate = 144; CurrentHorizontalResolution = 1920; CurrentVerticalResolution = 1080 } }
    'Win32_Processor' { [pscustomobject]@{ Name = '12th Gen Intel(R) Core(TM) i5-12400F   ' } }
    'Win32_PhysicalMemory' { [pscustomobject]@{ Capacity = 8GB }; [pscustomobject]@{ Capacity = 8GB } }
    default { $null }
  }
}
# 인터넷에서 PresentMon 을 받지 않게(nopm: 내려받기 실패)
function Invoke-RestMethod { [CmdletBinding()] param($Uri, $TimeoutSec, $Headers) throw 'sim: no network' }
function Invoke-WebRequest { [CmdletBinding()] param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec) throw 'sim: no network' }
# 클립보드: 보통은 Set-Clipboard, nonv 에서는 실패시켜 clip.exe 대체 경로를 탐
function Set-Clipboard { [CmdletBinding()] param([Parameter(ValueFromPipeline = $true)]$Value) if ($global:gtsimScenario -eq 'nonv') { throw 'sim: clipboard busy' }; [IO.File]::WriteAllText($env:CLIP_OUT, [string]$Value) }
function Get-NetRoute { [CmdletBinding()] param($DestinationPrefix, $PolicyStore) [pscustomobject]@{ NextHop = '127.0.0.1'; RouteMetric = 0; ifIndex = 1 } }
function Get-NetIPInterface { [CmdletBinding()] param($InterfaceIndex, $AddressFamily) [pscustomobject]@{ InterfaceMetric = 25 } }
function Get-NetTCPConnection { [CmdletBinding()] param($OwningProcess, $State) [pscustomobject]@{ RemoteAddress = '203.0.113.10'; RemotePort = 7086 } }
function Start-Process {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$FilePath, [Parameter(Position = 1)][object[]]$ArgumentList, [string]$WindowStyle, [switch]$PassThru, [string]$Verb)
  $a = @($ArgumentList | ForEach-Object { ([string]$_).Trim('"') })
  $psi = $null
  if ($FilePath -like '*PresentMon*') {
    if ($global:gtsimScenario -eq 'pmfail') { throw 'sim: blocked by antivirus' }
    $o = $a[[array]::IndexOf($a, '-output_file') + 1]; $secs = $a[[array]::IndexOf($a, '-timed') + 1]
    $psi = New-Object Diagnostics.ProcessStartInfo 'python3'
    foreach ($x in @((Join-Path $simDir 'fakepm.py'), $o, $secs, $global:gtsimScenario, $global:gtsimPid)) { $psi.ArgumentList.Add([string]$x) }
  } elseif ($FilePath -like '*nvidia-smi*') {
    $psi = New-Object Diagnostics.ProcessStartInfo $FilePath
    foreach ($x in $a) { $psi.ArgumentList.Add($x) }
  } else { throw ('Start-Process not mocked: ' + $FilePath) }
  $psi.UseShellExecute = $false
  $p = [Diagnostics.Process]::Start($psi); [void]$global:gtsimProcs.Add($p)
  return $p
}

$sw = [Diagnostics.Stopwatch]::StartNew()
$ErrorActionPreference = 'Continue'
$con = Join-Path $work 'console.txt'
& $copy -NoGui -Seconds $Seconds -Delay 0 -Seat 7 *> $con
$exitCode = $LASTEXITCODE
$sw.Stop()
# 이 실행이 띄운 프로세스만 정리(여러 시나리오를 동시에 돌려도 서로 건드리지 않게)
foreach ($p in @($global:gtsimProcs) + @($game)) { try { if (-not $p.HasExited) { $p.Kill() } } catch {} }
$res = Get-ChildItem (Join-Path $work 'home/Desktop') -Filter 'game-seat-7-*.txt' | Select-Object -First 1
$o = $null; $codeLen = 0
if ($res) { $txt = [IO.File]::ReadAllText($res.FullName).Trim(); $codeLen = $txt.Length; $o = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($txt.Substring(9))) | ConvertFrom-Json }
$clip = ''; if (Test-Path $env:CLIP_OUT) { $clip = ([IO.File]::ReadAllText($env:CLIP_OUT)).Trim() }
$outObj = [pscustomobject]@{ scenario = $Scenario; exit = $exitCode; secs = [math]::Round($sw.Elapsed.TotalSeconds, 1); work = $work; resultFile = [bool]$res; code = $txt; fast = [bool]('PcbPm' -as [type]); codeLen = $codeLen; clipSame = ($clip -and $res -and $clip -eq $txt); console = ([IO.File]::ReadAllText($con)); json = $o }
$js = $outObj | ConvertTo-Json -Depth 10
if ($Out) { [IO.File]::WriteAllText($Out, $js) } else { $js }
