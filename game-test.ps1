# PC방 게임 점검 - 실전 게임 테스트 (Windows PowerShell 5.1 이상)
# 실제 게임을 하는 동안 FPS·프레임 시간(PresentMon), CPU·그래픽 사용률, 그래픽 온도·클럭,
# 메모리, 게이트웨이·외부·게임 서버 핑을 1초마다 기록하고 결과 코드(PCBANGG1:...)를 만듭니다.
# 사용법:
#   game-test.bat                      (측정 시간을 물어봄)
#   game-test.bat -Seconds 120 -Delay 20 -Seat 23 -Share \\SERVER\pcbang
# FPS 측정(PresentMon)은 관리자 권한이 필요합니다. bat이 관리자 권한을 요청해요.
# 정보는 어디로도 전송하지 않습니다(핑 신호만 나감).

param(
  [int]$Seconds = 0,
  [int]$Delay = -1,
  [string]$Seat = '',
  [string]$Share = '',
  [switch]$NoGui
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
Remove-TypeData System.Array -ErrorAction SilentlyContinue

function Say($t, $c) { if ($c) { Write-Host $t -ForegroundColor $c } else { Write-Host $t }; if ($script:capture) { [void]$script:capLines.Add([string]$t) } }
$script:capture = $false; $script:capLines = New-Object System.Collections.ArrayList

# ---------- 창 화면(GUI) ----------
# 윈도우 기본 WinForms 사용(설치 필요 없음). 창을 못 띄우면(서버 코어 등) 기존 콘솔 방식으로 진행
$gui = $false
# 콘솔 창 보이기/숨기기(bat 은 콘솔을 숨긴 채 시작함. 창 화면을 못 쓰면 콘솔을 다시 보여 줌)
$script:conOk = $false
try { Add-Type -Name Win -Namespace PcbCon -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n); [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);' -ErrorAction Stop; $script:conOk = $true } catch {}
function ShowConsole { if (-not $script:conOk) { return }; try { $h = [PcbCon.Win]::GetConsoleWindow(); if ($h -ne [IntPtr]::Zero) { [void][PcbCon.Win]::ShowWindow($h, 5) } } catch {} }
# 지금 맨 앞에 있는 창의 프로세스 번호(측정 중 게임을 내리고 다른 창을 본 시간을 세는 데 씀)
function FgPid { if (-not $script:conOk) { return $null }; try { $h = [PcbCon.Win]::GetForegroundWindow(); if ($h -eq [IntPtr]::Zero) { return $null }; $fp = [uint32]0; [void][PcbCon.Win]::GetWindowThreadProcessId($h, [ref]$fp); if ($fp -gt 0) { return [int]$fp } } catch {}; return $null }
if (-not $NoGui) { try { Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop; [System.Windows.Forms.Application]::EnableVisualStyles(); $gui = $true } catch { $gui = $false } }
if (-not $gui) { ShowConsole }
$uiFont = $null; $uiBig = $null
if ($gui) { $uiFont = New-Object System.Drawing.Font('Malgun Gothic', 10); $uiBig = New-Object System.Drawing.Font('Malgun Gothic', 14, [System.Drawing.FontStyle]::Bold) }
function UiLabel($form, $text, $x, $y, $w, $h) { $l = New-Object System.Windows.Forms.Label; $l.Text = $text; $l.SetBounds($x, $y, $w, $h); $form.Controls.Add($l); return $l }
function UiButton($form, $text, $x, $y, $w) { $b = New-Object System.Windows.Forms.Button; $b.Text = $text; $b.SetBounds($x, $y, $w, 34); $form.Controls.Add($b); return $b }
# 기다리는 동안에도 창이 멈추지 않게 메시지를 처리하며 쉼
function GuiPump($ms) { $end = [DateTime]::Now.AddMilliseconds($ms); while ([DateTime]::Now -lt $end) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 40 } }
function ShowSettings($seatDefault, $admin) {
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'PC방 실전 게임 테스트'; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.Font = $uiFont; $f.TopMost = $true
  $f.ClientSize = New-Object System.Drawing.Size(440, 350)
  $h = UiLabel $f 'PC방 실전 게임 테스트' 18 14 400 30; $h.Font = $uiBig
  [void](UiLabel $f '게임을 하는 동안 FPS·끊김·CPU/그래픽 사용률·온도·핑을 1초마다 기록해요.' 18 50 410 40)
  $g = New-Object System.Windows.Forms.GroupBox; $g.Text = '측정 시간'; $g.SetBounds(18, 94, 404, 62); $f.Controls.Add($g)
  $r1 = New-Object System.Windows.Forms.RadioButton; $r1.Text = '1분'; $r1.SetBounds(16, 24, 80, 26); $g.Controls.Add($r1)
  $r2 = New-Object System.Windows.Forms.RadioButton; $r2.Text = '2분 (권장)'; $r2.SetBounds(110, 24, 130, 26); $r2.Checked = $true; $g.Controls.Add($r2)
  $r3 = New-Object System.Windows.Forms.RadioButton; $r3.Text = '5분'; $r3.SetBounds(260, 24, 80, 26); $g.Controls.Add($r3)
  [void](UiLabel $f '좌석 번호' 18 172 110 24)
  $tb = New-Object System.Windows.Forms.TextBox; $tb.SetBounds(140, 169, 120, 26); $tb.Text = [string]$seatDefault; $f.Controls.Add($tb)
  [void](UiLabel $f '시작 전 대기(초)' 18 208 120 24)
  $nd = New-Object System.Windows.Forms.NumericUpDown; $nd.SetBounds(140, 205, 80, 26); $nd.Minimum = 5; $nd.Maximum = 120; $nd.Value = 20; $f.Controls.Add($nd)
  $ad = UiLabel $f '' 18 244 404 40
  if ($admin) { $ad.Text = '✔ FPS까지 잴 수 있어요(관리자 권한).'; $ad.ForeColor = [System.Drawing.Color]::SeaGreen }
  else { $ad.Text = '⚠ 관리자 권한이 아니어서 FPS는 못 재요(사용률·온도·핑만 기록).'; $ad.ForeColor = [System.Drawing.Color]::DarkOrange }
  $ok = UiButton $f '시작' 232 296 92; $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $f.AcceptButton = $ok
  $no = UiButton $f '취소' 330 296 92; $no.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $f.CancelButton = $no
  $res = $f.ShowDialog()
  if ($res -ne [System.Windows.Forms.DialogResult]::OK) { $f.Dispose(); return $null }
  $sec = 120; if ($r1.Checked) { $sec = 60 } elseif ($r3.Checked) { $sec = 300 }
  $o = @{ seconds = $sec; seat = $tb.Text.Trim(); delay = [int]$nd.Value }
  $f.Dispose(); return $o
}
$script:pf = $null; $script:abort = $false; $script:pfAllowClose = $false; $script:pCancel = $null; $script:pPhase = $null; $script:pBar = $null; $script:pLive = $null
function ShowProgress {
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'PC방 실전 게임 테스트 - 측정 중'; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.Font = $uiFont
  $f.ClientSize = New-Object System.Drawing.Size(460, 190)
  $script:pPhase = UiLabel $f '준비 중...' 18 14 430 32; $script:pPhase.Font = $uiBig
  $script:pBar = New-Object System.Windows.Forms.ProgressBar; $script:pBar.SetBounds(18, 56, 424, 22); $script:pBar.Minimum = 0; $script:pBar.Maximum = 100; $f.Controls.Add($script:pBar)
  $script:pLive = UiLabel $f '' 18 90 430 52
  [void](UiLabel $f '이 창은 그대로 두고 게임을 하세요. 시작·끝날 때 "삑" 소리가 나요.' 18 150 430 30)
  $f.ClientSize = New-Object System.Drawing.Size(460, 232)
  $script:pCancel = UiButton $f '취소' 350 186 92
  $script:pCancel.Add_Click({ $script:abort = $true })
  $f.Add_FormClosing({ param($s, $e) if (-not $script:pfAllowClose) { $e.Cancel = $true; if ($script:pCancel.Enabled) { $script:abort = $true } } })
  $f.Show(); [System.Windows.Forms.Application]::DoEvents()
  $script:pf = $f
}
function SetProgress($phase, $pct, $live) {
  if (-not $script:pf -or $script:pf.IsDisposed) { return }
  $script:pPhase.Text = $phase; $script:pBar.Value = [int][math]::Max(0, [math]::Min(100, $pct))
  if ($null -ne $live) { $script:pLive.Text = $live }
  [System.Windows.Forms.Application]::DoEvents()
}
function ShowResult($res, $lines, $code, $filePath) {
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'PC방 실전 게임 테스트 - 결과'; $f.StartPosition = 'CenterScreen'; $f.Font = $uiFont; $f.TopMost = $true
  $f.ClientSize = New-Object System.Drawing.Size(600, 560); $f.MinimumSize = New-Object System.Drawing.Size(520, 420)
  $title = UiLabel $f ('게임: {0}' -f $(if ($res.app) { $res.app } else { '찾지 못함' })) 18 12 560 26
  $big = UiLabel $f '' 18 40 560 36; $big.Font = $uiBig
  if ($res.fps) { $big.Text = ('평균 {0} fps   1% 최저 {1}   0.1% 최저 {2}' -f $res.fps.avg, $res.fps.low1, $res.fps.low01); $big.ForeColor = [System.Drawing.Color]::SeaGreen }
  else { $big.Text = 'FPS 측정 안 됨'; $big.ForeColor = [System.Drawing.Color]::DarkOrange }
  $tx = New-Object System.Windows.Forms.TextBox; $tx.Multiline = $true; $tx.ReadOnly = $true; $tx.ScrollBars = 'Vertical'; $tx.WordWrap = $true
  $tx.Font = New-Object System.Drawing.Font('Malgun Gothic', 9.5); $tx.SetBounds(18, 84, 564, 400); $tx.Anchor = 'Top, Bottom, Left, Right'
  $tx.Text = (@($lines | Where-Object { $_ -notmatch '^=+$' }) -join "`r`n").Trim(); $f.Controls.Add($tx)
  $msg = UiLabel $f '' 18 528 300 24; $msg.Anchor = 'Bottom, Left'
  $b1 = UiButton $f '결과 코드 복사' 18 492 130; $b1.Anchor = 'Bottom, Left'
  $b1.Add_Click({ try { Set-Clipboard -Value $code -ErrorAction Stop; $msg.Text = '복사했어요. 웹 앱 [실전 테스트]에 붙여넣으세요.' } catch { try { $code | clip.exe; $msg.Text = '복사했어요.' } catch { $msg.Text = '복사하지 못했어요.' } } }.GetNewClosure())
  $b2 = UiButton $f '결과 파일 위치' 154 492 130; $b2.Anchor = 'Bottom, Left'
  $b2.Add_Click({ if ($filePath -and (Test-Path -LiteralPath $filePath)) { Start-Process explorer.exe ('/select,"{0}"' -f $filePath) } else { $msg.Text = '결과 파일이 없어요.' } }.GetNewClosure())
  $web = Join-Path $base 'index.html'
  $b3 = UiButton $f '웹 앱 열기' 290 492 110; $b3.Anchor = 'Bottom, Left'
  $b3.Add_Click({ if (Test-Path -LiteralPath $web) { Start-Process $web } else { $msg.Text = '이 폴더에 index.html(웹 앱)이 없어요.' } }.GetNewClosure())
  $b4 = UiButton $f '닫기' 482 492 100; $b4.Anchor = 'Bottom, Right'; $b4.DialogResult = [System.Windows.Forms.DialogResult]::OK; $f.AcceptButton = $b4
  [void]$f.ShowDialog(); $f.Dispose()
}
function R1($v) { if ($null -eq $v) { return $null } return [math]::Round([double]$v, 1) }
function Avg($a) { $l = @($a | Where-Object { $null -ne $_ }); if (-not $l.Count) { return $null }; return R1 (($l | Measure-Object -Average).Average) }
# 게임이 아닌 프로그램(브라우저·런처·메신저·녹화 등)
$skipRx = '^(dwm|explorer|chrome|msedge|msedgewebview2|firefox|whale|discord|powershell|pwsh|conhost|steamwebhelper|steam|EpicGamesLauncher|Battle\.net|LeagueClientUx|LeagueClientUxRender|RiotClientUx|RiotClientUxRender|obs64|KakaoTalk|nvcontainer|NVIDIA Share|GameBar|ApplicationFrameHost|TextInputHost|SearchHost|SearchApp|ShellExperienceHost|StartMenuExperienceHost|Overwolf|PresentMon.*|nvidia-smi)$'
function Mx($a) { $l = @($a | Where-Object { $null -ne $_ }); if (-not $l.Count) { return $null }; return R1 (($l | Measure-Object -Maximum).Maximum) }

