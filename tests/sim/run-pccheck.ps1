# PC 점검 프로그램 모의 실행(리눅스·맥 pwsh 7 전용): 윈도우에만 있는 명령(CIM·레지스트리·서비스·네트워크·핑·모니터 목록)을
# 가짜로 바꾸고 pc-check.ps1 전체를 콘솔 모드로 끝까지 실행해 결과 코드(JSON)와 숨은 오류($Error)를 꺼내요.
# 사용: pwsh -NoProfile -File tests/sim/run-pccheck.ps1 -Scenario basic [-Out 결과.json]
# 시나리오: basic(손볼 곳 여러 개·성능 카운터로 CPU 많이 쓰는 프로그램) good(정상·Get-Process 로 대신)
#   diskless(노하드·iSCSI·내장 그래픽 단자·보안 부팅/TPM 꺼짐·외부 핑만 막힘)
#   amd(라데온·nvidia-smi 없음·게이트웨이 불안정·외부 인터넷 끊김·100Mbps·윈도우 10 구버전·XMP 없는 DDR5·같은 이름 그래픽 키 2개)
#   laptop(노트북: 내장 화면은 내장 그래픽 연결이 정상·와이파이)
param([string]$Script = '', [string]$Scenario = 'basic', [string]$Out = '')
$ErrorActionPreference = 'Stop'
$simDir = $PSScriptRoot
if (-not $Script) { $Script = Join-Path $simDir '../../pc-check.ps1' }
$work = Join-Path ([IO.Path]::GetTempPath()) ('pcsim_' + $Scenario + '_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$bin = Join-Path $work 'bin'; $share = Join-Path $work 'share'
New-Item -ItemType Directory -Path $work, $bin, $share, (Join-Path $work 'home/Desktop'), (Join-Path $work 'win') -Force | Out-Null
# 검사(check-sim)가 시간 초과로 이 실행을 강제로 끝내도 작업 폴더를 지울 수 있게 경로를 남김. 오류로 끝나도 맨 끝 finally 에서 지움
if ($Out) { [IO.File]::WriteAllText($Out + '.work', $work) }
try {
if ($Scenario -ne 'amd') { Copy-Item (Join-Path $simDir 'fake-nvidia-smi.py') (Join-Path $bin 'nvidia-smi.exe') }
Copy-Item (Join-Path $simDir 'fake-clip.sh') (Join-Path $bin 'clip.exe')
& chmod +x (Join-Path $bin '*')

$src = [IO.File]::ReadAllText($Script)
function Patch([string]$old, [string]$new) {
  if (-not $script:src.Contains($old)) { throw ('patch target not found: ' + $old.Substring(0, [math]::Min(60, $old.Length))) }
  $script:src = $script:src.Replace($old, $new)
}
Patch '[System.Drawing.FontStyle]::Bold' "'Bold'"
# 핑·DNS·TCP·모니터 목록(user32)은 가짜 객체로(줄 수는 그대로)
Patch '$pinger = New-Object System.Net.NetworkInformation.Ping' '$pinger = $global:pcsimPinger'
Patch '[System.Net.Dns]::GetHostAddressesAsync($h[1])' '(& $global:pcsimDns $h[1])'
Patch '$c.ConnectAsync($ip, 443)' '$c.ConnectAsync($ip, $global:pcsimPort)'
Patch 'foreach ($ln in [PcbDisp]::List())' 'foreach ($ln in $global:pcsimDisp)'
# 공유 폴더 시간 초과 때 프로세스를 끝내 버리면 모의 실행 결과를 못 남김
Patch 'if ($timedOutJobs) { [Environment]::Exit(0) }' 'if ($timedOutJobs) { exit 0 }'
# 한 번에 하나만 실행(뮤텍스): 시나리오를 동시에 돌릴 수 있게 이름을 시나리오별로
Patch "'Local\pcbang_pc_check'" ("'Local\pcbang_pc_check_" + $Scenario + "'")
$copy = Join-Path $work 'pc-check.ps1'
[IO.File]::WriteAllText($copy, $src, (New-Object System.Text.UTF8Encoding($true)))

$env:HOME = Join-Path $work 'home'; $env:CLIP_OUT = Join-Path $work 'clip.txt'; $env:windir = Join-Path $work 'win'; $env:ProgramFiles = Join-Path $work 'pf'
$env:COMPUTERNAME = 'PC-007'; $env:PATH = $bin + ':' + $env:PATH; Remove-Item Env:PCB_BAT -ErrorAction SilentlyContinue
$S = $Scenario

# ---------- 시나리오별 가짜 PC ----------
$now = Get-Date
$cpuName = 'Intel(R) Core(TM) i5-14400F'; $board = @('ASUSTeK COMPUTER INC.', 'PRIME B760M-A D4')
$gpuName = 'NVIDIA GeForce RTX 4060'; $drvDate = $now.AddDays(-500); $drvVer = '32.0.15.6603'
$disp = @('\\.\DISPLAY1|NVIDIA GeForce RTX 4060|1920|1080|60|144|165|1|\\?\DISPLAY#SAM7123#5&1a2b3c&0&UID4352#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}|Generic PnP Monitor')
$ram = @(@{ Capacity = 8GB; Speed = 3200; ConfiguredClockSpeed = 2133; PartNumber = 'F4-3200C16-8GVKB   ' }, @{ Capacity = 8GB; Speed = 3200; ConfiguredClockSpeed = 2133; PartNumber = 'F4-3200C16-8GVKB   ' })
$plan = '전원 구성표 GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (균형 조정)'
$cFree = 40GB; $phys = @(@{ FriendlyName = 'Samsung SSD 980 1TB'; MediaType = 4; BusType = 17; HealthStatus = 0; OperationalStatus = @(2); Size = 1000GB })
$reg = @{ mouseSpeed = '1'; reboot = $true; secureBoot = 1 }
$gwLossEvery = 0; $gwRtt = 1
$gpu2 = $null; $gpuPnp = $null; $gpuKeys = @(@('0000', $gpuName, 8GB))
$monId = @('SAM', 'LS24AG32', '7123', 'DISPLAY\SAM7123\5&1a2b3c&0&UID4352_0'); $conn = 10
$osRow = @{ BuildNumber = '22631'; Caption = 'Microsoft Windows 11 Pro' }; $tpmOk = $true
$extPing = $true; $dnsOk = $true; $nic = @{ Name = 'Realtek PCIe GbE Family Controller'; Speed = 1000000000; AdapterTypeID = 0 }
# 성능 카운터(프로세스별 CPU 시간): 이름(앞), 이름(뒤), PID, 코어 몇 개 분량. 없으면 클래스 없음 → Get-Process 로 대신
$perf = $null
if ($S -eq 'basic') {
  # MsMpEng 는 서비스라 Get-Process 로는 안 보임(관리자 권한 없이). svchost→notepad 는 PID 재사용, _Total·Idle·자기 자신은 빠져야 함
  $perf = @(@('_Total', '_Total', 0, 3.0), @('Idle', 'Idle', 0, 2.0), @('xmrig', 'xmrig', 1001, 0.40), @('chrome', 'chrome', 1002, 0.01), @('chrome#1', 'chrome#1', 1003, 0.01), @('MsMpEng', 'MsMpEng', 1004, 0.06), @('pwsh', 'pwsh', $PID, 0.9), @('svchost', 'notepad', 2000, 0.8))
}
if ($S -eq 'good') {
  $cpuName = 'AMD Ryzen 5 7500F 6-Core Processor'; $board = @('Micro-Star International Co., Ltd.', 'PRO B650M-A WIFI (MS-7E26)'); $drvDate = $now.AddDays(-30)
  $disp = @('\\.\DISPLAY1|NVIDIA GeForce RTX 4060|1920|1080|144|144|165|1|\\?\DISPLAY#SAM7123#5&1a2b3c&0&UID4352#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}|Generic PnP Monitor')
  $ram = @(@{ Capacity = 16GB; Speed = 4800; ConfiguredClockSpeed = 6000; PartNumber = 'F5-6000J3038F16G' }, @{ Capacity = 16GB; Speed = 4800; ConfiguredClockSpeed = 6000; PartNumber = 'F5-6000J3038F16G' })
  $plan = 'Power Scheme GUID: 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c  (High performance)'; $cFree = 300GB; $reg = @{ mouseSpeed = '0'; reboot = $false; secureBoot = 1 }
}
if ($S -eq 'diskless') {
  $phys = @(@{ FriendlyName = 'CCBoot iSCSI Disk'; MediaType = 0; BusType = 9; HealthStatus = 0; OperationalStatus = @(2); Size = 120GB }); $cFree = 6GB
  # 모니터를 메인보드(내장 그래픽) HDMI 에 꽂음 · BIOS 초기화로 보안 부팅·TPM 꺼짐 · 매장 방화벽이 외부 핑만 막음
  $gpu2 = 'Intel(R) UHD Graphics 730'; $conn = 5
  $disp = @('\\.\DISPLAY1|Intel(R) UHD Graphics 730|1920|1080|60|60|60|1|\\?\DISPLAY#SAM7123#5&1a2b3c&0&UID4352#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}|Generic PnP Monitor')
  $reg.secureBoot = 0; $tpmOk = $false; $extPing = $false
}
if ($S -eq 'amd') {
  $gpuName = 'AMD Radeon RX 7600'; $drvVer = '31.0.24027.1012'; $drvDate = $now.AddDays(-60)
  $disp = @('\\.\DISPLAY1|AMD Radeon RX 7600|2560|1440|165|165|165|1|\\?\DISPLAY#GSM5BBF#5&2b3c4d&0&UID4353#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}|Generic PnP Monitor')
  $gwLossEvery = 4; $gwRtt = 9; $reg = @{ mouseSpeed = '0'; reboot = $false; secureBoot = $null }
  # 그래픽 키가 같은 이름으로 2개(예전 카드 키가 남음): 이 장치는 0000(8GB), 0001 은 남은 키(16GB)
  $gpuPnp = 'PCI\VEN_1002&DEV_7480&SUBSYS_0E361002&REV_CF\6&1F2E3D4C&0&00000019'; $gpuKeys = @(@('0000', $gpuName, 8GB), @('0001', $gpuName, 16GB))
  # XMP 없는 삼성 DDR5-5600 이 CPU 규격 속도 4800 으로(정상) · 윈도우 10 1909 · 외부 인터넷 끊김 · 100Mbps 연결
  $board = @('ASUSTeK COMPUTER INC.', 'PRIME B760M-A WIFI')
  $ram = @(@{ Capacity = 16GB; Speed = 5600; ConfiguredClockSpeed = 4800; PartNumber = 'M323R2GA3DB0-CWMOD' }, @{ Capacity = 16GB; Speed = 5600; ConfiguredClockSpeed = 4800; PartNumber = 'M323R2GA3DB0-CWMOD' })
  $osRow = @{ BuildNumber = '18363'; Caption = 'Microsoft Windows 10 Pro' }
  $extPing = $false; $dnsOk = $false; $nic.Speed = 100000000; $conn = 10
  $monId = @('GSM', '27GP850', '5BBF', 'DISPLAY\GSM5BBF\5&2b3c4d&0&UID4353_0')
}
if ($S -eq 'laptop') {
  # 노트북: 내장 화면(eDP)은 원래 내장 그래픽에 연결(게임은 외장 그래픽이 그림) → '메인보드 단자' 경고 없어야 함. 와이파이 연결
  $cpuName = 'Intel(R) Core(TM) i7-13700H'; $board = @('LENOVO', 'LNVNB161216'); $drvDate = $now.AddDays(-30)
  $gpuName = 'NVIDIA GeForce RTX 4060 Laptop GPU'; $gpu2 = 'Intel(R) Iris(R) Xe Graphics'; $gpuKeys = @(@('0000', $gpuName, 8GB))
  $disp = @('\\.\DISPLAY1|Intel(R) Iris(R) Xe Graphics|2560|1600|165|165|165|1|\\?\DISPLAY#BOE0B66#4&2c3d4e&0&UID8388688#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}|Generic PnP Monitor')
  $monId = @('BOE', '', '0B66', 'DISPLAY\BOE0B66\4&2c3d4e&0&UID8388688_0'); $conn = 2147483648
  $ram = @(@{ Capacity = 16GB; Speed = 5600; ConfiguredClockSpeed = 5200; PartNumber = 'M425R2GA3BB0-CWMOD' }, @{ Capacity = 16GB; Speed = 5600; ConfiguredClockSpeed = 5200; PartNumber = 'M425R2GA3BB0-CWMOD' })
  $plan = 'Power Scheme GUID: 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c  (High performance)'; $cFree = 300GB; $reg = @{ mouseSpeed = '0'; reboot = $false; secureBoot = 1 }
  $nic = @{ Name = 'Intel(R) Wi-Fi 6E AX211 160MHz'; Speed = 1201000000; AdapterTypeID = 9 }
}
$global:pcsimDisp = $disp

function global:U16A([string]$t) { [uint16[]](@([int[]][char[]]$t) + @(0, 0)) }
$global:pcsimCim = @{
  'Win32_Processor' = @([pscustomobject]@{ Name = $cpuName + '   '; NumberOfCores = 10; NumberOfLogicalProcessors = 16; MaxClockSpeed = 2500; LoadPercentage = 9 })
  'Win32_BaseBoard' = @([pscustomobject]@{ Manufacturer = $board[0]; Product = $board[1] })
  'Win32_VideoController' = @(@([pscustomobject]@{ Name = $gpuName; PNPDeviceID = $gpuPnp; AdapterRAM = 4293918720; DriverVersion = $drvVer; DriverDate = $drvDate; CurrentRefreshRate = [int]($disp[0].Split('|')[4]); CurrentHorizontalResolution = [int]($disp[0].Split('|')[2]); CurrentVerticalResolution = [int]($disp[0].Split('|')[3]) }) + @($(if ($gpu2) { [pscustomobject]@{ Name = $gpu2; PNPDeviceID = $null; AdapterRAM = 1GB; DriverVersion = '31.0.101.5186'; DriverDate = $drvDate; CurrentRefreshRate = [int]($disp[0].Split('|')[4]); CurrentHorizontalResolution = [int]($disp[0].Split('|')[2]); CurrentVerticalResolution = [int]($disp[0].Split('|')[3]) } })))
  'WmiMonitorID' = @([pscustomobject]@{ ManufacturerName = (U16A $monId[0]); UserFriendlyName = (U16A $monId[1]); ProductCodeID = (U16A $monId[2]); InstanceName = $monId[3] })
  'WmiMonitorConnectionParams' = @([pscustomobject]@{ InstanceName = $monId[3]; VideoOutputTechnology = [uint32]$conn })
  'Win32_PhysicalMemory' = @($ram | ForEach-Object { [pscustomobject]$_ })
  'Win32_ComputerSystem' = @([pscustomobject]@{ TotalPhysicalMemory = 16GB })
  'Win32_OperatingSystem' = @([pscustomobject]@{ BuildNumber = $osRow.BuildNumber; Caption = $osRow.Caption; OSArchitecture = '64비트'; LastBootUpTime = $now.AddHours(-30); TotalVisibleMemorySize = 16000000; FreePhysicalMemory = 6000000 })
  'MSFT_PhysicalDisk' = @($phys | ForEach-Object { [pscustomobject]$_ })
  'Win32_Tpm' = @($(if ($tpmOk) { [pscustomobject]@{ SpecVersion = '2.0, 0, 1.59' } }))
  'Win32_DeviceGuard' = @([pscustomobject]@{ SecurityServicesRunning = @(0) })
  'Win32_PointingDevice' = @([pscustomobject]@{ PNPDeviceID = 'HID\VID_046D&PID_C092&MI_00\7&2D1F0B3&0&0000'; Name = 'HID 규격 마우스' })
  'Win32_Keyboard' = @([pscustomobject]@{ PNPDeviceID = 'HID\VID_3434&PID_0281&MI_00\7&11AA22&0&0000'; Name = 'HID 키보드 장치' })
  'Win32_SoundDevice' = @([pscustomobject]@{ Name = 'Realtek(R) Audio' }, [pscustomobject]@{ Name = 'NVIDIA High Definition Audio' })
  'Win32_NetworkAdapterConfiguration' = @([pscustomobject]@{ Index = 7; InterfaceIndex = 12; IPEnabled = $true; DefaultIPGateway = @('127.0.0.1') })
  'Win32_NetworkAdapter' = @([pscustomobject]$nic)
  'Win32_PageFileUsage' = @($(if ($S -ne 'diskless') { [pscustomobject]@{ Name = 'C:\pagefile.sys'; AllocatedBaseSize = 16384 } }))
}
$global:pcsimCFree = $cFree
$global:pcsimPerf = $perf; $global:pcsimPerfN = 0
function Get-CimInstance {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$ClassName, [string]$Namespace, [string]$Filter, [int]$OperationTimeoutSec)
  if ($ClassName -eq 'Win32_LogicalDisk') {
    $c = [pscustomobject]@{ DeviceID = 'C:'; DriveType = 3; Size = 500GB; FreeSpace = $global:pcsimCFree }
    $d = [pscustomobject]@{ DeviceID = 'D:'; DriveType = 3; Size = 1000GB; FreeSpace = 700GB }
    if ($Filter -match "DeviceID='C:'") { return $c }
    return @($c, $d)
  }
  if ($ClassName -eq 'Win32_PerfFormattedData_PerfOS_Processor') { return }
  if ($ClassName -eq 'Win32_PerfRawData_PerfProc_Process' -and $global:pcsimPerf) {
    # 두 번 읽음(2초 사이): CPU 시간·시각 모두 100ns 단위
    $k = [math]::Min($global:pcsimPerfN, 1); $global:pcsimPerfN++
    $dY = 20000000.0; $ts = 133000000000000000.0 + $k * $dY; $lp = [Environment]::ProcessorCount
    foreach ($p in $global:pcsimPerf) { [pscustomobject]@{ Name = $p[$k]; IDProcess = [uint32]$p[2]; PercentProcessorTime = [uint64](1e9 + $k * $p[3] * $lp * $dY); Timestamp_Sys100NS = [uint64]$ts } }
    return
  }
  if ($global:pcsimCim.ContainsKey($ClassName)) { return $global:pcsimCim[$ClassName] }
  # 그 밖(WmiMonitorListedSupportedSourceModes·Win32_PnPEntity·Win32_DiskDrive 등)은 없는 것으로
  $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new([System.Exception]::new('sim: no class ' + $ClassName), 'NoClass', 'ObjectNotFound', $ClassName))
}
# 레지스트리(그래픽카드 VRAM·보안 부팅·메모리 무결성·게임 모드·HAGS·마우스)
$gpuKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
$global:pcsimReg = @{
  'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' = [pscustomobject]@{ HwSchMode = 2 }
  'HKCU:\Control Panel\Mouse' = [pscustomobject]@{ MouseSpeed = $reg.mouseSpeed; MouseSensitivity = '10' }
  'HKCU:\Software\Microsoft\GameBar' = [pscustomobject]@{ AllowAutoGameMode = 1 }
}
foreach ($gk in $gpuKeys) { $global:pcsimReg[($gpuKey + '\' + $gk[0])] = [pscustomobject]@{ DriverDesc = $gk[1]; 'HardwareInformation.qwMemorySize' = [BitConverter]::GetBytes([uint64]$gk[2]) } }
# 장치 ID → 드라이버 키(그래픽 클래스\0000)
if ($gpuPnp) { $global:pcsimReg[('HKLM:\SYSTEM\CurrentControlSet\Enum\' + $gpuPnp)] = [pscustomobject]@{ Driver = '{4d36e968-e325-11ce-bfc1-08002be10318}\0000' } }
$global:pcsimGpuSubs = @($gpuKeys | ForEach-Object { $gpuKey + '\' + $_[0] })
if ($null -ne $reg.secureBoot) { $global:pcsimReg['HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'] = [pscustomobject]@{ UEFISecureBootEnabled = $reg.secureBoot } }
if ($S -eq 'basic') { $global:pcsimReg['HKLM:\SYSTEM\CurrentControlSet\Control'] = [pscustomobject]@{ SystemStartOptions = ' NOEXECUTE=OPTIN  TESTSIGNING' } }
$global:pcsimKeys = @{ 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' = $reg.reboot }
$global:pcsimGpuKey = $gpuKey
function Get-ChildItem {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$Path, [string]$Filter, [string]$LiteralPath, [switch]$Recurse, [switch]$File, [switch]$Directory)
  if ($Path -like 'HKLM:*') { if ($Path -eq $global:pcsimGpuKey) { foreach ($sk in $global:pcsimGpuSubs) { [pscustomobject]@{ PSPath = $sk } } }; return }
  Microsoft.PowerShell.Management\Get-ChildItem @PSBoundParameters
}
function Get-ItemProperty {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$Path, [string]$LiteralPath)
  $p = $(if ($LiteralPath) { $LiteralPath } else { $Path })
  if ($global:pcsimReg.ContainsKey($p)) { return $global:pcsimReg[$p] }
  $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new([System.Exception]::new('sim: no key ' + $p), 'NoKey', 'ObjectNotFound', $p))
}
function Test-Path {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$Path, [string]$LiteralPath, [string]$PathType)
  $p = $(if ($LiteralPath) { $LiteralPath } else { $Path })
  if ($p -like 'HKLM:*' -or $p -like 'HKCU:*') { return [bool]$global:pcsimKeys[$p] }
  Microsoft.PowerShell.Management\Test-Path @PSBoundParameters
}
function Get-Service {
  [CmdletBinding()] param([Parameter(Position = 0)][string]$Name)
  if ($Name -eq 'vgc') { return [pscustomobject]@{ Name = 'vgc'; Status = 'Running'; StartType = 'Manual' } }
  if ($Name -eq 'wuauserv') { return [pscustomobject]@{ Name = 'wuauserv'; Status = 'Stopped'; StartType = 'Disabled' } }
}
# ---------- 오류 기록·게임 로그(10단계) ----------
# 이벤트 로그: 원본·번호·수준·시각·값(Properties)·EventData(ToXml). basic 블루스크린 0x116·그래픽 멈춤·배그 그래픽 드라이버 꺼짐·배틀아이 서비스 실패,
#  diskless 노하드 연결 오류·FC 온라인 파일 못 읽음·기록은 2시간 전부터(재부팅으로 지워짐), amd 이벤트 로그 못 읽음, 그 밖은 기록 없음
$env:LOCALAPPDATA = Join-Path $work 'la'; $env:ProgramData = Join-Path $work 'pd'; $env:APPDATA = Join-Path $work 'ad'; $env:USERPROFILE = Join-Path $work 'home'
function global:SimEv($prov, [int]$id, [int]$lv, [double]$hAgo, [object[]]$props, $named) {
  $e = [pscustomobject]@{ ProviderName = $prov; Id = $id; Level = $lv; TimeCreated = (Get-Date).AddHours(-$hAgo); Properties = @($props | ForEach-Object { [pscustomobject]@{ Value = $_ } }) }
  $x = '<Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event"><EventData>' + ((@($(if ($named) { $named.Keys | ForEach-Object { '<Data Name="' + $_ + '">' + [Security.SecurityElement]::Escape([string]$named[$_]) + '</Data>' } } else { $props | ForEach-Object { '<Data>' + [Security.SecurityElement]::Escape([string]$_) + '</Data>' } }))) -join '') + '</EventData></Event>'
  $e | Add-Member -MemberType ScriptMethod -Name ToXml -Value ([scriptblock]::Create("'" + $x.Replace("'", "''") + "'")) -PassThru
}
$global:pcsimEv = @{ System = @(); Application = @() }; $global:pcsimEvOldH = 24 * 40; $global:pcsimEvFail = $false
if ($S -eq 'basic') {
  $global:pcsimEv.System = @(
    (SimEv 'Microsoft-Windows-Kernel-Power' 41 1 5 @(278, 0, 0, 0, 0) ([ordered]@{ BugcheckCode = '278'; BugcheckParameter1 = '0xffffd1' })),
    (SimEv 'Microsoft-Windows-Kernel-Power' 41 1 50 @(278, 0, 0, 0, 0) ([ordered]@{ BugcheckCode = '278'; BugcheckParameter1 = '0xffffd1' })),
    (SimEv 'Microsoft-Windows-Kernel-Power' 41 1 80 @(0) ([ordered]@{ BugcheckCode = '0'; BugcheckParameter1 = '0x0' })),
    (SimEv 'Microsoft-Windows-WER-SystemErrorReporting' 1001 2 5 @('0x00000116 (0xffffd10c, 0xfffff806, 0x00000000, 0x0000000d)', 'C:\Windows\Minidump\121424-1.dmp', '1') $null),
    (SimEv 'EventLog' 6008 2 80 @('오후 3:01:02', '2026-12-10') $null),
    (SimEv 'Display' 4101 3 6 @('nvlddmkm', '') $null), (SimEv 'Display' 4101 3 30 @('nvlddmkm', '') $null),
    (SimEv 'nvlddmkm' 153 2 6 @('\Device\Video3', '') $null),
    (SimEv 'Microsoft-Windows-WHEA-Logger' 19 3 20 @(1) $null),
    (SimEv 'Service Control Manager' 7000 2 10 @('BEService', '%%1275') $null),
    (SimEv 'Microsoft-Windows-Kernel-General' 1 4 3 @() $null))
  $global:pcsimEv.Application = @(
    (SimEv 'Application Error' 1000 2 6 @('TslGame.exe', '1.0.0.1', '6700', 'nvwgf2umx.dll', '32.0.15.6603', '6700', 'c0000005', '0000000000a1b2c3', '1f2c', '01db', 'C:\Program Files (x86)\Steam\steamapps\common\PUBG\TslGame\Binaries\Win64\TslGame.exe', 'C:\WINDOWS\System32\DriverStore\FileRepository\nv_dispi.inf_amd64\nvwgf2umx.dll', 'abcd') $null),
    (SimEv 'Application Error' 1000 2 30 @('TslGame.exe', '1.0.0.1', '6700', 'nvwgf2umx.dll', '32.0.15.6603', '6700', 'c0000005', '0000000000a1b2c4', '1f2c', '01db', 'C:\Program Files (x86)\Steam\steamapps\common\PUBG\TslGame\Binaries\Win64\TslGame.exe', 'C:\WINDOWS\System32\nvwgf2umx.dll', 'abcd') $null),
    (SimEv 'Application Error' 1000 2 40 @('notepad.exe', '10.0', '0', 'ntdll.dll', '10.0', '0', 'c0000374', '0', '0', '0', 'C:\Windows\notepad.exe', 'C:\Windows\SYSTEM32\ntdll.dll', 'x') $null),
    (SimEv 'Windows Error Reporting' 1001 4 6 @('0', '5', 'LiveKernelEvent', '사용할 수 없음', '0', '141', 'ffffd10c', '0') $null))
}
if ($S -eq 'diskless') {
  $global:pcsimEvOldH = 2
  $global:pcsimEv.System = @((SimEv 'iScsiPrt' 20 2 1 @() $null), (SimEv 'iScsiPrt' 20 2 1.2 @() $null), (SimEv 'iScsiPrt' 9 2 1.5 @() $null))
  $global:pcsimEv.Application = @((SimEv 'Application Error' 1000 2 1 @('fczf.exe', '1.0', '0', 'fczf.exe', '1.0', '0', 'c0000006', '0', '0', '0', 'C:\Nexon\FC Online\fczf.exe', 'C:\Nexon\FC Online\fczf.exe', 'x') $null))
}
if ($S -eq 'amd') { $global:pcsimEvFail = $true }
function Get-WinEvent {
  [CmdletBinding()] param([string]$LogName, [string]$FilterXPath, [int64]$MaxEvents, [switch]$Oldest)
  if ($global:pcsimEvFail) { $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new([System.Exception]::new('sim: log not readable'), 'LogUnavailable', 'ReadError', $LogName)) }
  if ($Oldest) { return [pscustomobject]@{ TimeCreated = (Get-Date).AddHours(-$global:pcsimEvOldH) } }
  $l = @($global:pcsimEv[$LogName])
  if ($FilterXPath) { $ps = @([regex]::Matches($FilterXPath, "Provider\[@Name='([^']+)'\]") | ForEach-Object { $_.Groups[1].Value }); $l = @($l | Where-Object { $ps -contains $_.ProviderName }) }
  if (-not $l.Count) { $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new([System.Exception]::new('sim: no events'), 'NoMatchingEventsFound', 'ObjectNotFound', $LogName)) }
  $l | Sort-Object TimeCreated -Descending
}
# 게임 로그·크래시 폴더·덤프(헤더만 맞춘 작은 파일)
function global:SimFile([string]$p, $content, [switch]$Utf16) {
  New-Item -ItemType Directory -Path (Split-Path $p) -Force | Out-Null
  if ($content -is [byte[]]) { [IO.File]::WriteAllBytes($p, $content) } elseif ($Utf16) { [IO.File]::WriteAllText($p, [string]$content, [Text.Encoding]::Unicode) } else { [IO.File]::WriteAllText($p, [string]$content) }
}
function global:SimMdmp([uint32]$code) { $b = New-Object byte[] 64; [Text.Encoding]::ASCII.GetBytes('MDMP').CopyTo($b, 0); [BitConverter]::GetBytes([uint32]1).CopyTo($b, 8); [BitConverter]::GetBytes([uint32]32).CopyTo($b, 12); [BitConverter]::GetBytes([uint32]6).CopyTo($b, 32); [BitConverter]::GetBytes([uint32]48).CopyTo($b, 40); [BitConverter]::GetBytes($code).CopyTo($b, 56); return , $b }
function global:SimKdmp([uint32]$code) { $b = New-Object byte[] 128; [Text.Encoding]::ASCII.GetBytes('PAGEDU64').CopyTo($b, 0); [BitConverter]::GetBytes($code).CopyTo($b, 0x38); return , $b }
$la = $env:LOCALAPPDATA; $pdd = $env:ProgramData
if ($S -eq 'basic') {
  # 롤: 라이엇 설치 기록 → 경기 로그(문제 없음) · 라이엇 클라이언트 로그에 VAN 57 · 발로란트 로그에 그래픽 장치 제거
  $lol = Join-Path $work 'lol'
  SimFile (Join-Path $pdd 'Riot Games/Metadata/league_of_legends.live/league_of_legends.live.product_settings.yaml') ("product_install_full_path: `"" + $lol + "`"`nproduct_install_root: `"/x`"`n")
  SimFile (Join-Path $lol 'Logs/GameLogs/2026-12-13T20-00-00/2026-12-13T20-00-00_r3dlog.txt') "000.001| ALWAYS| Game started`n001.200| ALWAYS| Game exited normally`n"
  SimFile (Join-Path $la 'Riot Games/Riot Client/Logs/Riot Client Logs/2026-12-13_Riot Client.log') "000 | Vanguard init`n001 | Error: VAN 57 restart required`n002 | VAN:57`n"
  SimFile (Join-Path $la 'VALORANT/Saved/Logs/ShooterGame.log') "[2026.12.13-20.00.00:000][  0]LogInit: Build`n[2026.12.13-20.30.00:000][  0]LogD3D12RHI: Error: GPU crashed or D3D device removed.`nDXGI_ERROR_DEVICE_REMOVED`n"
  # 배그: 크래시 폴더(그래픽 크래시 + 덤프 예외 코드 c0000005) 1개
  $cd = Join-Path $la 'TslGame/Saved/Crashes/UECC-Windows-0A1B2C3D'
  SimFile (Join-Path $cd 'CrashContext.runtime-xml') "<?xml version=`"1.0`"?><FGenericCrashContext><RuntimeProperties><CrashType>GPUCrash</CrashType><ErrorMessage>Unhandled Exception: EXCEPTION_ACCESS_VIOLATION reading address 0x0</ErrorMessage></RuntimeProperties></FGenericCrashContext>" -Utf16
  SimFile (Join-Path $cd 'UEMinidump.dmp') (SimMdmp 3221225477)
  SimFile (Join-Path $la 'TslGame/Saved/Logs/TslGame.log') "[2026.12.13-20.00.00:000][  0]LogInit: ok`n"
  # 오버워치(문서 = OneDrive\Documents) 오류 보고 1개
  SimFile (Join-Path $work 'home/OneDrive/Documents/Overwatch/Logs/Errors/Error_2026-12-13.txt') "Overwatch error report`nBLZOWCLI00000001`nrendering device has been lost`n"
  # 커널 덤프(블루스크린 0x116) · WER 보고(UTF-16) 1개
  SimFile (Join-Path $work 'win/Minidump/121424-1.dmp') (SimKdmp 0x116)
  SimFile (Join-Path $pdd 'Microsoft/Windows/WER/ReportArchive/AppCrash_TslGame.exe_abc/Report.wer') "Version=1`r`nEventType=APPCRASH`r`nSig[0].Name=응용 프로그램 이름`r`nSig[0].Value=TslGame.exe`r`nSig[3].Value=nvwgf2umx.dll`r`nSig[6].Value=c0000005`r`n" -Utf16
}
if ($S -eq 'good') {
  # 로블록스 로그(오류 없음) - 기록은 있지만 경고 없음
  SimFile (Join-Path $la 'Roblox/logs/0.600.0_20261213T200000Z_Player_ABCDE_last.log') "2026-12-13T20:00:00Z,0.1,flog,Info: Game joined`n"
}
$global:pcsimPlan = $plan
function powercfg { $global:pcsimPlan }
function Get-PnpDeviceProperty {
  [CmdletBinding()] param([string]$InstanceId, [string]$KeyName)
  if ($InstanceId -like '*VID_046D*' -and $KeyName -eq 'DEVPKEY_Device_BusReportedDeviceDesc') { return [pscustomobject]@{ Data = 'G102 LIGHTSYNC Gaming Mouse' } }
  return [pscustomobject]@{ Data = $null }
}
function Get-NetRoute { [CmdletBinding()] param($DestinationPrefix, $PolicyStore) [pscustomobject]@{ NextHop = '127.0.0.1'; RouteMetric = 0; ifIndex = 12 } }
function Get-NetIPInterface { [CmdletBinding()] param($InterfaceIndex, $AddressFamily) [pscustomobject]@{ InterfaceMetric = 25 } }
function Get-NetAdapter { [CmdletBinding()] param($InterfaceIndex) [pscustomobject]@{ PhysicalMediaType = '802.3'; NdisPhysicalMedium = 14 } }
function Set-Clipboard { [CmdletBinding()] param([Parameter(ValueFromPipeline = $true)]$Value) [IO.File]::WriteAllText($env:CLIP_OUT, [string]$Value) }
# 핑: 게이트웨이(127.0.0.1)·DNS 들. amd 시나리오는 게이트웨이 4번에 1번 손실·9ms
$global:pcsimGw = @{ every = $gwLossEvery; rtt = $gwRtt; n = 0; ext = $extPing }
$global:pcsimPinger = [pscustomobject]@{}
$global:pcsimPinger | Add-Member -MemberType ScriptMethod -Name Send -Value {
  param($h, $t)
  if ($h -eq '127.0.0.1') {
    $g = $global:pcsimGw; $g.n++
    if ($g.every -and ($g.n % $g.every) -eq 0) { return [pscustomobject]@{ Status = 'TimedOut'; RoundtripTime = 0 } }
    return [pscustomobject]@{ Status = 'Success'; RoundtripTime = $g.rtt + ($g.n % 2) }
  }
  if ($h -eq '1.1.1.1' -or -not $global:pcsimGw.ext) { return [pscustomobject]@{ Status = 'TimedOut'; RoundtripTime = 0 } }
  return [pscustomobject]@{ Status = 'Success'; RoundtripTime = 6 + ($h.Length % 5) }
}
# DNS: 모두 127.0.0.1, 로블록스만 이름 풀기 실패(막힌 서버 흉내). TCP 는 여기서 연 포트로
$global:pcsimDnsOk = $dnsOk
$global:pcsimDns = { param($n) $r = @(); if ($n -notmatch 'roblox' -and $global:pcsimDnsOk) { $r = @([System.Net.IPAddress]::Loopback) }; $o = [pscustomobject]@{ Result = $r }; $o | Add-Member -MemberType ScriptMethod -Name Wait -Value { param($ms) $true } -PassThru }
$lis = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $lis.Start(); $global:pcsimPort = $lis.LocalEndpoint.Port

# CPU 많이 쓰는 프로그램(2초 사이 CPU 시간 차이): basic 은 채굴 프로그램 흉내(전체의 40%).
# 자기 자신($PID)·Idle·PID 재사용(그 사이 이름이 바뀐 프로세스)은 빠져야 해요
$global:pcsimProcN = 0
$global:pcsimProcs = $(if ($S -eq 'basic') { @(@('xmrig', 0.40), @('chrome', 0.01)) } else { @(@('chrome', 0.01), @('Discord', 0.005)) })
function Get-Process {
  [CmdletBinding()] param([Parameter(Position = 0)][string[]]$Name, [int[]]$Id)
  if ($PSBoundParameters.Count) { return Microsoft.PowerShell.Management\Get-Process @PSBoundParameters }
  $k = [math]::Min($global:pcsimProcN, 1); $global:pcsimProcN++
  $cs = 2 * [Environment]::ProcessorCount; $i = 0
  foreach ($p in $global:pcsimProcs) { $i++; [pscustomobject]@{ Id = 1000 + $i; ProcessName = $p[0]; CPU = 50 + $k * $p[1] * $cs } }
  [pscustomobject]@{ Id = $PID; ProcessName = 'pwsh'; CPU = 10 + $k * 0.9 * $cs }
  [pscustomobject]@{ Id = 0; ProcessName = 'Idle'; CPU = $k * $cs }
  [pscustomobject]@{ Id = 2000; ProcessName = $(if ($k) { 'notepad' } else { 'svchost' }); CPU = 5 + $k * 0.8 * $cs }
}
$sw = [Diagnostics.Stopwatch]::StartNew()
$ErrorActionPreference = 'Continue'
$con = Join-Path $work 'console.txt'
$Error.Clear()
& $copy -NoGui -Share $share *> $con
$exitCode = $LASTEXITCODE
$sw.Stop()
# 스크립트가 조용히 넘긴 오류(SilentlyContinue 도 $Error 에는 남음): 모의 환경 탓(리눅스·가짜 명령)은 빼고 남김
$errs = @($Error | ForEach-Object {
  $ln = $null; try { $ln = $_.InvocationInfo.ScriptLineNumber } catch {}
  $sc = $null; try { $sc = [IO.Path]::GetFileName($_.InvocationInfo.ScriptName) } catch {}
  [pscustomobject]@{ line = $ln; file = $sc; msg = ([string]$_.Exception.Message).Split("`n")[0].Trim() }
} | Where-Object { $_.file -eq 'pc-check.ps1' -and $_.msg -notmatch '^sim: |user32|kernel32|DllNotFound|Unable to load (shared library|DLL)|GetConsoleWindow|nvidia-smi\.exe. is not recognized|PnpDevice|Confirm-SecureBootUEFI|was not loaded because no valid module file|TypeData "System.Array"' })
try { $lis.Stop() } catch {}
$resPath = Join-Path $work 'pc-check-result.txt'
$o = $null; $txt = $null
if (Test-Path $resPath) { $txt = ([IO.File]::ReadAllText($resPath)).Trim(); $o = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($txt.Substring(8))) | ConvertFrom-Json }
$shareTxt = $null; $sf = Join-Path $share 'seat-7.txt'; if (Test-Path $sf) { $shareTxt = ([IO.File]::ReadAllText($sf)).Trim() }
$clip = ''; if (Test-Path $env:CLIP_OUT) { $clip = ([IO.File]::ReadAllText($env:CLIP_OUT)).Trim() }
$outObj = [pscustomobject]@{ scenario = 'pc-' + $Scenario; exit = $exitCode; secs = [math]::Round($sw.Elapsed.TotalSeconds, 1); work = $work; resultFile = [bool]$o; code = $txt; shareSame = ($txt -and $shareTxt -eq $txt); clipSame = ($txt -and $clip -eq $txt); errors = $errs; console = ([IO.File]::ReadAllText($con)); json = $o }
$js = $outObj | ConvertTo-Json -Depth 10
if ($Out) { [IO.File]::WriteAllText($Out, $js) } else { $js }
} finally {
  # 오류로 끝나도 작업 폴더(가짜 명령·결과 파일·공유 폴더)는 지움. GTSIM_KEEP=1 이면 남김(실패 원인 볼 때)
  try { $lis.Stop() } catch {}
  if (-not $env:GTSIM_KEEP) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}