$base = $PSScriptRoot; if (-not $base) { $base = [Environment]::GetFolderPath('Desktop') }
$isAdmin = $false
try { $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch {}

Say ''
Say '==============================================' Cyan
Say '  PC방 게임 점검 - 실전 게임 테스트' Cyan
Say '==============================================' Cyan
Say '실제 게임을 하는 동안 FPS, 끊김, CPU·그래픽 사용률, 온도, 핑을 기록해요.'
if (-not $isAdmin) { Say '※ 관리자 권한이 아니어서 FPS는 잴 수 없어요(사용률·온도·핑은 기록돼요).' Yellow }
Say ''

# ---------- 좌석·공유 폴더 ----------
$computer = $env:COMPUTERNAME
$seatVal = $null
if ($Seat -and $Seat.Trim()) { $s = $Seat.Trim(); if ($s -match '^\d{1,9}$') { $seatVal = [int]$s } else { $seatVal = $s } }
elseif ($computer -match '^(?:PC|SEAT|S)?[-_]?0*(\d{1,4})$' -or $computer -match '^[A-Za-z]{1,10}[-_]0*(\d{1,4})$') { $seatVal = [int]$matches[1] }
if (-not $Share) {
  try {
    $cfgPath = Join-Path $base 'pc-check.config'
    if (Test-Path -LiteralPath $cfgPath) {
      # 점검 프로그램과 같은 방식: UTF-8이 아니면(메모장 ANSI 저장) 한국어 코드 페이지(949)로 읽음
      $bytes = [System.IO.File]::ReadAllBytes($cfgPath); $txt = $null
      try { $txt = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes) } catch { $txt = [System.Text.Encoding]::GetEncoding(949).GetString($bytes) }
      foreach ($ln in ($txt.TrimStart([char]0xFEFF) -split "`r?`n")) { if ($ln -match '^\s*share\s*=\s*(.+?)\s*$') { $Share = $matches[1] } }
    }
  } catch {}
}
# 경로 정리: 따옴표, 끝의 \ (bat 에서 "\\SERVER\pc bang\" 처럼 넘기면 \" 가 따옴표를 먹어 " 가 붙어 들어옴)
if ($Share) { $Share = $Share.Trim().Trim('"').TrimEnd('\', '"').Trim() }

# ---------- 측정 시간 ----------
if ($Seconds -le 0) {
  $set = $null
  if ($gui) { try { $set = ShowSettings $seatVal $isAdmin; if ($null -eq $set) { Say '취소했어요.'; exit 0 } } catch { $gui = $false; ShowConsole; $set = $null } }
  if ($set) {
    $Seconds = $set.seconds; if ($Delay -lt 0) { $Delay = $set.delay }
    if ($set.seat) { if ($set.seat -match '^\d{1,9}$') { $seatVal = [int]$set.seat } else { $seatVal = $set.seat } }
  } else {
    Say '측정 시간을 고르세요:  1) 1분   2) 2분 (권장)   3) 5분'
    $ans = Read-Host '번호'
    if ($ans -eq '1') { $Seconds = 60 } elseif ($ans -eq '3') { $Seconds = 300 } else { $Seconds = 120 }
  }
}
if ($Seconds -lt 20) { $Seconds = 20 }
if ($Seconds -gt 900) { $Seconds = 900 }
if ($Delay -lt 0) { $Delay = 20 }

# ---------- PresentMon 준비 ----------
$pm = $null; $pmNote = $null
if (-not $isAdmin) { $pmNote = '관리자 권한이 아님(bat 을 실행할 때 나오는 권한 요청에서 [예])' }
function FindPM {
  $ver = { if ($_.Name -match '(\d+(\.\d+)+)') { try { [version]$matches[1] } catch { [version]'0.0' } } else { [version]'0.0' } }
  $c = @(Get-ChildItem -Path $base -Filter 'PresentMon*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'arm' } | Sort-Object $ver -Descending)
  if ($c.Count) { return $c[0].FullName }
  $c = @(Get-ChildItem -Path $env:TEMP -Filter 'PresentMon*-x64.exe' -ErrorAction SilentlyContinue | Sort-Object $ver -Descending)
  if ($c.Count) { return $c[0].FullName }
  return $null
}
if ($isAdmin) {
  $pm = FindPM
  if (-not $pm) {
    Say 'FPS 측정 도구(PresentMon, 인텔 공개 프로그램)를 내려받는 중...' Yellow
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
    $url = $null; $name = $null; $size = 0
    try {
      $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/GameTechDev/PresentMon/releases/latest' -TimeoutSec 15 -Headers @{ 'User-Agent' = 'pcbang-check' } -ErrorAction Stop
      $asset = @($rel.assets | Where-Object { $_.name -match '^PresentMon-[\d\.]+-x64\.exe$' })[0]
      if ($asset) { $url = $asset.browser_download_url; $name = $asset.name; $size = [long]$asset.size }
    } catch {}
    # GitHub API는 매장 IP 하나당 시간당 60회 제한 → 실패하면 고정 버전 주소
    if (-not $url) { $name = 'PresentMon-2.6.1-x64.exe'; $url = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.1/' + $name }
    foreach ($dir in @($base, $env:TEMP)) {
      $dest = Join-Path $dir $name; $tmp = $dest + '.tmp'
      try {
        Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
        if ($size -and (Get-Item $tmp).Length -ne $size) { throw 'size' }
        if ((Get-Item $tmp).Length -lt 100000) { throw 'small' }
        Move-Item $tmp $dest -Force -ErrorAction Stop; $pm = $dest; break
      } catch { Remove-Item $tmp -ErrorAction SilentlyContinue }
    }
    if (-not $pm) {
      Say '  내려받지 못했어요. https://github.com/GameTechDev/PresentMon/releases 에서' Red
      Say '  PresentMon-버전-x64.exe 를 받아 이 폴더에 넣으면 FPS도 잴 수 있어요. (이번에는 FPS 없이 진행)' Red
      $pmNote = 'FPS 측정 도구(PresentMon)를 내려받지 못함 - 인터넷 연결을 확인하거나 이 폴더에 PresentMon-버전-x64.exe 를 넣으세요'
    }
  }
}

# ---------- nvidia-smi ----------
$smi = $null
foreach ($cand in @((Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue).Source, "$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe")) {
  if ($cand -and (Test-Path $cand)) { $smi = $cand; break }
}

# ---------- 게이트웨이 ----------
$gateway = $null
try {
  $rt = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -PolicyStore ActiveStore -ErrorAction Stop | Sort-Object { $_.RouteMetric + [int](Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric } | Select-Object -First 1
  if ($rt -and $rt.NextHop -match '^\d+\.\d+\.\d+\.\d+$' -and $rt.NextHop -ne '0.0.0.0') { $gateway = $rt.NextHop }
} catch {}
if (-not $gateway) {
  $cfg = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE' | Where-Object { $_.DefaultIPGateway } | Select-Object -First 1
  if ($cfg) { $gateway = @($cfg.DefaultIPGateway | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })[0] }
}
$extHost = '168.126.63.1'

# ---------- 대기 ----------
Say ''
Say ("게임을 켜고 실제로 플레이하세요. {0}초 뒤에 측정을 시작해서 {1}초 동안 기록해요." -f $Delay, $Seconds) Green
Say '시작·끝날 때 "삑" 소리가 나요. 측정 중에는 게임만 하세요(이 창은 그대로 두세요).'
try { $null = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor; $null = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -Filter "Name LIKE '%engtype_3D%'" } catch {}
if ($gui) { try { ShowProgress } catch { $gui = $false; ShowConsole } }
for ($i = $Delay; $i -gt 0; $i--) {
  Write-Host -NoNewline ("`r  시작까지 {0,3}초  " -f $i)
  if ($gui) {
    SetProgress ('시작까지 {0}초 - 게임을 켜고 플레이하세요' -f $i) (($Delay - $i) * 100 / $Delay) '측정이 시작되면 게임만 하세요.'; GuiPump 1000
    if ($script:abort) { $script:pfAllowClose = $true; try { $script:pf.Close(); $script:pf.Dispose() } catch {}; Say '취소했어요.'; exit 0 }
  } else { Start-Sleep -Seconds 1 }
}
if ($gui -and $script:pCancel) { try { $script:pCancel.Enabled = $false; $script:pCancel.Text = '측정 중' } catch {} }
Write-Host ''
try { [Console]::Beep(880, 250) } catch {}

# ---------- 측정 시작 ----------
$stamp = Get-Date
$pmCsv = Join-Path $env:TEMP ("pcbang_pm_{0}.csv" -f $PID)
$nvCsv = Join-Path $env:TEMP ("pcbang_nv_{0}.csv" -f $PID)
Remove-Item $pmCsv, $nvCsv -ErrorAction SilentlyContinue
$pmProc = $null
if ($pm) {
  # PresentMon 1.x~2.x 모두 -옵션 형식을 받음. 다른 프로그램 세션을 건드리지 않게 전용 세션 이름 사용
  $pmArgs = @('-output_file', ('"{0}"' -f $pmCsv), '-timed', ($Seconds + 1), '-terminate_after_timed', '-session_name', 'pcbang_game', '-stop_existing_session')
  try { $pmProc = Start-Process -FilePath $pm -ArgumentList $pmArgs -WindowStyle Hidden -PassThru -ErrorAction Stop } catch { $pmProc = $null; $pmNote = 'PresentMon 을 실행하지 못함(백신·보안 프로그램이 막았는지 확인)' }
  # 끝난 뒤 종료 코드를 읽으려면 핸들을 미리 잡아 둬야 함(PowerShell 5.1)
  if ($pmProc) { try { $null = $pmProc.Handle } catch {} }
}
$nvProc = $null; $nvInfo = $null; $rsnField = $null
if ($smi) {
  # 그래픽카드 고정 정보(이름·드라이버·VRAM 총량·전력 한도·PCIe 최대)
  try {
    $si = @(& $smi '-i' '0' '--query-gpu=name,driver_version,memory.total,power.limit,pcie.link.gen.max,pcie.link.width.max' '--format=csv,noheader,nounits' 2>$null)
    if ($LASTEXITCODE -eq 0 -and $si.Count) { $sf = @(([string]$si[0]).Split(',') | ForEach-Object { $_.Trim() }); if ($sf.Count -ge 6) { $nvInfo = @{ name = $sf[0]; driver = $sf[1]; vramTotal = $sf[2]; powerLimit = $sf[3]; pcieGenMax = $sf[4]; pcieWidthMax = $sf[5] } } }
  } catch {}
  # 클럭 제한 이유: 새 드라이버는 clocks_event_reasons, 옛 드라이버는 clocks_throttle_reasons (없는 이름을 넣으면 전체 기록이 실패하므로 먼저 확인)
  foreach ($cand in @('clocks_event_reasons.active', 'clocks_throttle_reasons.active')) {
    try { $o = @(& $smi '-i' '0' ('--query-gpu=' + $cand) '--format=csv,noheader' 2>$null); if ($LASTEXITCODE -eq 0 -and ([string]$o[0]) -match '0x[0-9a-fA-F]+') { $rsnField = $cand; break } } catch {}
  }
  $q = 'temperature.gpu,utilization.gpu,clocks.sm,power.draw,fan.speed,memory.used,clocks.mem,pstate'
  if ($rsnField) { $q += ',' + $rsnField }
  try { $nvProc = Start-Process -FilePath $smi -ArgumentList @('-i', '0', ('--query-gpu=' + $q), '--format=csv,noheader,nounits', '-l', '1', '-f', ('"{0}"' -f $nvCsv)) -WindowStyle Hidden -PassThru -ErrorAction Stop } catch { $nvProc = $null }
}

$tl = New-Object System.Collections.ArrayList
$gpuByPid = @{}
$gameSrv = $null
$pingGw = New-Object System.Net.NetworkInformation.Ping; $pingEx = New-Object System.Net.NetworkInformation.Ping; $pingGs = New-Object System.Net.NetworkInformation.Ping
$swAll = [System.Diagnostics.Stopwatch]::StartNew()
# 실시간 FPS: PresentMon 이 기록 중인 CSV 에서 새로 쓰인 줄만 읽어 지난 1초 남짓의 FPS 계산(파일은 공유 모드로 열어 PresentMon 을 방해하지 않음)
$script:lvPos = 0; $script:lvBuf = ''; $script:lvIx = $null; $script:lvDec = [System.Text.Encoding]::UTF8.GetDecoder()
function LiveFps {
  if (-not $pmProc -or -not (Test-Path -LiteralPath $pmCsv)) { return $null }
  $fs = $null; $rd = 0; $buf = $null
  try {
    $fs = [System.IO.File]::Open($pmCsv, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
    if ($fs.Length -le $script:lvPos) { return $null }
    [void]$fs.Seek($script:lvPos, [System.IO.SeekOrigin]::Begin)
    $len = [int][math]::Min(4194304, $fs.Length - $script:lvPos)
    $buf = New-Object byte[] $len; $rd = $fs.Read($buf, 0, $len); $script:lvPos += $rd
  } catch { return $null } finally { if ($fs) { $fs.Close() } }
  if ($rd -le 0) { return $null }
  $ch = New-Object char[] ($script:lvDec.GetCharCount($buf, 0, $rd)); [void]$script:lvDec.GetChars($buf, 0, $rd, $ch, 0)
  $lines = ($script:lvBuf + (New-Object string (,$ch))).Split([char]10)
  $script:lvBuf = $lines[$lines.Length - 1]
  $inv = [Globalization.CultureInfo]::InvariantCulture; $flt = [Globalization.NumberStyles]::Float
  $cnt = @{}; $sum = @{}
  for ($k = 0; $k -lt $lines.Length - 1; $k++) {
    $ln = $lines[$k].TrimEnd([char]13)
    if (-not $script:lvIx) {
      $h = $ln.TrimStart([char]0xFEFF).Split(','); $ix = @{}; for ($j = 0; $j -lt $h.Length; $j++) { $ix[$h[$j].Trim().ToLower()] = $j }
      $iF = $null; foreach ($cn in @('msbetweenpresents', 'frametime', 'msbetweenappstart')) { if ($ix.ContainsKey($cn)) { $iF = $ix[$cn]; break } }
      if ($null -eq $iF -or -not $ix.ContainsKey('application')) { return $null }
      $script:lvIx = @{ app = $ix['application']; pid = $ix['processid']; ft = $iF }; continue
    }
    $f = $ln.Split(','); $L = $script:lvIx
    if ($f.Length -le $L.ft) { continue }
    $v = 0.0; if (-not [double]::TryParse($f[$L.ft], $flt, $inv, [ref]$v) -or $v -le 0 -or $v -gt 5000) { continue }
    $key = $f[$L.app] + '|' + $f[$L.pid]
    if ($cnt.ContainsKey($key)) { $cnt[$key]++; $sum[$key] += $v } else { $cnt[$key] = 1; $sum[$key] = $v }
  }
  $best = $null
  foreach ($key in $cnt.Keys) { if ((($key -split '\|')[0] -replace '\.exe$', '') -match $skipRx) { continue }; if (-not $best -or $cnt[$key] -gt $cnt[$best]) { $best = $key } }
  if (-not $best -or $sum[$best] -le 0) { return $null }
  return @{ fps = [int][math]::Round($cnt[$best] * 1000.0 / $sum[$best]); app = ($best -split '\|')[0] }
}
$liveMin = $null
for ($sec = 0; $sec -lt $Seconds; $sec++) {
    $pgGw = $null; $pgEx = $null; $pgGs = $null
  try { if ($gateway) { $pgGw = $pingGw.SendPingAsync($gateway, 900) } } catch {}
  try { $pgEx = $pingEx.SendPingAsync($extHost, 900) } catch {}
  try { if ($gameSrv) { $pgGs = $pingGs.SendPingAsync($gameSrv, 900) } } catch {}
  $smp = [ordered]@{ t = [math]::Round($swAll.Elapsed.TotalSeconds, 1); cpu = $null; core = $null; gpu = $null; mem = $null; gw = $null; ext = $null; gs = $null; clk = $null; fg = (FgPid) }
  try {
    $cp = @(Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -OperationTimeoutSec 2)
    $tot = $cp | Where-Object { $_.Name -eq '_Total' } | Select-Object -First 1
    if ($tot) { $smp.cpu = [int]$tot.PercentProcessorTime }
    $cores = @($cp | Where-Object { $_.Name -ne '_Total' } | ForEach-Object { [int]$_.PercentProcessorTime })
    if ($cores.Count) { $smp.core = ($cores | Measure-Object -Maximum).Maximum }
  } catch {}
  try {
    $eng = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -Filter "Name LIKE '%engtype_3D%'" -OperationTimeoutSec 2)
    $byEng = @{}
    foreach ($e in $eng) {
      $u = [double]$e.UtilizationPercentage
      $ek = ($e.Name -replace '^pid_\d+_', ''); if ($byEng.ContainsKey($ek)) { $byEng[$ek] += $u } else { $byEng[$ek] = $u }
      if ($u -gt 0 -and $e.Name -match '^pid_(\d+)_') { $k = [int]$matches[1]; if ($gpuByPid.ContainsKey($k)) { $gpuByPid[$k] += $u } else { $gpuByPid[$k] = $u } }
    }
    if ($byEng.Count) { $smp.gpu = [int][math]::Min(100, ($byEng.Values | Measure-Object -Maximum).Maximum) }
  } catch {}
  # CPU 실제 클럭(MHz) = 기본 클럭 × 성능% (관리자 권한 없이 읽는 성능 카운터)
  try { $pi = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -OperationTimeoutSec 2; if ($pi -and $pi.ProcessorFrequency) { $smp.clk = [int]([double]$pi.ProcessorFrequency * [double]$pi.PercentProcessorPerformance / 100) } } catch {}
  try { $os = Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 2; $smp.mem = [int](100 - [double]$os.FreePhysicalMemory / [double]$os.TotalVisibleMemorySize * 100) } catch {}
  # 게임 서버(TCP) 찾기: 10초마다, 그래픽을 가장 많이 쓰는 프로세스의 연결 중 웹(80/443)이 아닌 공인 IP
  if (-not $gameSrv -and ($sec % 10) -eq 5 -and $gpuByPid.Count) {
    try {
      $gpid = ($gpuByPid.GetEnumerator() | Sort-Object Value -Descending | Where-Object { $pn = (Get-Process -Id $_.Key -ErrorAction SilentlyContinue).ProcessName; $pn -and $pn -notmatch $skipRx } | Select-Object -First 1).Key
      if ($gpid) {
        $cn = @(Get-NetTCPConnection -OwningProcess $gpid -State Established -ErrorAction Stop | Where-Object { $_.RemotePort -ne 443 -and $_.RemotePort -ne 80 -and $_.RemoteAddress -match '^\d+\.\d+\.\d+\.\d+$' -and $_.RemoteAddress -notmatch '^(10\.|127\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.)' })
        if ($cn.Count) { $gameSrv = $cn[0].RemoteAddress }
      }
    } catch {}
  }
  foreach ($pair in @(@('gw', $pgGw), @('ext', $pgEx), @('gs', $pgGs))) {
    $tk = $pair[1]
    if ($tk) { try { if ($tk.Wait(1000)) { $r = $tk.Result; if ($r.Status -eq 'Success') { $smp[$pair[0]] = [int]$r.RoundtripTime } else { $smp[$pair[0]] = -1 } } else { $smp[$pair[0]] = -1 } } catch { $smp[$pair[0]] = -1 } }
  }
  [void]$tl.Add($smp)
  $left = $Seconds - $sec - 1
  $pingTxt = '-'; if ($null -ne $smp.gw -and $smp.gw -ge 0) { $pingTxt = ('{0}ms' -f $smp.gw) } elseif ($smp.gw -eq -1) { $pingTxt = '손실' }
  $lv = $null; try { $lv = LiveFps } catch {}
  $fpsTxt = '-'; if ($lv) { $fpsTxt = [string]$lv.fps; if ($sec -ge 3 -and ($null -eq $liveMin -or $lv.fps -lt $liveMin)) { $liveMin = $lv.fps } }
  Write-Host -NoNewline ("`r  남은 {0,3}초 | FPS {5,4} | CPU {1,3}% | 그래픽 {2,3}% | 메모리 {3,3}% | 게이트웨이 {4}      " -f $left, $smp.cpu, $smp.gpu, $smp.mem, $pingTxt, $fpsTxt)
  if ($gui) {
    $fl = '실시간 FPS: 측정 중에는 나오지 않을 수 있어요(끝나면 정확히 계산해요)'
    if ($lv) { $fl = ('실시간 FPS {0}   (가장 낮았던 {1})   {2}' -f $lv.fps, $liveMin, $lv.app) } elseif (-not $pmProc) { $fl = 'FPS 측정 안 함'; if ($pmNote) { $fl += ' - ' + $pmNote } }
    SetProgress ('측정 중 - 남은 {0}초' -f $left) (($sec + 1) * 100 / $Seconds) ("{4}`r`nCPU {0}%   그래픽 {1}%   메모리 {2}%   게이트웨이 핑 {3}" -f $smp.cpu, $smp.gpu, $smp.mem, $pingTxt, $fl)
  }
  $rest = ($sec + 1) * 1000 - [int]$swAll.ElapsedMilliseconds
  if ($rest -gt 0) { if ($gui) { GuiPump $rest } else { Start-Sleep -Milliseconds $rest } }
  elseif ($rest -lt -1500) {
    # 측정이 1.5초 넘게 밀리면(성능 카운터 응답 지연 등) 건너뛴 초를 빈 칸으로 채워 그래프 시간축을 FPS 그래프와 맞춤
    $nsec = [int][math]::Floor($swAll.ElapsedMilliseconds / 1000) - 1
    for ($m = $sec + 1; $m -le $nsec -and $m -lt $Seconds; $m++) { [void]$tl.Add([ordered]@{ t = $m; cpu = $null; core = $null; gpu = $null; mem = $null; gw = $null; ext = $null; gs = $null; clk = $null; fg = $null }) }
    $sec = $nsec
  }
}
Write-Host ''
try { [Console]::Beep(660, 200); [Console]::Beep(990, 300) } catch {}
Say '측정 끝. 결과를 정리하는 중...' Yellow
if ($gui) { SetProgress '측정 끝 - 결과를 정리하는 중...' 100 '' }

if ($pmProc) { try { Wait-Process -Id $pmProc.Id -Timeout 15 -ErrorAction Stop } catch { try { Stop-Process -Id $pmProc.Id -Force } catch {} } }
$pcieNow = $null
if ($smi) { try { $pc = @(& $smi '-i' '0' '--query-gpu=pcie.link.gen.current,pcie.link.width.current' '--format=csv,noheader,nounits' 2>$null); if ($LASTEXITCODE -eq 0 -and $pc.Count) { $pf = @(([string]$pc[0]).Split(',') | ForEach-Object { $_.Trim() }); if ($pf.Count -ge 2) { $pcieNow = @{ gen = $pf[0]; width = $pf[1] } } } } catch {} }
if ($nvProc) { try { Stop-Process -Id $nvProc.Id -Force } catch {}; try { Wait-Process -Id $nvProc.Id -Timeout 3 } catch {} }
try { $pingGw.Dispose(); $pingEx.Dispose(); $pingGs.Dispose() } catch {}

# 그래픽을 가장 많이 쓴 프로세스 = 게임
$gamePid = $null; $gameExe = $null
try {
  foreach ($kv in ($gpuByPid.GetEnumerator() | Sort-Object Value -Descending)) {
    $pn = (Get-Process -Id $kv.Key -ErrorAction SilentlyContinue).ProcessName
    if ($pn -and $pn -notmatch $skipRx) { $gamePid = [int]$kv.Key; $gameExe = $pn + '.exe'; break }
  }
} catch {}

# ---------- PresentMon 결과 해석 ----------
# 프레임이 수십만 줄이라 PowerShell 5.1 로 한 줄씩 읽으면 수십 초 걸리고 창이 멈춤 → C# 으로 읽고 계산(같은 방식).
# 컴파일이 안 되는 PC(보안 정책 등)는 아래 PowerShell 방식으로 대신 계산(PCB_PM_PS=1 이면 일부러 PowerShell 방식: 검사용)
$pmSrc = @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
public class PcbPmEntry {
  public List<double> ft = new List<double>(); public int gapN;
  public double gb; public int gbn; public double cb; public int cbn;
  public Dictionary<string, int> modes = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
  public int sync, syncN, tear, tearN, drop, dispN;
  public List<double> lat = new List<double>(); public double ae; public int aen;
}
public class PcbPmStats {
  public int n, w1, w01, stut, smooth, rough, frz;
  public double tot, med, p99, max, s1, s01, stutMs, lowMs, frzMax, gapMs;
  public int[] fpsTl = new int[0]; public double[] ftMaxTl = new double[0];
}
public static class PcbPm {
  static int Col(Dictionary<string, int> ix, params string[] names) { foreach (string nm in names) { int v; if (ix.TryGetValue(nm, out v)) return v; } return -1; }
  static bool Num(string[] f, int i, out double v) { v = 0; return i >= 0 && f.Length > i && double.TryParse(f[i], NumberStyles.Float, CultureInfo.InvariantCulture, out v); }
  public static Dictionary<string, PcbPmEntry> Read(string path) {
    Dictionary<string, PcbPmEntry> by = new Dictionary<string, PcbPmEntry>(StringComparer.OrdinalIgnoreCase);
    using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
    using (StreamReader sr = new StreamReader(fs)) {
      string h = sr.ReadLine(); if (h == null) return by;
      string[] hdr = h.Split(','); Dictionary<string, int> ix = new Dictionary<string, int>();
      for (int k = 0; k < hdr.Length; k++) ix[hdr[k].Trim().ToLowerInvariant()] = k;
      int iApp = Col(ix, "application"), iPid = Col(ix, "processid"), iSc = Col(ix, "swapchainaddress");
      int iFt = Col(ix, "msbetweenpresents", "frametime", "msbetweenappstart", "msbetweendisplaychange");
      int iCb = Col(ix, "cpubusy"), iCw = Col(ix, "cpuwait");
      int iGb = Col(ix, "msgpubusy", "gpubusy", "msgpuactive");
      int iPm = Col(ix, "presentmode"), iTear = Col(ix, "allowstearing"), iSync = Col(ix, "syncinterval"), iDrop = Col(ix, "dropped");
      int iDisp = Col(ix, "displayedtime", "msbetweendisplaychange");
      int iLat = Col(ix, "msallinputtophotonlatency", "allinputtophotonlatency", "msclicktophotonlatency", "clicktophotonlatency");
      int iCpuB = Col(ix, "mscpubusy", "cpubusy");
      int iAe = Col(ix, "msanimationerror", "animationerror");
      if (iApp < 0) return by;
      string ln;
      while ((ln = sr.ReadLine()) != null) {
        string[] f = ln.Split(',');
        double ft = 0, g;
        if (iFt >= 0) { if (!Num(f, iFt, out ft)) continue; }
        else if (iCb >= 0 && iCw >= 0 && f.Length > Math.Max(iCb, iCw)) { double a1, b1; if (!(Num(f, iCb, out a1) && Num(f, iCw, out b1))) continue; ft = a1 + b1; }
        else continue;
        if (ft <= 0) continue;
        string key = (f.Length > iApp ? f[iApp] : "") + "|" + (iPid >= 0 && f.Length > iPid ? f[iPid] : "");
        if (iSc >= 0 && f.Length > iSc) key += "|" + f[iSc];
        PcbPmEntry e; if (!by.TryGetValue(key, out e)) { e = new PcbPmEntry(); by[key] = e; }
        e.ft.Add(ft);
        if (ft > 5000) { e.gapN++; continue; }
        if (Num(f, iGb, out g)) { e.gb += g; e.gbn++; }
        if (Num(f, iCpuB, out g)) { e.cb += g; e.cbn++; }
        if (iPm >= 0 && f.Length > iPm) { string m = f[iPm]; if (m.Length > 0 && !string.Equals(m, "NA", StringComparison.OrdinalIgnoreCase)) { int c; e.modes.TryGetValue(m, out c); e.modes[m] = c + 1; } }
        if (iSync >= 0 && f.Length > iSync) { int si; if (int.TryParse(f[iSync], out si)) { e.syncN++; if (si > 0) e.sync++; } }
        if (iTear >= 0 && f.Length > iTear) { if (f[iTear] == "1") { e.tear++; e.tearN++; } else if (f[iTear] == "0") e.tearN++; }
        if (iDrop >= 0 && f.Length > iDrop) { e.dispN++; if (f[iDrop] == "1") e.drop++; }
        else if (iDisp >= 0 && f.Length > iDisp) { e.dispN++; if (f[iDisp].Length == 0 || string.Equals(f[iDisp], "NA", StringComparison.OrdinalIgnoreCase)) e.drop++; }
        if (iLat >= 0 && f.Length > iLat && e.lat.Count < 50000) { if (Num(f, iLat, out g) && g > 0 && g < 1000) e.lat.Add(g); }
        if (Num(f, iAe, out g)) { e.ae += Math.Abs(g); e.aen++; }
      }
    }
    return by;
  }
  public static PcbPmStats Stats(double[] all) {
    PcbPmStats s = new PcbPmStats();
    List<double> lst = new List<double>(all.Length);
    foreach (double x in all) { if (x <= 5000) lst.Add(x); if (x >= 1000) { s.frz++; if (x > s.frzMax) s.frzMax = x; if (x > 5000) s.gapMs += x; } }
    double[] arr = lst.ToArray(); int n = arr.Length; s.n = n; if (n == 0) return s;
    double tot = 0; foreach (double x in arr) tot += x; s.tot = tot;
    double[] srt = (double[])arr.Clone(); Array.Sort(srt);
    s.med = srt[Math.Min(n - 1, (int)Math.Floor(0.5 * (n - 1)))]; s.p99 = srt[Math.Min(n - 1, (int)Math.Floor(0.99 * (n - 1)))]; s.max = srt[n - 1];
    s.w1 = Math.Max(1, (int)Math.Floor(n * 0.01)); s.w01 = Math.Max(1, (int)Math.Floor(n * 0.001));
    for (int k = n - s.w1; k < n; k++) s.s1 += srt[k];
    for (int k = n - s.w01; k < n; k++) s.s01 += srt[k];
    int win = Math.Max(1, (int)Math.Round(Math.Sqrt(tot / n) * 10));
    double ws = 0; double[] contrib = new double[n];
    for (int k = 0; k < n; k++) {
      double x = arr[k], cv = x; if (k > 0 && x > arr[k - 1] * 3) cv = arr[k - 1];
      contrib[k] = cv; ws += cv; if (k >= win) ws -= contrib[k - win];
      double ma = ws / Math.Min(k + 1, win);
      if (x > Math.Max(2.5 * ma, 25)) { s.stut++; s.stutMs += x; } else if (x > 1000.0 / 60) s.lowMs += x;
    }
    for (int k = 1; k < n; k++) { double d = Math.Abs(arr[k] - arr[k - 1]); if (d < 2) s.smooth++; else if (d >= 8) s.rough++; }
    List<int> tl = new List<int>(); List<double> tm = new List<double>();
    double acc = 0, mxf = 0; int bucket = 0, cnt = 0;
    foreach (double x in all) { acc += x; while (acc >= 1000.0 * (bucket + 1)) { tl.Add(cnt); tm.Add(mxf); bucket++; cnt = 0; mxf = 0; } cnt++; if (x > mxf) mxf = x; }
    s.fpsTl = tl.ToArray(); s.ftMaxTl = tm.ToArray();
    return s;
  }
}
'@
$fps = $null; $fpsTl = @(); $ftMaxTl = @(); $gpuBusyRatio = $null; $cpuBusyRatio = $null; $present = $null; $latency = $null; $pmApp = $null; $pmPid = $null
$pmFast = $false
if ($pmProc -and -not $env:PCB_PM_PS) { try { if (-not ('PcbPm' -as [type])) { Add-Type -TypeDefinition $pmSrc -ErrorAction Stop }; $pmFast = $true } catch { $pmFast = $false } }
if ($pmProc) {
  if (-not (Test-Path $pmCsv)) {
    $xc = $null; try { if ($pmProc.HasExited) { $xc = $pmProc.ExitCode } } catch {}
    if ($null -ne $xc -and $xc -ne 0) { $pmNote = ('PresentMon 이 바로 꺼짐(종료 코드 {0}) - 백신·보안 프로그램 차단이나 다른 측정 프로그램과의 충돌 확인' -f $xc) }
    else { $pmNote = 'PresentMon 결과 파일이 없음(보안 프로그램 차단 또는 실행 실패)' }
  }
  else {
    try {
      $sr = $null; $byApp = $null
      if ($pmFast) { try { $byApp = [PcbPm]::Read($pmCsv) } catch { $byApp = $null; $pmFast = $false } }
      if ($null -eq $byApp) {
      $sr = New-Object System.IO.StreamReader($pmCsv)
      $hdr = $sr.ReadLine().Split(',')
      $ix = @{}; for ($k = 0; $k -lt $hdr.Length; $k++) { $ix[$hdr[$k].Trim().ToLower()] = $k }
      $iApp = $ix['application']; $iPid = $ix['processid']
      # 한 프로세스가 창(스왑체인)을 여러 개 쓰면 프레임이 섞여 FPS가 부풀려짐 → 스왑체인별로 나눔(1.x·2.x 모두 SwapChainAddress 열)
      $iSc = $ix['swapchainaddress']
      # 버전마다 열 이름이 다름: main/2.4+ MsBetweenPresents·MsGPUBusy, 2.1~2.3 FrameTime·GPUBusy, 2.0 CPUBusy+CPUWait, 1.x msBetweenPresents·msGPUActive
      $iFt = $null; foreach ($cn in @('msbetweenpresents', 'frametime', 'msbetweenappstart', 'msbetweendisplaychange')) { if ($ix.ContainsKey($cn)) { $iFt = $ix[$cn]; break } }
      $iCb = $ix['cpubusy']; $iCw = $ix['cpuwait']
      $iGb = $null; foreach ($cn in @('msgpubusy', 'gpubusy', 'msgpuactive')) { if ($ix.ContainsKey($cn)) { $iGb = $ix[$cn]; break } }
      # 표시 정보(PresentMon 열 이름은 버전마다 다름): 표시 방식·수직 동기화·찢김 허용·화면에 못 나간 프레임·입력→화면 지연·CPU 작업 시간·애니메이션 오차
      $iPm = $ix['presentmode']; $iTear = $ix['allowstearing']; $iSync = $ix['syncinterval']; $iDrop = $ix['dropped']
      $iDisp = $null; foreach ($cn in @('displayedtime', 'msbetweendisplaychange')) { if ($ix.ContainsKey($cn)) { $iDisp = $ix[$cn]; break } }
      $iLat = $null; foreach ($cn in @('msallinputtophotonlatency', 'allinputtophotonlatency', 'msclicktophotonlatency', 'clicktophotonlatency')) { if ($ix.ContainsKey($cn)) { $iLat = $ix[$cn]; break } }
      $iCpuB = $null; foreach ($cn in @('mscpubusy', 'cpubusy')) { if ($ix.ContainsKey($cn)) { $iCpuB = $ix[$cn]; break } }
      $iAe = $null; foreach ($cn in @('msanimationerror', 'animationerror')) { if ($ix.ContainsKey($cn)) { $iAe = $ix[$cn]; break } }
      $inv = [Globalization.CultureInfo]::InvariantCulture; $flt = [Globalization.NumberStyles]::Float
      $byApp = @{}; $lnN = 0
      while ($null -ne ($ln = $sr.ReadLine())) {
        if ($gui -and ((++$lnN) % 4000) -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
        $f = $ln.Split(',')
        $ft = 0.0
        if ($null -ne $iFt) { if ($f.Length -le $iFt -or -not [double]::TryParse($f[$iFt], $flt, $inv, [ref]$ft)) { continue } }
        elseif ($null -ne $iCb -and $null -ne $iCw -and $f.Length -gt [math]::Max($iCb, $iCw)) { $a1 = 0.0; $b1 = 0.0; if (-not ([double]::TryParse($f[$iCb], $flt, $inv, [ref]$a1) -and [double]::TryParse($f[$iCw], $flt, $inv, [ref]$b1))) { continue }; $ft = $a1 + $b1 }
        else { continue }
        if ($ft -le 0) { continue }
        $key = $f[$iApp] + '|' + $f[$iPid]; if ($null -ne $iSc -and $f.Length -gt $iSc) { $key += '|' + $f[$iSc] }
        if (-not $byApp.ContainsKey($key)) { $byApp[$key] = @{ ft = (New-Object System.Collections.Generic.List[double]); gapN = 0; gb = 0.0; gbn = 0; cb = 0.0; cbn = 0; modes = @{}; sync = 0; syncN = 0; tear = 0; tearN = 0; drop = 0; dispN = 0; lat = (New-Object System.Collections.Generic.List[double]); ae = 0.0; aen = 0 } }
        $e = $byApp[$key]
        $e.ft.Add($ft)
        # 5초 넘는 프레임 = 게임이 멈췄거나 내려가 있던 시간: 그래프 시간축에는 넣고(뒤쪽이 앞당겨지지 않게) FPS·끊김 계산에서는 뺌
        if ($ft -gt 5000) { $e.gapN++; continue }
        if ($null -ne $iGb -and $f.Length -gt $iGb) { $g = 0.0; if ([double]::TryParse($f[$iGb], $flt, $inv, [ref]$g)) { $e.gb += $g; $e.gbn++ } }
        if ($null -ne $iCpuB -and $f.Length -gt $iCpuB) { $g = 0.0; if ([double]::TryParse($f[$iCpuB], $flt, $inv, [ref]$g)) { $e.cb += $g; $e.cbn++ } }
        if ($null -ne $iPm -and $f.Length -gt $iPm) { $m = $f[$iPm]; if ($m -and $m -ne 'NA') { if ($e.modes.ContainsKey($m)) { $e.modes[$m]++ } else { $e.modes[$m] = 1 } } }
        if ($null -ne $iSync -and $f.Length -gt $iSync) { $si = 0; if ([int]::TryParse($f[$iSync], [ref]$si)) { $e.syncN++; if ($si -gt 0) { $e.sync++ } } }
        if ($null -ne $iTear -and $f.Length -gt $iTear) { if ($f[$iTear] -eq '1') { $e.tear++; $e.tearN++ } elseif ($f[$iTear] -eq '0') { $e.tearN++ } }
        # 화면에 못 나간 프레임: 1.x 는 Dropped=1, 2.x 이상은 표시 시간이 NA
        if ($null -ne $iDrop -and $f.Length -gt $iDrop) { $e.dispN++; if ($f[$iDrop] -eq '1') { $e.drop++ } }
        elseif ($null -ne $iDisp -and $f.Length -gt $iDisp) { $e.dispN++; if ($f[$iDisp] -eq 'NA' -or $f[$iDisp] -eq '') { $e.drop++ } }
        if ($null -ne $iLat -and $f.Length -gt $iLat -and $e.lat.Count -lt 50000) { $g = 0.0; if ([double]::TryParse($f[$iLat], $flt, $inv, [ref]$g) -and $g -gt 0 -and $g -lt 1000) { $e.lat.Add($g) } }
        if ($null -ne $iAe -and $f.Length -gt $iAe) { $g = 0.0; if ([double]::TryParse($f[$iAe], $flt, $inv, [ref]$g)) { $e.ae += [math]::Abs($g); $e.aen++ } }
      }
      $sr.Close(); $sr = $null
      }
      $pick = $null
      if ($gamePid) { $pick = @($byApp.Keys | Where-Object { $_ -match ('^[^|]*\|' + $gamePid + '(\||$)') } | Sort-Object { $byApp[$_].ft.Count } -Descending)[0] }
      if (-not $pick) { $pick = @($byApp.Keys | Where-Object { (($_ -split '\|')[0] -replace '\.exe$', '') -notmatch $skipRx } | Sort-Object { $byApp[$_].ft.Count } -Descending)[0] }
      if ($pick -and ($byApp[$pick].ft.Count - $byApp[$pick].gapN) -ge 30) {
        $pmApp = ($pick -split '\|')[0]; try { $pmPid = [int](($pick -split '\|')[1]) } catch {}
        $all = $byApp[$pick].ft.ToArray()
        $st = $null
        if ($pmFast) { try { $st = [PcbPm]::Stats($all) } catch { $st = $null } }
        if ($null -eq $st) {
        $arr = $all
        if ($byApp[$pick].gapN -gt 0) { $lst = New-Object System.Collections.Generic.List[double]; foreach ($x in $all) { if ($x -le 5000) { $lst.Add($x) } }; $arr = $lst.ToArray() }
        # 화면 멈춤: 1초 넘는 프레임(5초 넘는 공백 포함) 횟수·가장 긴 시간
        $frz = 0; $frzMax = 0.0; $gapMs = 0.0
        foreach ($x in $all) { if ($x -ge 1000) { $frz++; if ($x -gt $frzMax) { $frzMax = $x }; if ($x -gt 5000) { $gapMs += $x } } }
        $tot = 0.0; foreach ($x in $arr) { $tot += $x }
        $srt = $arr.Clone(); [Array]::Sort($srt)
        $n = $srt.Length
        $p = { param($q) $srt[[math]::Min($n - 1, [int][math]::Floor($q * ($n - 1)))] }
        $w1 = [math]::Max(1, [int][math]::Floor($n * 0.01)); $w01 = [math]::Max(1, [int][math]::Floor($n * 0.001))
        $s1 = 0.0; for ($k = $n - $w1; $k -lt $n; $k++) { $s1 += $srt[$k] }
        $s01 = 0.0; for ($k = $n - $w01; $k -lt $n; $k++) { $s01 += $srt[$k] }
        # 끊김: 바로 앞 프레임들의 이동 평균보다 2.5배 넘게 긴 프레임(장면이 무거워져 FPS가 천천히 내려가는 건 끊김이 아님). 최소 25ms
        # 이동 평균 창 = √(평균 프레임 시간)×10 프레임, 앞 프레임의 3배가 넘는 튀는 값은 앞 값으로 대신 넣어 평균이 끌려가지 않게 (CapFrameX 와 같은 정의)
        $win = [math]::Max(1, [int][math]::Round([math]::Sqrt($tot / $n) * 10))
        $stut = 0; $stutMs = 0.0; $lowMs = 0.0; $ws = 0.0; $contrib = New-Object 'double[]' $n
        for ($k = 0; $k -lt $n; $k++) {
          if ($gui -and ($k % 20000) -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
          $x = $arr[$k]; $cv = $x; if ($k -gt 0 -and $x -gt $arr[$k - 1] * 3) { $cv = $arr[$k - 1] }
          $contrib[$k] = $cv; $ws += $cv; if ($k -ge $win) { $ws -= $contrib[$k - $win] }
          $ma = $ws / [math]::Min($k + 1, $win)
          if ($x -gt [math]::Max(2.5 * $ma, 25)) { $stut++; $stutMs += $x } elseif ($x -gt 1000.0 / 60) { $lowMs += $x }
        }
        # 프레임 고르기: 연속 프레임 시간 차이 2ms 미만(부드러움)·8ms 이상(덜컥거림) 비율
        $dSmooth = 0; $dRough = 0
        for ($k = 1; $k -lt $n; $k++) { $d = [math]::Abs($arr[$k] - $arr[$k - 1]); if ($d -lt 2) { $dSmooth++ } elseif ($d -ge 8) { $dRough++ } }
        # 1초 단위 타임라인(공백 포함: 멈춘 초는 0fps)
        $tlF = New-Object System.Collections.Generic.List[int]; $tlM = New-Object System.Collections.Generic.List[double]
        $acc = 0.0; $bucket = 0; $cnt = 0; $mxf = 0.0
        foreach ($x in $all) {
          $acc += $x
          while ($acc -ge 1000.0 * ($bucket + 1)) { $tlF.Add($cnt); $tlM.Add($mxf); $bucket++; $cnt = 0; $mxf = 0.0 }
          $cnt++; if ($x -gt $mxf) { $mxf = $x }
        }
        $st = @{ n = $n; tot = $tot; med = (& $p 0.5); p99 = (& $p 0.99); max = $srt[$n - 1]; s1 = $s1; w1 = $w1; s01 = $s01; w01 = $w01; stut = $stut; stutMs = $stutMs; lowMs = $lowMs; smooth = $dSmooth; rough = $dRough; frz = $frz; frzMax = $frzMax; gapMs = $gapMs; fpsTl = $tlF.ToArray(); ftMaxTl = $tlM.ToArray() }
        }
        $n = $st.n; $tot = $st.tot
        $fps = [ordered]@{ frames = $n; avg = R1 ($n * 1000.0 / $tot); low1 = R1 (1000.0 / ($st.s1 / $st.w1)); low01 = R1 (1000.0 / ($st.s01 / $st.w01)); p50ms = R1 $st.med; p99ms = R1 $st.p99; maxms = R1 $st.max; stutters = $st.stut; stutterPerMin = R1 ($st.stut / ($tot / 60000.0)); stutterTimePct = R1 ($st.stutMs * 100 / $tot); below60Pct = R1 ($st.lowMs * 100 / $tot); smoothPct = R1 ($st.smooth * 100 / [math]::Max(1, $n - 1)); roughPct = R1 ($st.rough * 100 / [math]::Max(1, $n - 1)); freezeN = $st.frz; freezeMaxMs = [int]$st.frzMax; pauseS = R1 ($st.gapMs / 1000) }
        $fpsTl = @($st.fpsTl); $ftMaxTl = @($st.ftMaxTl | ForEach-Object { R1 $_ })
        $e = $byApp[$pick]
        if ($e.cbn -gt 0) { $cpuBusyRatio = R1 (($e.cb / $e.cbn) / ($tot / $n) * 100) }
        $pres = [ordered]@{}
        if ($e.modes.Count) { $top = @($e.modes.GetEnumerator() | Sort-Object Value -Descending)[0]; $pres.mode = [string]$top.Key; $pres.modePct = R1 ($top.Value * 100 / $n) }
        if ($e.syncN -gt 0) { $pres.vsync = ($e.sync / $e.syncN) -ge 0.9 }
        if ($e.tearN -gt 0) { $pres.tearing = ($e.tear / $e.tearN) -ge 0.5 }
        if ($e.dispN -gt 0) { $pres.droppedPct = R1 ($e.drop * 100 / $e.dispN); $pres.displayedFps = R1 (($e.dispN - $e.drop) * 1000.0 / $tot) }
        if ($e.aen -gt 0) { $pres.animErrMs = [math]::Round($e.ae / $e.aen, 2) }
        if ($pres.Count) { $present = $pres }
        if ($e.lat.Count -ge 20) { $la = $e.lat.ToArray(); [Array]::Sort($la); $latency = [ordered]@{ n = $la.Length; med = R1 $la[[int][math]::Floor(($la.Length - 1) / 2)]; p95 = R1 $la[[int][math]::Floor(($la.Length - 1) * 0.95)] } }
        if ($byApp[$pick].gbn -gt 0) { $gpuBusyRatio = R1 (($byApp[$pick].gb / $byApp[$pick].gbn) / ($tot / $n) * 100) }
      } else { $pmNote = '게임 프레임을 찾지 못함(게임이 실행 중이었는지 확인)' }
    } catch { $pmNote = 'PresentMon 결과를 읽지 못함' } finally { if ($sr) { $sr.Close() } }
  }
  Remove-Item $pmCsv -ErrorAction SilentlyContinue
}

# ---------- nvidia-smi 결과 ----------
$nvT = @(); $nvU = @(); $nvC = @(); $nvP = @(); $nvF = @(); $nvM = @(); $nvMc = @(); $nvPs = @(); $rsnN = 0; $rsnPcap = 0; $rsnTherm = 0; $rsnHw = 0
if (Test-Path $nvCsv) {
  $inv = [Globalization.CultureInfo]::InvariantCulture; $flt = [Globalization.NumberStyles]::Float
  foreach ($ln in (Get-Content $nvCsv)) {
    $f = @($ln.Split(',') | ForEach-Object { $_.Trim() })
    if ($f.Count -ge 5) {
      # [N/A](지원 안 하는 값)여도 그 초는 빈 칸($null)으로 넣어 FPS 그래프와 시간축이 어긋나지 않게 (평균·최대는 빈 칸을 빼고 계산)
      $num = { param($s) $v = 0.0; if ([double]::TryParse($s, $flt, $inv, [ref]$v)) { $v } else { $null } }
      $nvT += ,(& $num $f[0]); $nvU += ,(& $num $f[1]); $nvC += ,(& $num $f[2]); $nvP += ,(& $num $f[3]); $nvF += ,(& $num $f[4])
      if ($f.Count -ge 8) {
        $nvM += ,(& $num $f[5]); $nvMc += ,(& $num $f[6])
        if ($f[7] -match '^P\d+$') { $nvPs += $f[7] }
      }
      # 클럭 제한 이유 비트: 0x4 전력 한도(SW Power Cap), 0x20·0x40 발열, 0x8·0x80 하드웨어 감속(전원부·파워 이상)
      if ($f.Count -ge 9 -and $f[8] -match '0x([0-9a-fA-F]+)') {
        $bits = [Convert]::ToUInt64($matches[1], 16); $rsnN++
        if ($bits -band 0x4) { $rsnPcap++ }
        if ($bits -band 0x60) { $rsnTherm++ }
        if ($bits -band 0x88) { $rsnHw++ }
      }
    }
  }
  Remove-Item $nvCsv -ErrorAction SilentlyContinue
}

# ---------- 요약 ----------
$cpuA = @($tl | ForEach-Object { $_.cpu }); $coreA = @($tl | ForEach-Object { $_.core }); $gpuA = @($tl | ForEach-Object { $_.gpu }); $memA = @($tl | ForEach-Object { $_.mem })
if (@($nvU | Where-Object { $null -ne $_ }).Count) { $gpuUse = $nvU } else { $gpuUse = $gpuA }
function PingSum($vals) {
  $all = @($vals | Where-Object { $null -ne $_ })
  if (-not $all.Count) { return $null }
  $ok = @($all | Where-Object { $_ -ge 0 }); $lost = $all.Count - $ok.Count
  $o = [ordered]@{ n = $all.Count; loss = R1 ($lost * 100.0 / $all.Count) }
  if ($ok.Count) {
    $o.avg = Avg $ok; $o.max = Mx $ok
    $j = 0.0; for ($k = 1; $k -lt $ok.Count; $k++) { $j += [math]::Abs($ok[$k] - $ok[$k - 1]) }
    if ($ok.Count -gt 1) { $o.jitter = R1 ($j / ($ok.Count - 1)) } else { $o.jitter = 0 }
    $o.spikes = @($ok | Where-Object { $_ -gt ($o.avg + 50) }).Count
  }
  return $o
}
$ping = [ordered]@{ gwHost = $gateway; extHost = $extHost; gsHost = $gameSrv; gw = (PingSum @($tl | ForEach-Object { $_.gw })); ext = (PingSum @($tl | ForEach-Object { $_.ext })); gs = (PingSum @($tl | ForEach-Object { $_.gs })) }

$gpuName = $null; $hz = $null; $resW = $null; $resH = $null
try { $vc = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Microsoft Basic|Remote|Virtual|Parsec' } | Sort-Object { [int]([int]$_.CurrentRefreshRate -gt 1) }, { [int]($_.Name -match 'NVIDIA|AMD|Radeon|Arc') } -Descending); if ($vc.Count) { $v0 = $vc | Select-Object -First 1; $gpuName = $v0.Name; $hz = [int]$v0.CurrentRefreshRate; $resW = [int]$v0.CurrentHorizontalResolution; $resH = [int]$v0.CurrentVerticalResolution } } catch {}
$cpuName = $null; try { $cpuName = ((Get-CimInstance Win32_Processor | Select-Object -First 1).Name -replace '\s+', ' ').Trim() } catch {}
$ramGB = $null; try { $ramGB = [math]::Round(((Get-CimInstance Win32_PhysicalMemory | Measure-Object -Property Capacity -Sum).Sum) / 1GB) } catch {}

$gpu = [ordered]@{ utilAvg = (Avg $gpuUse); utilMax = (Mx $gpuUse) }
if (@($nvT | Where-Object { $null -ne $_ }).Count) {
  $gpu.tempAvg = Avg $nvT; $gpu.tempMax = Mx $nvT; $gpu.powerAvg = Avg $nvP; $gpu.fanMax = Mx $nvF
  $third = [math]::Max(1, [int][math]::Floor($nvC.Count / 3))
  if ($nvC.Count -ge 6) { $gpu.clockStart = Avg ($nvC[0..($third - 1)]); $gpu.clockEnd = Avg ($nvC[($nvC.Count - $third)..($nvC.Count - 1)]) }
  $gpu.powerMax = Mx $nvP
}
if (@($nvM | Where-Object { $null -ne $_ }).Count) { $gpu.vramUsedMax = [int](Mx $nvM); $gpu.vramUsedAvg = [int](Avg $nvM) }
if (@($nvMc | Where-Object { $null -ne $_ }).Count) { $gpu.memClockAvg = [int](Avg $nvMc) }
if ($nvPs.Count) { $gpu.pstate = ($nvPs | Group-Object | Sort-Object Count -Descending | Select-Object -First 1).Name }
if ($rsnN -gt 0) { $gpu.powerCapPct = R1 ($rsnPcap * 100.0 / $rsnN); $gpu.thermalPct = R1 ($rsnTherm * 100.0 / $rsnN); $gpu.hwSlowPct = R1 ($rsnHw * 100.0 / $rsnN) }
if ($nvInfo) {
  $gpu.nvName = $nvInfo.name; $gpu.driver = $nvInfo.driver
  $tmp = 0.0; if ([double]::TryParse($nvInfo.vramTotal, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$tmp)) { $gpu.vramTotal = [int]$tmp }
  if ([double]::TryParse($nvInfo.powerLimit, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$tmp)) { $gpu.powerLimit = R1 $tmp }
  if ($nvInfo.pcieWidthMax -match '^\d+$') { $gpu.pcieWidthMax = [int]$nvInfo.pcieWidthMax; $gpu.pcieGenMax = $nvInfo.pcieGenMax }
}
if ($pcieNow -and $pcieNow.width -match '^\d+$') { $gpu.pcieWidth = [int]$pcieNow.width; $gpu.pcieGen = $pcieNow.gen }

# 게임 창이 맨 앞에 없던 시간(Alt+Tab·다른 창·바탕 화면): 그동안의 FPS·사용률은 낮게 기록될 수 있음
$awayS = $null
$gameIds = @(@($gamePid, $pmPid) | Where-Object { $_ })
if ($gameIds.Count) {
  $fgK = @($tl | Where-Object { $_.fg })
  # 옛 UWP 앱은 창 주인이 ApplicationFrameHost 라서 게임으로 봄
  $uwp = @{}; foreach ($q in @($fgK | ForEach-Object { $_.fg } | Select-Object -Unique)) { try { if ((Get-Process -Id $q -ErrorAction Stop).ProcessName -eq 'ApplicationFrameHost') { $uwp[$q] = 1 } } catch {} }
  if ($fgK.Count) { $awayS = @($fgK | Where-Object { $gameIds -notcontains $_.fg -and -not $uwp.ContainsKey($_.fg) }).Count }
}
$verd = New-Object System.Collections.ArrayList
$bottle = '판단 어려움'
$gu = $gpu.utilAvg; $ca = Avg $coreA
# 게임 자체·드라이버 FPS 제한(서든 200 등)에 붙어 있는지: 흔한 상한값 ±2.5fps, 그래픽이 꽉 차지 않았을 때 (웹 앱 판정과 같은 기준)
$capAt = $null
if ($fps -and $fps.avg -and -not ($null -ne $gu -and $gu -ge 90)) { foreach ($c in @(60, 75, 100, 120, 144, 165, 200, 240, 300, $hz)) { if ($c -and [math]::Abs($fps.avg - $c) -lt 2.5) { $capAt = $c; break } } }
if ($null -ne $gu) {
  if ($gu -ge 90) { $bottle = '그래픽' }
  elseif ($null -ne $ca -and $ca -ge 85) { $bottle = 'CPU' }
  elseif ($capAt) { $bottle = ('프레임 제한 {0}fps(게임·드라이버 FPS 제한 또는 수직 동기화)' -f $capAt) }
  elseif ($gu -lt 75) { $bottle = 'CPU 또는 게임 엔진' }
  else { $bottle = '여유 있음' }
}
if ($null -ne $gpuBusyRatio) { if ($gpuBusyRatio -ge 90) { $bottle = '그래픽' } elseif ($gpuBusyRatio -lt 70 -and $bottle -eq '그래픽') { $bottle = 'CPU 또는 게임 엔진' } }
if ($null -ne $gpuBusyRatio -and $null -ne $cpuBusyRatio -and $gpuBusyRatio -lt 75 -and $cpuBusyRatio -ge 85 -and -not $capAt) { $bottle = 'CPU' }
if ($fps) {
  if ($hz -and $fps.avg -lt $hz * 0.9 -and -not $capAt) { [void]$verd.Add(('평균 {0}fps로 모니터 {1}Hz보다 낮음 (병목: {2})' -f $fps.avg, $hz, $bottle)) }
  # 60~165 에 묶이고 모니터가 더 빠르면 보통 게임 옵션의 FPS 제한·수직 동기화 설정 (200·240·300 은 게임 엔진 상한인 경우가 많아 알리지 않음)
  if ($capAt -and $hz -and $capAt -lt $hz * 0.9 -and $capAt -le 165) { [void]$verd.Add(('FPS가 {0}에 묶여 있음(모니터 {1}Hz) - 게임 옵션의 FPS 제한·수직 동기화, 그래픽 드라이버의 최대 프레임 속도 설정 확인' -f $capAt, $hz)) }
  if ($fps.stutterPerMin -ge 6) { [void]$verd.Add(('끊김(스터터) 분당 {0}회 - 저장 장치·백그라운드 프로그램·램 확인' -f $fps.stutterPerMin)) }
  if ($fps.low1 -lt $fps.avg * 0.5) { [void]$verd.Add(('1% 최저 {0}fps가 평균의 절반 미만 - 순간 프레임 급락' -f $fps.low1)) }
  if ($fps.stutterTimePct -ge 2 -and $fps.stutterPerMin -lt 6) { [void]$verd.Add(('끊긴 프레임이 전체 시간의 {0}% - 짧지만 큰 멈춤, 저장 장치·백그라운드 프로그램 확인' -f $fps.stutterTimePct)) }
  if ($fps.freezeN -ge 1) {
    $fz = ('게임 화면이 1초 넘게 멈춘 적 {0}번(가장 길게 {1}초)' -f $fps.freezeN, (R1 ($fps.freezeMaxMs / 1000)))
    if ($null -ne $awayS -and $awayS -ge 3) { $fz += ' - 게임을 내려 둔(Alt+Tab) 시간일 수 있어요' } else { $fz += ' - 저장 장치·램 부족·그래픽 드라이버 오류(이벤트 뷰어의 디스플레이 드라이버 기록) 확인' }
    [void]$verd.Add($fz)
  }
  if ($fps.roughPct -ge 10) { [void]$verd.Add(('프레임 시간이 고르지 않음(앞 프레임과 8ms 넘게 차이 {0}%) - 화면이 덜컥거려 보일 수 있음' -f $fps.roughPct)) }
}
if ($present) {
  if ($present.mode -match 'Copy') { [void]$verd.Add(('게임이 창 모드(복사 방식: {0})로 실행 중 - 게임 옵션을 전체 화면으로 바꾸면 FPS·입력 지연이 좋아져요' -f $present.mode)) }
  if ($present.vsync -and $fps -and $hz -and $fps.avg -lt $hz * 0.9) { [void]$verd.Add('수직 동기화(V-Sync) 켜짐 + FPS가 주사율보다 낮음 - 프레임이 반토막으로 떨어지거나 입력 지연이 커질 수 있어요. 게임·드라이버에서 끄세요') }
  if ($null -ne $present.droppedPct -and $present.droppedPct -ge 10 -and $fps -and $hz -and $fps.avg -lt $hz) { [void]$verd.Add(('화면에 못 나간 프레임 {0}% (FPS가 주사율보다 낮은데도) - 창 모드·수직 동기화·오버레이 프로그램 확인' -f $present.droppedPct)) }
}
if ($null -ne $awayS -and $awayS -ge 3) { [void]$verd.Add(('측정 중 {0}초 동안 게임 창이 맨 앞에 없었어요(Alt+Tab·다른 창) - 그동안 FPS·사용률이 낮게 기록됐을 수 있어요. 측정 중에는 게임만 하세요' -f $awayS)) }
if ($latency -and $latency.med -ge 50) { [void]$verd.Add(('입력 지연(마우스·키보드→화면) 중간 {0}ms - 게임 옵션의 저지연 모드(엔비디아 리플렉스 등)·전체 화면·수직 동기화 끄기 확인' -f $latency.med)) }
if ($gpu.tempMax -ge 85) { [void]$verd.Add(('그래픽카드 최고 {0}°C - 먼지 청소·팬 확인' -f $gpu.tempMax)) }
if ($gpu.clockStart -and $gpu.clockEnd -and $gpu.clockEnd -lt $gpu.clockStart * 0.9 -and $gpu.tempMax -ge 80) { [void]$verd.Add(('그래픽 클럭이 {0}→{1}MHz로 떨어짐 - 발열로 성능 저하(스로틀링) 의심' -f $gpu.clockStart, $gpu.clockEnd)) }
# CPU 클럭: 처음(4~18초)과 마지막 1/3 비교. 28초쯤부터 크게 떨어지면 PL1(장기 전력) 제한이나 발열 의심
$clkA = @($tl | ForEach-Object { $_.clk }); $clkStart = $null; $clkEnd = $null
$clkOk = @($clkA | Where-Object { $_ -gt 0 })
if ($clkOk.Count -ge 30) {
  $clkStart = Avg ($clkA[4..17] | Where-Object { $_ -gt 0 })
  $clkEnd = Avg ($clkA[([int]($clkA.Count * 2 / 3))..($clkA.Count - 1)] | Where-Object { $_ -gt 0 })
  if ($clkStart -and $clkEnd -and $clkEnd -lt $clkStart * 0.85 -and (Avg $coreA) -ge 50) { [void]$verd.Add(('게임 중 CPU 클럭이 {0}→{1}MHz로 떨어짐 - 전원 제한(PL1: K 없는 인텔은 65W로 묶이는 경우 많음)이나 CPU 발열 확인' -f $clkStart, $clkEnd)) }
}
# nvidia-smi 판정: 발열·하드웨어 감속·VRAM 부족·PCIe 레인 부족
if ($gpu.thermalPct -ge 10) { [void]$verd.Add(('그래픽카드가 발열로 클럭을 낮춘 시간 {0}% - 먼지 청소·팬·서멀 확인' -f $gpu.thermalPct)) }
if ($gpu.hwSlowPct -ge 5) { [void]$verd.Add(('그래픽카드 하드웨어 감속 {0}% - 보조 전원 케이블·파워 용량·전원부 확인' -f $gpu.hwSlowPct)) }
if ($gpu.vramUsedMax -and $gpu.vramTotal -and $gpu.vramUsedMax -ge $gpu.vramTotal * 0.95) { [void]$verd.Add(('그래픽 메모리(VRAM) 거의 가득 참 ({0}/{1}MB) - 텍스처 옵션 낮추기' -f $gpu.vramUsedMax, $gpu.vramTotal)) }
if ($gpu.pcieWidth -and $gpu.pcieWidthMax -and $gpu.pcieWidth -lt $gpu.pcieWidthMax) { [void]$verd.Add(('그래픽카드 PCIe 연결 x{0} (최대 x{1}) - 슬롯을 끝까지 꽂았는지·라이저 케이블·메인보드 첫 번째 슬롯 확인' -f $gpu.pcieWidth, $gpu.pcieWidthMax)) }
if ((Mx $memA) -ge 90) { [void]$verd.Add(('메모리 사용 최고 {0}% - 램 부족으로 끊김 가능' -f (Mx $memA))) }
# 응답이 하나도 없으면(100% 손실) 핑 차단이거나 연결 끊김 → 불안정과 구분
# 120번 넘게 재므로 한 번 손실(1% 미만)은 공유기 특성일 수 있어 제외 (웹 판정과 같음)
if ($ping.gw -and $ping.gw.loss -ge 100) { [void]$verd.Add('게임 중 게이트웨이 핑 응답 없음 - 공유기·스위치가 핑을 막았거나 연결 문제(게임이 정상이면 핑 차단)') }
elseif ($ping.gw -and ($ping.gw.loss -ge 2 -or ($ping.gw.avg -gt 5))) { [void]$verd.Add(('게임 중 게이트웨이 핑 이상(평균 {0}ms, 손실 {1}%) - 매장 안 네트워크 문제' -f $ping.gw.avg, $ping.gw.loss)) }
if ($ping.ext -and $ping.ext.loss -ge 100) { [void]$verd.Add('게임 중 외부(KT DNS) 핑 응답 없음 - 방화벽의 핑 차단 또는 인터넷 끊김(게임이 정상이면 핑 차단)') }
elseif ($ping.ext -and ($ping.ext.loss -ge 2 -or $ping.ext.spikes -ge 3)) { $sp = ''; if ($null -ne $ping.ext.spikes) { $sp = (', 튐 {0}회' -f $ping.ext.spikes) }; [void]$verd.Add(('게임 중 외부 핑 불안정(손실 {0}%{1})' -f $ping.ext.loss, $sp)) }
if (-not $verd.Count) { [void]$verd.Add('측정 중 눈에 띄는 문제가 없어요') }

$result = [ordered]@{
  v = 1; kind = 'game'; seat = $seatVal; computer = $computer; time = $stamp.ToString('yyyy-MM-dd HH:mm'); durationS = $Seconds
  app = $(if ($pmApp) { $pmApp } else { $gameExe }); admin = $isAdmin; pmUsed = [bool]$pmProc; pmNote = $pmNote; awayS = $awayS
  cpuName = $cpuName; gpuName = $gpuName; ramGB = $ramGB; hz = $hz; resW = $resW; resH = $resH
  fps = $fps; gpuBusyPct = $gpuBusyRatio; cpuBusyPct = $cpuBusyRatio; present = $present; latency = $latency; bottleneck = $bottle
  cpu = [ordered]@{ avg = (Avg $cpuA); max = (Mx $cpuA); coreAvg = (Avg $coreA); coreMax = (Mx $coreA); clockStart = $clkStart; clockEnd = $clkEnd }
  gpu = $gpu; mem = [ordered]@{ avg = (Avg $memA); max = (Mx $memA) }; ping = $ping
  tl = [ordered]@{ vram = [object[]]$nvM; power = [object[]]$nvP; clk = [object[]]$clkA; fps = [object[]]$fpsTl; ftMax = [object[]]$ftMaxTl; cpu = [object[]]$cpuA; core = [object[]]$coreA; gpu = [object[]]$gpuUse; temp = [object[]]$nvT; mem = [object[]]$memA; gw = [object[]]@($tl | ForEach-Object { $_.gw }); ext = [object[]]@($tl | ForEach-Object { $_.ext }) }
  verdicts = [object[]]$verd
}

$script:capture = $true
Say ''
Say '==============================================' Cyan
Say ('  게임: {0}' -f $result.app)
if ($fps) {
  Say ('  평균 {0}fps · 1% 최저 {1}fps · 0.1% 최저 {2}fps' -f $fps.avg, $fps.low1, $fps.low01) Green
  Say ('  프레임 시간 중간 {0}ms · 상위 1% {1}ms · 최대 {2}ms · 끊김 {3}회 (끊긴 시간 {4}%)' -f $fps.p50ms, $fps.p99ms, $fps.maxms, $fps.stutters, $fps.stutterTimePct)
  Say ('  프레임 고르기: 부드러움(앞 프레임과 2ms 미만 차이) {0}% · 덜컥거림(8ms 이상) {1}% · 60fps 아래로 떨어진 시간 {2}%' -f $fps.smoothPct, $fps.roughPct, $fps.below60Pct)
  if ($fps.freezeN) { $px = ''; if ($fps.pauseS -gt 0) { $px = (' (5초 넘게 멈춘 {0}초는 FPS 계산에서 뺌)' -f $fps.pauseS) }; Say ('  화면 멈춤(1초 이상) {0}번 · 가장 길게 {1}초{2}' -f $fps.freezeN, (R1 ($fps.freezeMaxMs / 1000)), $px) Yellow }
  if ($present) {
    $vs = '알 수 없음'; if ($null -ne $present.vsync) { $vs = $(if ($present.vsync) { '켜짐' } else { '꺼짐' }) }
    $dp = ''; if ($null -ne $present.droppedPct) { $dp = (' · 화면에 못 나간 프레임 {0}% (화면 표시 {1}fps)' -f $present.droppedPct, $present.displayedFps) }
    Say ('  표시 방식: {0} · 수직 동기화 {1}{2}' -f $present.mode, $vs, $dp)
  }
  if ($latency) { Say ('  입력 지연(마우스·키보드→화면): 중간 {0}ms · 상위 5% {1}ms' -f $latency.med, $latency.p95) }
  if ($null -ne $gpuBusyRatio -or $null -ne $cpuBusyRatio) { Say ('  프레임 시간 중 그래픽 작업 {0}% · CPU 작업 {1}% (90% 넘는 쪽이 병목)' -f $gpuBusyRatio, $cpuBusyRatio) }
} else { if ($pmNote) { Say ('  FPS: 측정 안 됨 - {0}' -f $pmNote) Yellow } else { Say '  FPS: 측정 안 됨' Yellow } }
if ($awayS) { Say ('  게임 창이 맨 앞에 없던 시간: {0}초 / {1}초' -f $awayS, $Seconds) }
if ($clkStart) { Say ('  CPU 실제 클럭: 처음 {0}MHz → 끝 {1}MHz' -f $clkStart, $clkEnd) }
Say ('  CPU 평균 {0}% (가장 바쁜 코어 평균 {1}%) · 그래픽 평균 {2}% · 메모리 최고 {3}%' -f $result.cpu.avg, $result.cpu.coreAvg, $gpu.utilAvg, $result.mem.max)
if ($gpu.tempMax) { Say ('  그래픽 온도 평균 {0}°C · 최고 {1}°C' -f $gpu.tempAvg, $gpu.tempMax) }
if ($gpu.powerAvg) { $pl = ''; if ($gpu.powerLimit) { $pl = (' / 한도 {0}W' -f $gpu.powerLimit) }; Say ('  그래픽 전력 평균 {0}W · 최고 {1}W{2}' -f $gpu.powerAvg, $gpu.powerMax, $pl) }
if ($gpu.vramUsedMax) { $vt = ''; if ($gpu.vramTotal) { $vt = (' / {0}MB' -f $gpu.vramTotal) }; Say ('  그래픽 메모리(VRAM) 최대 {0}MB{1}' -f $gpu.vramUsedMax, $vt) }
if ($null -ne $gpu.powerCapPct) { Say ('  클럭 제한: 전력 한도 {0}% · 발열 {1}% · 하드웨어 감속 {2}% (측정 시간 중)' -f $gpu.powerCapPct, $gpu.thermalPct, $gpu.hwSlowPct) }
if ($gpu.pcieWidth) { Say ('  PCIe: Gen{0} x{1} (최대 Gen{2} x{3}) · 드라이버 {4}' -f $gpu.pcieGen, $gpu.pcieWidth, $gpu.pcieGenMax, $gpu.pcieWidthMax, $gpu.driver) }
function PingLine($label, $o) {
  if (-not $o) { return }
  if ($null -eq $o.avg) { Say ('  {0} 핑: 응답 없음 (손실 {1}%)' -f $label, $o.loss) Yellow }
  else { Say ('  {0} 핑 평균 {1}ms · 최대 {2}ms · 손실 {3}%' -f $label, $o.avg, $o.max, $o.loss) }
}
PingLine '게이트웨이' $ping.gw
PingLine '외부(KT DNS)' $ping.ext
if ($gameSrv) { PingLine ('게임 서버({0})' -f $gameSrv) $ping.gs }
Say ('  병목: {0}' -f $bottle)
foreach ($v in $verd) { Say ('  - ' + $v) Yellow }

$json = $result | ConvertTo-Json -Depth 6 -Compress
$code = 'PCBANGG1:' + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
$copied = $false
try { Set-Clipboard -Value $code -ErrorAction Stop; $copied = $true } catch { $code | clip.exe; $copied = ($LASTEXITCODE -eq 0) }
$tag = $(if ($null -ne $seatVal) { 'seat-' + $seatVal } else { $computer })
$tag = ([string]$tag) -replace '[\\/:*?"<>|\s]', '_'  # 파일 이름에 못 쓰는 글자(-Seat "A/3" 등) 정리
$fname = ('game-{0}-{1}.txt' -f $tag, $stamp.ToString('yyyyMMdd-HHmm'))
$desk = Join-Path ([Environment]::GetFolderPath('Desktop')) $fname
try { $code | Out-File -FilePath $desk -Encoding ascii -ErrorAction Stop; Say ('  결과 파일: {0}' -f $desk) } catch {}
if ($Share) {
  # 연결 안 되는 공유 폴더에서 오래 멈추지 않도록 별도 작업으로 10초까지만 기다림
  $job = Start-Job -ScriptBlock { param($sh, $fn, $cd) try { if (-not (Test-Path $sh)) { New-Item -ItemType Directory -Path $sh -Force | Out-Null }; $cd | Out-File -FilePath (Join-Path $sh $fn) -Encoding ascii -ErrorAction Stop; 'OK' } catch { 'ERR' } } -ArgumentList $Share, $fname, $code
  $done = Wait-Job $job -Timeout 10
  $res = $null; if ($done) { $res = Receive-Job $job }
  Remove-Job $job -Force -ErrorAction SilentlyContinue
  if ($res -eq 'OK') { Say ('  공유 폴더에도 저장: {0}' -f (Join-Path $Share $fname)) Green } else { Say '  공유 폴더 저장 실패(권한·경로·연결 확인)' Red }
}
if ($copied) { Say '  결과 코드를 클립보드에 복사했어요. 웹 앱 [실전 테스트] 탭에 붙여넣으세요.' Green }
Say '==============================================' Cyan
Say ''
$script:capture = $false
if ($gui) {
  $script:pfAllowClose = $true
  try { if ($script:pf -and -not $script:pf.IsDisposed) { $script:pf.Close(); $script:pf.Dispose() } } catch {}
  try { ShowResult $result $script:capLines $code $desk } catch { $gui = $false; ShowConsole; Say ('결과 창을 열지 못했어요: {0}' -f $_.Exception.Message) Yellow }
}
# bat 으로 콘솔 모드 실행이면 결과를 읽을 수 있게 기다림(bat 은 더 이상 pause 하지 않음)
if (-not $gui -and $env:PCB_BAT) { ShowConsole; try { [void](Read-Host '엔터를 누르면 닫혀요') } catch {} }
exit 0
