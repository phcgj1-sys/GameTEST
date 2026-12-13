# PC방 게임 점검 - 윈도우 점검 프로그램 (Windows PowerShell 5.1 이상)
# 이 PC의 부품 정보와 네트워크(게이트웨이/외부 핑, 게임사 서버 접속 시간)를 측정해
# 결과 코드(PCBANG1:...)를 클립보드에 복사합니다. 정보를 어디로도 전송하지 않습니다.
# 핑 대상에게 보내는 짧은 신호(ICMP, TCP 접속)만 나갑니다.
#
# 옵션 (pc-check.bat 뒤에 붙여도 됩니다):
#   -Seat 23                  좌석 번호 (없으면 컴퓨터 이름 끝의 숫자: PC-023 -> 23)
#   -Share \\SERVER\pcbang    결과를 이 폴더에도 seat-23.txt 로 저장 (사장님이 모든 좌석 결과를 모을 때)
#   이 파일 옆 pc-check.config 에 share=\\SERVER\pcbang 한 줄을 써 두어도 됩니다.
#   -NoGui                    창 화면 없이 콘솔로만 진행

param(
  [string]$Seat = '',
  [string]$Share = '',
  [switch]$NoGui
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
try { if ([Console]::OutputEncoding.CodePage -ne 949 -and [Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage -eq 949) { [Console]::OutputEncoding = [Text.Encoding]::GetEncoding(949) } } catch {}
Remove-TypeData System.Array -ErrorAction SilentlyContinue

function Say($t, $c) { if ($c) { Write-Host $t -ForegroundColor $c } else { Write-Host $t }; if ($script:pf) { UiLog ([string]$t) } }

# ---------- 창 화면(GUI) ----------
# 윈도우 기본 WinForms 사용(설치 필요 없음). 창을 못 띄우면 기존 콘솔 방식으로 진행
$gui = $false
# 콘솔 창 보이기/숨기기(bat 은 콘솔을 숨긴 채 시작함. 창 화면을 못 쓰면 콘솔을 다시 보여 줌)
$script:conOk = $false
try { Add-Type -Name Win -Namespace PcbCon -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n); [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid); [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] list, uint n);' -IgnoreWarnings -ErrorAction Stop; $script:conOk = $true } catch {}
function ShowConsole { if (-not $script:conOk) { return $false }; try { $h = [PcbCon.Win]::GetConsoleWindow(); if ($h -ne [IntPtr]::Zero) { [void][PcbCon.Win]::ShowWindow($h, 5); return $true } } catch {}; return $false }
# 콘솔로 진행해야 하는데 bat 이 숨긴 콘솔을 다시 보여 줄 수 없으면(보안 정책으로 Add-Type 이 막힌 PC 등) 보이지 않는 창에서 입력을 기다리지 않게 끝냄 → bat 이 오류 창을 띄움
function NeedConsole { if (-not (ShowConsole) -and $env:PCB_HIDE) { exit 1 } }
if (-not $NoGui) { try { Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop; [System.Windows.Forms.Application]::EnableVisualStyles(); $gui = $true } catch { $gui = $false } }
if (-not $gui) { NeedConsole }
# 바로가기(인수 포함)·관리자 권한으로 실행 등으로 cmd 가 이 프로그램만을 위해 콘솔을 만든 경우(콘솔에 cmd·PowerShell 뿐)에도 콘솔을 숨김.
# PowerShell·명령 프롬프트 창에서 실행했으면 그 창(콘솔을 같이 쓰는 프로그램이 더 있음)은 그대로 둠
if ($gui -and $env:PCB_MAYHIDE -and -not $env:PCB_HIDE -and $script:conOk) {
  try { $cl = New-Object 'uint32[]' 8; if ([PcbCon.Win]::GetConsoleProcessList($cl, 8) -le 2) { $h = [PcbCon.Win]::GetConsoleWindow(); if ($h -ne [IntPtr]::Zero) { [void][PcbCon.Win]::ShowWindow($h, 0); $env:PCB_HIDE = 'self' } } } catch {}
}
# 한 번에 하나만: 두 번 누르면 창이 두 개 뜨고 핑·접속 시간 측정이 서로 섞임
$script:mtx = $null; $own = $true
try { $script:mtx = New-Object System.Threading.Mutex($false, 'Local\pcbang_pc_check'); $own = $script:mtx.WaitOne(0) }
catch { $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }; $own = -not ($ex -is [System.UnauthorizedAccessException]) }
if (-not $own) {
  $msg = 'PC 점검이 이미 실행 중이에요. 먼저 띄운 창(작업 표시줄)을 확인하세요.'
  if ($gui) { try { [void][System.Windows.Forms.MessageBox]::Show($msg, 'PC방 게임 점검') } catch {} } else { Say $msg Yellow; if ($env:PCB_BAT) { try { [void](Read-Host '엔터를 누르면 닫혀요') } catch {} } }
  exit 0
}
$uiFont = $null; $uiBig = $null
if ($gui) { $uiFont = New-Object System.Drawing.Font('Malgun Gothic', 10); $uiBig = New-Object System.Drawing.Font('Malgun Gothic', 14, [System.Drawing.FontStyle]::Bold) }
$script:pf = $null; $script:pfAllowClose = $false; $script:pPhase = $null; $script:pBar = $null; $script:pLog = $null
function UiLabel($form, $text, $x, $y, $w, $h) { $l = New-Object System.Windows.Forms.Label; $l.Text = $text; $l.SetBounds($x, $y, $w, $h); $form.Controls.Add($l); return $l }
function UiButton($form, $text, $x, $y, $w) { $b = New-Object System.Windows.Forms.Button; $b.Text = $text; $b.SetBounds($x, $y, $w, 34); $form.Controls.Add($b); return $b }
# 진행 창: 단계 제목([3/9] ...)은 위에 크게, 나머지 줄은 기록 칸에 쌓음
function UiLog($line) {
  try {
    if ($script:pf.IsDisposed) { $script:pf = $null; return }
    if ($line -match '^\[(\d)/9\]\s*(.+)$') { $script:pPhase.Text = ('{0}/9  {1}' -f $matches[1], ($matches[2] -replace '\s*\(.*$', '')); $script:pBar.Value = [int]([int]$matches[1] * 100 / 9) }
    if ($line -notmatch '^=+$') { $script:pLog.AppendText($line.TrimEnd() + "`r`n") }
    [System.Windows.Forms.Application]::DoEvents()
  } catch {}
}
# 기다리는 동안에도 창이 멈추지 않게 메시지를 처리하며 쉼
function Nap($ms) {
  if (-not $script:pf) { Start-Sleep -Milliseconds $ms; return }
  $end = [DateTime]::Now.AddMilliseconds($ms)
  do { [System.Windows.Forms.Application]::DoEvents(); $left = ($end - [DateTime]::Now).TotalMilliseconds; if ($left -gt 0) { Start-Sleep -Milliseconds ([int][math]::Min(40, $left)) } } while ([DateTime]::Now -lt $end)
}
function ShowProgress($sub) {
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'PC방 게임 점검 - 점검 중'; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.Font = $uiFont
  $f.ClientSize = New-Object System.Drawing.Size(560, 400)
  $script:pPhase = UiLabel $f '준비 중...' 18 12 530 30; $script:pPhase.Font = $uiBig; $script:pPhase.AutoEllipsis = $true
  [void](UiLabel $f $sub 18 44 530 22)
  $script:pBar = New-Object System.Windows.Forms.ProgressBar; $script:pBar.SetBounds(18, 70, 524, 20); $script:pBar.Minimum = 0; $script:pBar.Maximum = 100; $f.Controls.Add($script:pBar)
  $script:pLog = New-Object System.Windows.Forms.TextBox; $script:pLog.Multiline = $true; $script:pLog.ReadOnly = $true; $script:pLog.ScrollBars = 'Vertical'
  $script:pLog.Font = New-Object System.Drawing.Font('Malgun Gothic', 9); $script:pLog.SetBounds(18, 100, 524, 284); $f.Controls.Add($script:pLog)
  $f.Add_FormClosing({ param($s, $e) if (-not $script:pfAllowClose) { $e.Cancel = $true; $a = [System.Windows.Forms.MessageBox]::Show('점검을 멈추고 닫을까요?', 'PC방 게임 점검', 'YesNo', 'Question'); if ($a -eq [System.Windows.Forms.DialogResult]::Yes) { [Environment]::Exit(0) } } })
  $f.Show(); [System.Windows.Forms.Application]::DoEvents()
  $script:pf = $f
}
function ShowResult($warnList, $okList, $notes, $code, $filePath) {
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'PC방 게임 점검 - 결과'; $f.StartPosition = 'CenterScreen'; $f.Font = $uiFont; $f.TopMost = $true
  $f.ClientSize = New-Object System.Drawing.Size(620, 580); $f.MinimumSize = New-Object System.Drawing.Size(520, 420)
  $big = UiLabel $f '' 18 12 580 32; $big.Font = $uiBig
  if ($warnList.Count) { $big.Text = ('손볼 곳 {0}개' -f $warnList.Count); $big.ForeColor = [System.Drawing.Color]::DarkOrange }
  else { $big.Text = '특별히 손볼 곳이 없어요'; $big.ForeColor = [System.Drawing.Color]::SeaGreen }
  # 항목마다 줄바꿈(긴 경고의 뒤쪽 조치 방법까지 보이게). 읽기 전용, 둘째 줄부터는 표시(▲·○) 뒤에 맞춰 들여 씀
  $rt = New-Object System.Windows.Forms.RichTextBox; $rt.ReadOnly = $true; $rt.WordWrap = $true; $rt.DetectUrls = $false; $rt.ScrollBars = 'Vertical'
  $rt.BorderStyle = 'FixedSingle'; $rt.BackColor = [System.Drawing.SystemColors]::Window
  $rt.SetBounds(18, 50, 584, 340); $rt.Anchor = 'Top, Bottom, Left, Right'
  $f.Controls.Add($rt)
  $items = New-Object System.Collections.ArrayList
  foreach ($w in $warnList) { [void]$items.Add(@('▲ ', [string]$w, [System.Drawing.Color]::DarkOrange)) }
  foreach ($k in $okList) { [void]$items.Add(@('○ ', [string]$k, [System.Drawing.Color]::SeaGreen)) }
  foreach ($it in $items) {
    $rt.SelectionStart = $rt.TextLength; $rt.SelectionLength = 0; $rt.SelectionColor = $it[2]; $rt.SelectionHangingIndent = 20
    $rt.AppendText(($it[0] + $it[1] + "`n"))
  }
  $rt.SelectionStart = 0; $rt.SelectionLength = 0
  $nt = UiLabel $f (($notes -join "`r`n")) 18 396 584 96; $nt.Anchor = 'Bottom, Left, Right'; $nt.AutoEllipsis = $true
  $msg = UiLabel $f '' 18 540 400 24; $msg.Anchor = 'Bottom, Left'
  $b1 = UiButton $f '결과 코드 복사' 18 498 130; $b1.Anchor = 'Bottom, Left'
  $b1.Add_Click({ try { Set-Clipboard -Value $code -ErrorAction Stop; $msg.Text = '복사했어요. 웹 앱 [내 사양] 탭에 붙여넣으세요.' } catch { try { $code | clip.exe; $msg.Text = '복사했어요.' } catch { $msg.Text = '복사하지 못했어요.' } } }.GetNewClosure())
  $b2 = UiButton $f '결과 파일 위치' 154 498 130; $b2.Anchor = 'Bottom, Left'
  $b2.Add_Click({ $f.TopMost = $false; if ($filePath -and (Test-Path -LiteralPath $filePath)) { Start-Process explorer.exe ('/select,"{0}"' -f $filePath) } else { $msg.Text = '결과 파일이 없어요.' } }.GetNewClosure())
  $web = Join-Path $base 'index.html'
  $b3 = UiButton $f '웹 앱 열기' 290 498 110; $b3.Anchor = 'Bottom, Left'
  # 결과 창은 맨 위 고정이라 버튼으로 연 브라우저·탐색기 창이 밑에 깔리지 않게 고정을 풂. 웹 앱은 탐색기를 거쳐 기본 브라우저로(관리자 권한으로 실행했어도 일반 권한으로 열림)
  $b3.Add_Click({ $f.TopMost = $false; if (Test-Path -LiteralPath $web) { Start-Process explorer.exe ('"{0}"' -f $web) } else { $msg.Text = '이 폴더에 index.html(웹 앱)이 없어요.' } }.GetNewClosure())
  $b4 = UiButton $f '닫기' 502 498 100; $b4.Anchor = 'Bottom, Right'; $b4.DialogResult = [System.Windows.Forms.DialogResult]::OK; $f.AcceptButton = $b4; $f.ActiveControl = $b4
  [void]$f.ShowDialog(); $f.Dispose()
}
function Round1($v) { if ($null -eq $v) { return $null } return [math]::Round([double]$v, 1) }
# 레지스트리 값(바이트 배열 / 부호 있는 DWORD)을 바이트 수로
function RegBytes($v) {
  if ($null -eq $v) { return $null }
  if ($v -is [byte[]]) {
    if ($v.Length -ge 8) { return [double][BitConverter]::ToUInt64($v, 0) }
    if ($v.Length -ge 4) { return [double][BitConverter]::ToUInt32($v, 0) }
    return $null
  }
  $d = [double]$v; if ($d -lt 0) { $d += 4294967296 }
  return $d
}
# 문자열 -> 숫자 (실패하면 null). nvidia-smi 의 [N/A] 같은 값 처리
function NumOrNull($s) {
  $d = 0.0
  if ([double]::TryParse(([string]$s).Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
  return $null
}
# 레지스트리 값 하나 읽기 (없으면 null)
function RegVal($path, $name) {
  try { $p = Get-ItemProperty -LiteralPath $path -ErrorAction Stop; return $p.$name } catch { return $null }
}
# 외부 프로그램을 시간 제한을 두고 실행 (넘으면 강제 종료)
function RunExe($file, $argLine, $ms) {
  $p = $null
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $file
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $so = $p.StandardOutput.ReadToEndAsync()
    $se = $p.StandardError.ReadToEndAsync()
    # 조금씩 기다리며 창 메시지 처리(진행 창이 '응답 없음'이 되지 않게)
    $swE = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $p.WaitForExit(40)) {
      if ($script:pf) { [System.Windows.Forms.Application]::DoEvents() }
      if ($swE.ElapsedMilliseconds -ge $ms) { try { $p.Kill() } catch {}; return $null }
    }
    if ($so.Wait(1000)) { return $so.Result }
    return $null
  } catch {
    if ($p) { try { $p.Kill() } catch {} }
    return $null
  }
}
# 이름 목록: 중복 제거, 이름 있는 장치가 있으면 일반(HID 규격 등) 이름은 뺌
function CleanList($names, $genericRx) {
  $seen = @{}
  $all = @()
  foreach ($n in $names) {
    if (-not $n) { continue }
    $n = ([string]$n -replace '\s+', ' ').Trim()
    if (-not $n) { continue }
    $k = $n.ToLower()
    if ($seen.ContainsKey($k)) { continue }
    $seen[$k] = 1
    $all += $n
  }
  if ($genericRx) {
    $named = @($all | Where-Object { $_ -notmatch $genericRx })
    if ($named.Count) { return ,([object[]]$named) }
  }
  return ,([object[]]$all)
}

$timedOutJobs = $false
# 스크립트 블록을 별도 실행 공간에서 시간 제한을 두고 실행 (네트워크 폴더가 응답 없을 때 멈추지 않게)
function InvokeTimed($code, $argList, $ms) {
  $ps = [powershell]::Create()
  [void]$ps.AddScript($code)
  foreach ($a in $argList) { [void]$ps.AddArgument($a) }
  $h = $ps.BeginInvoke()
  # 조금씩 기다리며 창 메시지 처리(공유 폴더 PC가 꺼져 있어도 진행 창이 '응답 없음'이 되지 않게)
  $swT = [System.Diagnostics.Stopwatch]::StartNew(); $fin = $false
  while (-not ($fin = $h.AsyncWaitHandle.WaitOne(40))) {
    if ($script:pf) { [System.Windows.Forms.Application]::DoEvents() }
    if ($swT.ElapsedMilliseconds -ge $ms) { break }
  }
  if ($fin) {
    $r = $null
    try { $r = @($ps.EndInvoke($h)) } catch {}
    try { $ps.Dispose() } catch {}
    if ($r -and $r.Count) { return $r[0] }
    return $null
  }
  try { [void]$ps.BeginStop($null, $null) } catch {}
  $script:timedOutJobs = $true
  return 'ERR:시간 초과(폴더가 응답하지 않음)'
}

$base = $PSScriptRoot; if (-not $base) { $base = [Environment]::GetFolderPath('Desktop') }

# ---------- 좌석 번호 / 공유 폴더 설정 ----------
$computer = $env:COMPUTERNAME
$seatVal = $null
try {
  if ($Seat -and $Seat.Trim()) {
    $s = $Seat.Trim()
    if ($s -match '^\d{1,9}$') { $seatVal = [int]$s } else { $seatVal = $s }
  } elseif ($computer -match '^(?:PC|SEAT|S|좌석)?[-_]?0*(\d{1,4})$' -or $computer -match '^[A-Za-z]{1,10}[-_]0*(\d{1,4})$') { $seatVal = [int]$matches[1] }
} catch {}
try {
  if (-not $Share -and $PSScriptRoot) {
    $cfgPath = Join-Path $PSScriptRoot 'pc-check.config'
    if (Test-Path -LiteralPath $cfgPath) {
      $bytes = [System.IO.File]::ReadAllBytes($cfgPath)
      $txt = $null
      try { $txt = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes) } catch { $txt = [System.Text.Encoding]::GetEncoding(949).GetString($bytes) }
      $txt = $txt.TrimStart([char]0xFEFF)
      foreach ($line in ($txt -split "`r?`n")) {
        if ($line -match '^\s*share\s*=\s*(.+?)\s*$') { $Share = $matches[1].Trim().Trim('"') }
      }
    }
  }
} catch {}
# 경로 정리: 따옴표, 끝의 \ (bat 에서 "\\SERVER\pc bang\" 처럼 넘기면 \" 가 따옴표를 먹어 " 가 붙어 들어옴)
if ($Share) { $Share = $Share.Trim().Trim('"').TrimEnd('\', '"').Trim() }

Say ''
Say '==============================================' Cyan
Say '  PC방 게임 점검 - 윈도우 점검 프로그램' Cyan
Say '==============================================' Cyan
Say '약 45초 걸립니다. 창을 닫지 마세요.'
if ($gui) { $subTxt = ('컴퓨터 이름: {0}' -f $computer); if ($null -ne $seatVal) { $subTxt = ('좌석 {0}  (컴퓨터 이름: {1})  · 약 45초 걸려요' -f $seatVal, $computer) }; try { ShowProgress $subTxt } catch { $gui = $false; $script:pf = $null; NeedConsole } }
if ($null -ne $seatVal) { Say ("좌석: {0}  (컴퓨터 이름: {1})" -f $seatVal, $computer) } else { Say ("컴퓨터 이름: {0}" -f $computer) }
Say ''

$result = [ordered]@{ v = 2; time = (Get-Date).ToString('yyyy-MM-dd HH:mm'); seat = $seatVal; computer = $computer }

# ---------- CPU ----------
Say '[1/9] CPU 확인' Yellow
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
if ($cpu) {
  $result.cpu = ($cpu.Name -replace '\s+', ' ').Trim()
  $result.cores = [int]$cpu.NumberOfCores
  $result.threads = [int]$cpu.NumberOfLogicalProcessors
  $result.cpuMHz = [int]$cpu.MaxClockSpeed
  $result.cpuLoad = [int]$cpu.LoadPercentage
  Say ("      {0} ({1}코어 {2}스레드)" -f $result.cpu, $result.cores, $result.threads)
}
# CPU를 많이 쓰는 프로그램 (2초 동안 측정, 이름만)
# 성능 카운터로 재면 관리자 권한 없이도 서비스·SYSTEM 프로세스(윈도우 업데이트·백신 검사·서비스로 숨은 채굴 프로그램)까지 보임.
# 안 되면(카운터가 꺼진 PC 등) Get-Process 로(이때는 내 계정 프로그램만 보임)
function ProcRaw {
  $m = @{}; $ts = 0.0
  foreach ($r in @(Get-CimInstance Win32_PerfRawData_PerfProc_Process -OperationTimeoutSec 4 -ErrorAction Stop)) {
    $id = [int]$r.IDProcess
    if ($id -le 0 -or $id -eq $PID -or $r.Name -eq '_Total' -or $r.Name -eq 'Idle') { continue }
    $t = [double]$r.Timestamp_Sys100NS; if ($t -gt $ts) { $ts = $t }
    # 같은 이름 여러 개는 'chrome#1', 레지스트리 ProcessNameFormat=2 인 PC 는 'chrome_1234' 로 나옴 → 이름만
    $m[$id] = @([double]$r.PercentProcessorTime, ((([string]$r.Name) -replace '#\d+$', '') -replace ('_' + $id + '$'), ''))
  }
  return @{ m = $m; ts = $ts }
}
try {
  $rawA = $null
  try { $rawA = ProcRaw; if (-not $rawA.m.Count -or $rawA.ts -le 0) { $rawA = $null } } catch { $rawA = $null }
  $snapA = @{}
  foreach ($p in @(Get-Process)) {
    try { if ($p.Id -ne $PID -and $p.Id -ne 0 -and $null -ne $p.CPU) { $snapA[$p.Id] = @([double]$p.CPU, $p.ProcessName) } } catch {}
  }
  $swP = [System.Diagnostics.Stopwatch]::StartNew()
  Nap 2000
  $secs = $swP.Elapsed.TotalSeconds
  # 이름별로 CPU 코어 몇 개 분량을 썼는지(같은 이름 여러 개는 합침). PID 가 그 사이 다른 프로그램에 다시 쓰였으면 뺌
  $byName = @{}
  if ($rawA) {
    try {
      $rawB = ProcRaw; $dts = $rawB.ts - $rawA.ts
      if ($dts -gt 0) {
        foreach ($id in @($rawB.m.Keys)) {
          if (-not $rawA.m.ContainsKey($id) -or $rawA.m[$id][1] -ne $rawB.m[$id][1]) { continue }
          $d = ($rawB.m[$id][0] - $rawA.m[$id][0]) / $dts; $nm = $rawB.m[$id][1]
          if ($d -gt 0) { if ($byName.ContainsKey($nm)) { $byName[$nm] += $d } else { $byName[$nm] = $d } }
        }
      } else { $rawA = $null }
    } catch { $rawA = $null; $byName = @{} }
  }
  if (-not $rawA) {
    foreach ($p in @(Get-Process)) {
      try {
        if ($snapA.ContainsKey($p.Id) -and $null -ne $p.CPU -and $snapA[$p.Id][1] -eq $p.ProcessName) {
          $d = ([double]$p.CPU - $snapA[$p.Id][0]) / $secs
          if ($d -gt 0) { if ($byName.ContainsKey($p.ProcessName)) { $byName[$p.ProcessName] += $d } else { $byName[$p.ProcessName] = $d } }
        }
      } catch {}
    }
  }
  $lp = [Environment]::ProcessorCount; if (-not $lp) { $lp = 1 }
  $top = @($byName.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 5 | ForEach-Object { [ordered]@{ name = [string]$_.Key; pct = (Round1 ($_.Value / $lp * 100)) } })
  $result.topProcs = [object[]]$top
  if ($top.Count) { Say ("      CPU 사용 상위: {0}" -f (($top | ForEach-Object { "{0} {1}%" -f $_.name, $_.pct }) -join ', ')) }
} catch {}

# 메인보드 모델(전원 제한 기본값이 보드 칩셋에 따라 다름)
try { $bb = Get-CimInstance Win32_BaseBoard -OperationTimeoutSec 5 | Select-Object -First 1; if ($bb) { $result.board = (('{0} {1}' -f $bb.Manufacturer, $bb.Product) -replace '\s+', ' ').Trim(); Say ('      메인보드: {0}' -f $result.board) } } catch {}

# ---------- 그래픽 ----------
Say '[2/9] 그래픽카드 확인' Yellow
$gpus = @()
$regBase = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
$regVram = @{}; $regVramKey = @{}
Get-ChildItem $regBase | ForEach-Object {
  $p = Get-ItemProperty $_.PSPath
  $mem = RegBytes $p.'HardwareInformation.qwMemorySize'
  if (-not $mem) { $mem = RegBytes $p.'HardwareInformation.MemorySize' }
  if ($mem -and [string]$_.PSPath -match '\\(\d{4})$') { $regVramKey[$matches[1]] = [double]$mem }
  if ($p.DriverDesc -and $mem) { $regVram[$p.DriverDesc] = [double]$mem }
}
$hz = $null
Get-CimInstance Win32_VideoController | ForEach-Object {
  $name = ($_.Name -replace '\s+', ' ').Trim()
  if ($name -match 'Microsoft Basic|Remote Display|Virtual|Parsec|Meta Virtual|Citrix') { $virtual = $true } else { $virtual = $false }
  $bytes = $null
  # 이 장치 자신의 드라이버 키(Enum\장치 ID 의 Driver = {클래스}\000N)에서 먼저: 카드 교체·노하드 이미지로 같은 이름 키가 여럿 남아 있어도 맞는 값(3060 8GB/12GB 구분)
  if ($_.PNPDeviceID) { $drvK = RegVal ('HKLM:\SYSTEM\CurrentControlSet\Enum\' + $_.PNPDeviceID) 'Driver'; if ([string]$drvK -match '\\(\d{4})$' -and $regVramKey.ContainsKey($matches[1])) { $bytes = $regVramKey[$matches[1]] } }
  if ($bytes) {} elseif ($regVram.ContainsKey($_.Name)) { $bytes = $regVram[$_.Name] } elseif ($_.AdapterRAM -and [double]$_.AdapterRAM -lt 4293918720) { $bytes = [double]$_.AdapterRAM }
  $vram = $null; if ($bytes) { $vram = [math]::Round($bytes / 1GB, 1) }
  $rr = [double]$_.CurrentRefreshRate
  if ($rr -gt 1 -and $rr -lt 1000 -and -not $hz -and -not $virtual) { $hz = [int]$rr }
  $dd = $null
  try { if ($_.DriverDate) { $dd = ([datetime]$_.DriverDate).ToString('yyyy-MM-dd') } } catch {}
  $gpus += [ordered]@{ name = $name; vram = $vram; driver = $_.DriverVersion; driverDate = $dd; virtual = $virtual; res = ("{0}x{1}" -f $_.CurrentHorizontalResolution, $_.CurrentVerticalResolution) }
  $vtxt = ''; if ($vram) { $vtxt = " {0}GB" -f $vram }
  $dtxt = ''; if ($dd) { $dtxt = ", {0}" -f $dd }
  Say ("      {0}{1} (드라이버 {2}{3})" -f $name, $vtxt, $_.DriverVersion, $dtxt)
}
$result.gpus = [object[]]$gpus

# NVIDIA 실시간 상태 (nvidia-smi, 5초 제한)
$gpuLive = $null
try {
  $cands = @()
  $gc = Get-Command 'nvidia-smi.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($gc -and $gc.Path) { $cands += $gc.Path }
  $cands += (Join-Path $env:windir 'System32\nvidia-smi.exe')
  $cands += (Join-Path $env:windir 'Sysnative\nvidia-smi.exe')
  if ($env:ProgramW6432) { $cands += (Join-Path $env:ProgramW6432 'NVIDIA Corporation\NVSMI\nvidia-smi.exe') }
  $cands += (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe')
  $smi = $null
  foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { $smi = $c; break } }
  if ($smi) {
    $out = RunExe $smi '--query-gpu=name,temperature.gpu,utilization.gpu,clocks.sm,clocks.max.sm,power.draw,power.limit,pcie.link.gen.current,pcie.link.width.current,pcie.link.width.max,driver_version,fan.speed,memory.total --format=csv,noheader,nounits' 5000
    if ($out) {
      $line = @(($out -split "`r?`n") | Where-Object { $_.Trim() })[0]
      $f = @(([string]$line -split ',') | ForEach-Object { $_.Trim() })
      if ($f.Count -ge 12) {
        $gpuLive = [ordered]@{
          name = $f[0]
          tempC = (NumOrNull $f[1])
          util = (NumOrNull $f[2])
          clockMHz = (NumOrNull $f[3])
          clockMaxMHz = (NumOrNull $f[4])
          powerW = (Round1 (NumOrNull $f[5]))
          powerLimitW = (Round1 (NumOrNull $f[6]))
          pcieGen = (NumOrNull $f[7])
          pcieWidth = (NumOrNull $f[8])
          pcieWidthMax = (NumOrNull $f[9])
          driver = $f[10]
          fanPct = (NumOrNull $f[11])
        }
        $result.gpuLive = $gpuLive
        # VRAM 총량은 nvidia-smi 값이 가장 정확(같은 이름 카드의 레지스트리 키가 여럿일 수 있음)
        $memMB = $null; if ($f.Count -ge 13) { $memMB = NumOrNull $f[12] }
        if ($memMB -gt 0) { $nmS = ($f[0] -replace '\s+', ' ').Trim(); foreach ($gp in $gpus) { if ($gp.name -eq $nmS) { $gp.vram = [math]::Round($memMB / 1024, 1) } } }
        $pcie = ''
        if ($gpuLive.pcieWidth) { $pcie = (", PCIe {0}.0 x{1} (최대 x{2}, 쉬는 중엔 낮아질 수 있음)" -f $gpuLive.pcieGen, $gpuLive.pcieWidth, $gpuLive.pcieWidthMax) }
        Say ("      NVIDIA 실시간: 온도 {0}도, 사용률 {1}%, 클럭 {2}/{3}MHz, 전력 {4}/{5}W{6}" -f $gpuLive.tempC, $gpuLive.util, $gpuLive.clockMHz, $gpuLive.clockMaxMHz, $gpuLive.powerW, $gpuLive.powerLimitW, $pcie)
      }
    }
  }
} catch {}

# ---------- 모니터 ----------
Say '[3/9] 모니터 확인' Yellow
$makerMap = @{ 'SAM' = 'Samsung'; 'SEC' = 'Samsung'; 'GSM' = 'LG'; 'LGD' = 'LG Display'; 'DEL' = 'Dell'; 'AUS' = 'ASUS'; 'ACI' = 'ASUS'; 'BNQ' = 'BenQ'; 'AOC' = 'AOC'; 'ACR' = 'Acer'; 'MSI' = 'MSI'; 'HWP' = 'HP'; 'HPN' = 'HP'; 'LEN' = 'Lenovo'; 'PHL' = 'Philips'; 'VSC' = 'ViewSonic'; 'GBT' = 'GIGABYTE'; 'XMI' = 'Xiaomi'; 'IVM' = 'iiyama'; 'EIZ' = 'EIZO'; 'ENC' = 'EIZO'; 'SNY' = 'Sony'; 'AUO' = 'AUO'; 'BOE' = 'BOE'; 'CMN' = 'Innolux'; 'SHP' = 'Sharp'; 'HKC' = 'HKC'; 'KOS' = 'KOS' }
function U16($a) {
  if (-not $a) { return '' }
  $s = -join (@($a) | Where-Object { $_ -ne 0 } | ForEach-Object { [char][int]$_ })
  return $s.Trim()
}
$mons = @()
try {
  foreach ($m in @(Get-CimInstance -Namespace 'root/wmi' -ClassName WmiMonitorID -OperationTimeoutSec 5 -ErrorAction Stop)) {
    $mk = U16 $m.ManufacturerName
    $fn = U16 $m.UserFriendlyName
    $pc = U16 $m.ProductCodeID
    $maker = $makerMap[$mk.ToUpper()]; if (-not $maker) { $maker = $mk }
    if ($fn) {
      $nm = $fn
      if ($maker -and $fn -notmatch [regex]::Escape(($maker -split ' ')[0])) { $nm = "$maker $fn" }
    } else { $nm = ("{0} {1}" -f $maker, $pc).Trim() }
    $key = (([string]$m.InstanceName) -replace '_\d+$', '') -replace '\\', '#'
    $mons += [pscustomobject]@{ key = $key.ToUpper() + '#'; name = $nm }
  }
} catch {}
$result.monitors = [object[]](CleanList @($mons | ForEach-Object { $_.name }) $null)
# 연결 방식: 내장 화면(노트북 eDP·LVDS)인지. 안 되면 건너뜀
$monConn = @{}
try {
  foreach ($mc in @(Get-CimInstance -Namespace 'root/wmi' -ClassName WmiMonitorConnectionParams -OperationTimeoutSec 5 -ErrorAction Stop)) {
    $ck = ((([string]$mc.InstanceName) -replace '_\d+$', '') -replace '\\', '#').ToUpper() + '#'
    $monConn[$ck] = [int64]$mc.VideoOutputTechnology
  }
} catch {}

$dispSrc = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class PcbDisp {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DISPLAY_DEVICE {
    public int cb;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
    public int StateFlags;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
  }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra; public int dmFields;
    public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
    public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight;
    public int dmDisplayFlags; public int dmDisplayFrequency;
    public int dmICMMethod; public int dmICMIntent; public int dmMediaType; public int dmDitherType;
    public int dmReserved1; public int dmReserved2; public int dmPanningWidth; public int dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
  public static string[] List() {
    List<string> res = new List<string>();
    for (uint i = 0; i < 16; i++) {
      DISPLAY_DEVICE a = new DISPLAY_DEVICE(); a.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
      if (!EnumDisplayDevices(null, i, ref a, 0)) break;
      if ((a.StateFlags & 1) == 0 || (a.StateFlags & 8) != 0) continue;
      DEVMODE cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
      if (!EnumDisplaySettings(a.DeviceName, -1, ref cur)) continue;
      int maxRes = 0, maxAny = 0;
      for (int m = 0; m < 5000; m++) {
        DEVMODE d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(a.DeviceName, m, ref d)) break;
        int f = d.dmDisplayFrequency;
        if (f <= 1 || f > 1000) continue;
        if (f > maxAny) maxAny = f;
        if (d.dmPelsWidth == cur.dmPelsWidth && d.dmPelsHeight == cur.dmPelsHeight && f > maxRes) maxRes = f;
      }
      string monId = "", monName = "";
      DISPLAY_DEVICE mo = new DISPLAY_DEVICE(); mo.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
      if (EnumDisplayDevices(a.DeviceName, 0, ref mo, 1)) { monId = mo.DeviceID ?? ""; monName = mo.DeviceString ?? ""; }
      res.Add(string.Join("|", new string[] { a.DeviceName ?? "", (a.DeviceString ?? "").Replace("|", " "),
        cur.dmPelsWidth.ToString(), cur.dmPelsHeight.ToString(), cur.dmDisplayFrequency.ToString(),
        maxRes.ToString(), maxAny.ToString(), ((a.StateFlags & 4) != 0) ? "1" : "0", monId.Replace("|", " "), monName.Replace("|", " ") }));
    }
    return res.ToArray();
  }
}
'@
$displays = @()
try {
  if (-not ('PcbDisp' -as [type])) { Add-Type -TypeDefinition $dispSrc -ErrorAction Stop }
  foreach ($ln in [PcbDisp]::List()) {
    $f = ([string]$ln) -split '\|'
    if ($f.Count -lt 10) { continue }
    $cur = [int]$f[4]; $mx = [int]$f[5]; if ($mx -le 0) { $mx = [int]$f[6] }
    $nm = $null
    $mid = $f[8].ToUpper()
    foreach ($mo in $mons) { if ($mo.key -and $mid.Contains($mo.key)) { $nm = $mo.name; break } }
    if (-not $nm -and $f[9] -and $f[9] -notmatch 'Generic|PnP|일반') { $nm = $f[9] }
    # 0x80000000 내장, 6 LVDS, 11 eDP, 13 내장 UDI
    $isInt = $false
    foreach ($ck in $monConn.Keys) { if ($mid.Contains($ck)) { $vt = $monConn[$ck]; if ($vt -eq 2147483648 -or $vt -eq -2147483648 -or $vt -eq 6 -or $vt -eq 11 -or $vt -eq 13) { $isInt = $true }; break } }
    $o = [ordered]@{ name = $nm; res = ("{0}x{1}" -f $f[2], $f[3]); hz = $cur; maxHz = $null; primary = ($f[7] -eq '1'); adapter = $f[1].Trim() }
    if ($mx -gt 0) { $o.maxHz = $mx }
    if ($isInt) { $o.internal = $true }
    $displays += $o
  }
} catch {}
$result.displays = [object[]]$displays
$prim = $null
foreach ($d in $displays) { if ($d.primary) { $prim = $d; break } }
if (-not $prim -and $displays.Count) { $prim = $displays[0] }
if ($prim -and $prim.hz -gt 1) { $hz = [int]$prim.hz }
# 주 모니터가 내장 그래픽(메인보드 단자)에 연결됐는지: 외장 그래픽(NVIDIA·Radeon RX·Arc)이 있는데 주 모니터 어댑터가 인텔 UHD/HD·AMD Radeon(TM) Graphics 면
$result.monitorOnIgpu = $false
try {
  # 라이젠 APU 내장 그래픽(Radeon RX Vega 11 Graphics 등)은 외장으로 치지 않음
  $dgpu = @(Get-CimInstance Win32_VideoController -OperationTimeoutSec 5 | Where-Object { $_.Name -match 'NVIDIA|Radeon RX|Radeon Pro|Arc\(TM\) A|Arc\(TM\) B|Intel\(R\) Arc' -and $_.Name -notmatch 'Virtual|Parsec|Basic|Remote|Vega \d+ Graphics' })
  # 노트북 내장 화면은 원래 내장 그래픽에 연결(게임은 외장 그래픽이 그려 넘겨줌)이라 빼고 판정
  if ($prim -and $prim.adapter -and -not $prim.internal -and $dgpu.Count -and $prim.adapter -match 'Intel\(R\) (UHD|HD|Iris)|Intel\(R\) Graphics|Radeon\(TM\)( RX)? Vega|Radeon (RX )?Vega \d+ Graphics|Radeon\(TM\) Graphics' -and $prim.adapter -notmatch 'Arc') { $result.monitorOnIgpu = $true }
} catch {}
if ($prim -and $prim.maxHz) { $result.monitorMaxHz = [int]$prim.maxHz }
if (-not $result.Contains('monitorMaxHz') -and $displays.Count -le 1) {
  # 대체 방법 (관리자 권한이 필요할 수 있음: 안 되면 건너뜀)
  try {
    $best = 0
    foreach ($sm in @(Get-CimInstance -Namespace 'root/wmi' -ClassName WmiMonitorListedSupportedSourceModes -OperationTimeoutSec 5 -ErrorAction Stop)) {
      foreach ($md in @($sm.MonitorSourceModes)) {
        $den = [double]$md.VerticalRefreshRateDenominator
        if ($den -gt 0) { $r = [math]::Round([double]$md.VerticalRefreshRateNumerator / $den); if ($r -gt $best -and $r -lt 1000) { $best = $r } }
      }
    }
    if ($best -gt 0) { $result.monitorMaxHz = [int]$best }
  } catch {}
}
if ($hz) { $result.hz = $hz }
foreach ($d in $displays) {
  $nmTxt = $d.name; if (-not $nmTxt) { $nmTxt = '모니터' }
  $mxTxt = ''; if ($d.maxHz) { $mxTxt = (" (최대 {0}Hz)" -f $d.maxHz) }
  Say ("      {0}: {1} {2}Hz{3}" -f $nmTxt, $d.res, $d.hz, $mxTxt)
}
if (-not $displays.Count) {
  if ($result.monitors.Count) { Say ("      {0}" -f ($result.monitors -join ', ')) }
  if ($hz) { Say ("      모니터 주사율: {0}Hz" -f $hz) }
}

# ---------- 메모리·운영체제·디스크 ----------
Say '[4/9] 메모리·운영체제·저장 장치 확인' Yellow
$sticks = @(Get-CimInstance Win32_PhysicalMemory)
$total = ($sticks | Measure-Object -Property Capacity -Sum).Sum
if (-not $total) { $total = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory }
$result.ramGB = [math]::Round($total / 1GB)
$result.ramSticks = $sticks.Count
$spd = ($sticks | ForEach-Object { if ($_.ConfiguredClockSpeed) { $_.ConfiguredClockSpeed } else { $_.Speed } } | Measure-Object -Minimum).Minimum
if ($spd) { $result.ramSpeed = [int]$spd }
# XMP(메모리 오버클럭 설정) 꺼짐 추정: 실제 동작 속도 < 제품 번호로 알아낸 XMP 정격 속도
# Speed(램이 표준 규격으로 낼 수 있는 최대 속도)만으로는 판정하지 않음: XMP 없는 일반 램(삼성·하이닉스 DDR5-5600)이
# CPU 규격 속도(인텔 12~14세대 i5 4800, 라이젠 7000 5200 등)로 도는 건 정상이고 켤 XMP 도 없음
try {
  $jedecMax = 0; $xmpRated = 0
  foreach ($st in $sticks) {
    $sp = [int]$st.Speed; if ($sp -gt $jedecMax) { $jedecMax = $sp }
    $pn = ([string]$st.PartNumber).Trim()
    $pr = 0
    if ($pn -match '^F[345]-(\d{4})') { $pr = [int]$matches[1] }
    elseif ($pn -match 'M\d[A-Z](\d{4})C\d') { $pr = [int]$matches[1] }
    elseif ($pn -match '^KF[345](\d{2})C') { $pr = [int]$matches[1] * 100 }
    elseif ($pn -match '^KHX(\d{4})C') { $pr = [int]$matches[1] }
    elseif ($pn -match '^(BL|CP|CT)\d+G(\d{2})C') { $pr = [int]$matches[2] * 100 }   # 크루셜: BL16G32C16U4B → 3200, CP16G56C46U5 → 5600
    elseif ($pn -match '(\d{4})HC\d{2}') { $pr = [int]$matches[1] }                  # 팀그룹: TLZGD416G3200HC16F01 → 3200
    if ($pr -ge 1600 -and $pr -le 10000 -and $pr -gt $xmpRated) { $xmpRated = $pr }
  }
  # 제품 번호 속도가 표준 최대 속도보다 낮으면 XMP 정격이 아님(번호를 잘못 읽은 경우)
  if ($xmpRated -gt 0 -and $xmpRated -lt $jedecMax) { $xmpRated = 0 }
  $rated = [math]::Max($xmpRated, $jedecMax)
  if ($rated -gt 0) { $result.ramRated = $rated; if ($xmpRated -gt 0) { $result.ramRatedSrc = 'pn' } else { $result.ramRatedSrc = 'spd' } }
  if ($result.ramSpeed -and $rated -gt 0) {
    $cfgSp = [int]$result.ramSpeed
    # 일부 PC는 동작 속도를 절반(MHz)으로 보고함
    # DDR4-3200을 1600, DDR5-6000을 3000처럼 보고하는 보드도 있음: 두 배가 정격과 3% 안쪽이면 절반 보고로 봄(실제로 정격의 절반으로 도는 DDR4·DDR5는 없음)
    if (($cfgSp -lt 1400 -and ($cfgSp * 2) -ge ($rated * 0.97)) -or ($cfgSp -lt ($rated * 0.6) -and [math]::Abs($cfgSp * 2 - $rated) -le ($rated * 0.03))) { $cfgSp = $cfgSp * 2; $result.ramSpeed = $cfgSp }
    if ($xmpRated -gt 0) { $result.ramXmpOff = ($cfgSp -lt ($xmpRated * 0.97)) } else { $result.ramXmpOff = $false }
    # 이 칩셋 보드는 BIOS 에 XMP 가 없고 메모리가 기본 속도(2666/2933 등)로 고정됨 → 켤 수 없으니 경고하지 않음
    if ($result.board -match '\b(H310|B360|B365|H370|H410|B460|H470|H510|H610)M?\b') { if ($result.ramXmpOff) { $result.ramXmpLocked = $true }; $result.ramXmpOff = $null }
  }
} catch {}
$spdTxt = ''; if ($result.ramSpeed) { $spdTxt = (", {0}MT/s" -f $result.ramSpeed) }
if ($result.ramRated -and $result.ramRated -ne $result.ramSpeed) { $spdTxt += (" / 정격 {0}" -f $result.ramRated) }
Say ("      RAM {0}GB ({1}개{2})" -f $result.ramGB, $result.ramSticks, $spdTxt)

$os = Get-CimInstance Win32_OperatingSystem
$build = [int]$os.BuildNumber
$result.osBuild = $build
$result.osName = ("{0} ({1}, 빌드 {2})" -f $os.Caption, $os.OSArchitecture, $build)
if ($os.OSArchitecture -notmatch '64') { $result.os = 'win10-32' }
elseif ($build -ge 22000) { $result.os = 'win11' }
elseif ($build -ge 10240) { $result.os = 'win10' }
else { $result.os = 'win7' }
try { $up = (Get-Date) - $os.LastBootUpTime; $result.uptimeH = [math]::Round($up.TotalHours, 1) } catch {}
try {
  $tv = [double]$os.TotalVisibleMemorySize; $fv = [double]$os.FreePhysicalMemory
  if ($tv -gt 0) { $result.memUsedPct = [int][math]::Round(($tv - $fv) / $tv * 100) }
} catch {}
$upTxt = ''; if ($null -ne $result.uptimeH) { $upTxt = (", 켜진 지 {0}시간" -f $result.uptimeH) }
$memTxt = ''; if ($null -ne $result.memUsedPct) { $memTxt = (", 메모리 사용 {0}%" -f $result.memUsedPct) }
Say ("      {0}{1}{2}" -f $result.osName, $upTxt, $memTxt)

$disks = @()
Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
  $disks += [ordered]@{ name = $_.DeviceID; size = [math]::Round($_.Size / 1GB); free = [math]::Round($_.FreeSpace / 1GB) }
}
$result.disks = [object[]]$disks
try {
  $sysDrv = $env:SystemDrive; if (-not $sysDrv) { $sysDrv = 'C:' }
  $sysLd = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $sysDrv) | Select-Object -First 1
  if ($sysLd -and [double]$sysLd.Size -gt 0) {
    $result.sysFreePct = [int][math]::Round([double]$sysLd.FreeSpace / [double]$sysLd.Size * 100)
    $result.lowDisk = ($result.sysFreePct -lt 10)
  }
} catch {}

# 물리 디스크 (SSD/HDD, 상태, 연결 방식)
$physDisks = @()
$pdOk = $false
$mediaMap = @{ 0 = 'Unspecified'; 3 = 'HDD'; 4 = 'SSD'; 5 = 'SCM' }
$busMap = @{ 1 = 'SCSI'; 2 = 'ATAPI'; 3 = 'ATA'; 4 = '1394'; 5 = 'SSA'; 6 = 'Fibre Channel'; 7 = 'USB'; 8 = 'RAID'; 9 = 'iSCSI'; 10 = 'SAS'; 11 = 'SATA'; 12 = 'SD'; 13 = 'MMC'; 15 = 'File Backed Virtual'; 16 = 'Storage Spaces'; 17 = 'NVMe'; 18 = 'SCM'; 19 = 'UFS' }
$healthMap = @{ 0 = 'Healthy'; 1 = 'Warning'; 2 = 'Unhealthy'; 5 = 'Unknown' }
$opMap = @{ 0 = 'Unknown'; 1 = 'Other'; 2 = 'OK'; 3 = 'Degraded'; 4 = 'Stressed'; 5 = 'Predictive Failure'; 6 = 'Error'; 7 = 'Non-Recoverable Error'; 8 = 'Starting'; 9 = 'Stopping'; 10 = 'Stopped'; 11 = 'In Service'; 12 = 'No Contact'; 13 = 'Lost Communication'; 14 = 'Aborted'; 15 = 'Dormant'; 16 = 'Supporting Entity in Error'; 17 = 'Completed'; 18 = 'Power Mode' }
function MapOr($map, $v) { if ($null -eq $v) { return $null }; $k = [int]$v; if ($map.ContainsKey($k)) { return $map[$k] }; return [string]$k }
try {
  foreach ($pd in @(Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName MSFT_PhysicalDisk -OperationTimeoutSec 5 -ErrorAction Stop)) {
    $ops = @(@($pd.OperationalStatus) | ForEach-Object { MapOr $opMap $_ }) -join ', '
    $physDisks += [ordered]@{ name = ([string]$pd.FriendlyName).Trim(); media = (MapOr $mediaMap $pd.MediaType); bus = (MapOr $busMap $pd.BusType); health = (MapOr $healthMap $pd.HealthStatus); status = $ops; sizeGB = [math]::Round([double]$pd.Size / 1GB) }
  }
  if ($physDisks.Count) { $pdOk = $true } else { throw 'no MSFT_PhysicalDisk rows' }
} catch {
  try {
    foreach ($dd in @(Get-CimInstance Win32_DiskDrive -OperationTimeoutSec 5 -ErrorAction Stop)) {
      $physDisks += [ordered]@{ name = ([string]$dd.Model).Trim(); media = $null; bus = [string]$dd.InterfaceType; health = [string]$dd.Status; status = [string]$dd.Status; sizeGB = [math]::Round([double]$dd.Size / 1GB) }
    }
    $pdOk = $true
  } catch {}
}
$result.physDisks = [object[]]$physDisks
$mt = @($physDisks | ForEach-Object { $_.media } | Where-Object { $_ } | Sort-Object -Unique)
if ($mt.Count) { $result.diskTypes = ($mt -join ', ') }
foreach ($pd in $physDisks) {
  $col = $null; if ($pd.health -and $pd.health -notmatch '^(Healthy|OK)$') { $col = 'Red' }
  Say ("      {0} ({1}, {2}, {3}GB) 상태: {4}" -f $pd.name, $pd.media, $pd.bus, $pd.sizeGB, $pd.health) $col
}
foreach ($dk in $disks) { Say ("      드라이브 {0} {1}GB 중 {2}GB 남음" -f $dk.name, $dk.size, $dk.free) }
# 디스크리스(네트워크 부팅) 추정
try {
  $why = @()
  if (@($physDisks | Where-Object { $_.bus -eq 'iSCSI' }).Count) { $why += 'iSCSI 디스크' }
  if (@($physDisks | Where-Object { $_.name -match 'CCBoot|iCafe|Diskless|NxD|iSCSI|NetDisk|VDisk' }).Count) { $why += '원격 디스크 이름' }
  $sysAny = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $sysDrv) | Select-Object -First 1
  if ($sysAny -and [int]$sysAny.DriveType -eq 4) { $why += '시스템 드라이브가 네트워크 드라이브' }
  # 실물 로컬 디스크(SATA·NVMe·SAS·USB 아닌 iSCSI·가상 디스크만)가 하나도 없으면 네트워크·가상 디스크로 부팅한 것
  $local = @($physDisks | Where-Object { $_.bus -notmatch 'iSCSI|File Backed Virtual|Virtual' -and $_.name -notmatch 'Virtual Disk|VDisk|NetDisk' })
  if ($pdOk -and $physDisks.Count -gt 0 -and $local.Count -eq 0) { $why += '로컬 디스크 없음(가상·원격 디스크만)' }
  elseif ($pdOk -and $physDisks.Count -eq 0) { $why += '로컬 디스크 없음' }
  $result.diskless = ($why.Count -gt 0)
  if ($why.Count) { $result.disklessWhy = ($why -join ', '); Say ("      디스크리스(네트워크 부팅) 추정: {0}" -f $result.disklessWhy) }
} catch {}

# ---------- 설정·보안 ----------
Say '[5/9] 윈도우 설정·보안 확인' Yellow
# 전원 관리 옵션 (GUID로 판별: 언어와 무관)
$scheme = (powercfg /getactivescheme) | Out-String
$plans = @{ '381b4222-f694-41f0-9685-ff5bb260df2e' = '균형 조정'; '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = '고성능'; 'a1841308-3540-4fe4-a8b5-15b6ce5e2b1c' = '절전'; 'e9a42b02-d5df-448d-aa00-03f14749eb61' = '최고의 성능' }
if ($scheme -match '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})') {
  $g = $matches[1].ToLower()
  if ($plans.ContainsKey($g)) { $result.power = $plans[$g] } elseif ($scheme -match '\((.+)\)') { $result.power = $matches[1].Trim() } else { $result.power = '사용자 지정' }
  Say ("      전원 관리: {0}" -f $result.power)
}

# 보안 부팅·TPM (발로란트·롤 뱅가드 관련, 관리자 권한이 없으면 확인 불가)
$sbv = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction SilentlyContinue).UEFISecureBootEnabled
if ($sbv -eq 1) { $result.secureBoot = '켜짐' } elseif ($sbv -eq 0) { $result.secureBoot = '꺼짐' } else {
  try { if (Confirm-SecureBootUEFI -ErrorAction Stop) { $result.secureBoot = '켜짐' } else { $result.secureBoot = '꺼짐' } }
  catch [System.PlatformNotSupportedException] { $result.secureBoot = '꺼짐(레거시 BIOS/CSM)' }
  catch { $result.secureBoot = '확인 불가' }
}
try {
  $tpm = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftTpm' -ClassName Win32_Tpm -OperationTimeoutSec 5 -ErrorAction Stop
  if ($tpm) { $result.tpm = ("있음 ({0})" -f ($tpm.SpecVersion -split ',')[0]) } else { $result.tpm = '없음' }
} catch {
  $pe = Get-CimInstance Win32_PnPEntity -Filter "Service='TPM'" | Select-Object -First 1
  if ($pe) { $tv = '?'; if ($pe.Name -match '(\d\.\d)') { $tv = $matches[1] }; $result.tpm = "있음 ($tv)" } else { $result.tpm = '없음(또는 BIOS에서 꺼짐)' }
}
Say ("      보안 부팅: {0} / TPM: {1}" -f $result.secureBoot, $result.tpm)

# 메모리 무결성(HVCI)
try {
  $hv = $null
  try {
    $dg = Get-CimInstance -Namespace 'root/Microsoft/Windows/DeviceGuard' -ClassName Win32_DeviceGuard -OperationTimeoutSec 3 -ErrorAction Stop | Select-Object -First 1
    if ($dg -and (@($dg.SecurityServicesRunning) -contains 2)) { $hv = '켜짐' }
  } catch {}
  if (-not $hv) {
    $hve = RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
    if ($hve -eq 1) { $hv = '켜짐(설정됨)' } else { $hv = '꺼짐' }
  }
  $result.hvci = $hv
} catch {}
# 뱅가드(라이엇 안티치트)
try {
  $svcKo = @{ 'Running' = '실행 중'; 'Stopped' = '중지됨'; 'Paused' = '일시 중지'; 'StartPending' = '시작 중'; 'StopPending' = '중지 중' }
  $stKo = @{ 'Automatic' = '자동'; 'Manual' = '수동'; 'Disabled' = '사용 안 함'; 'Boot' = '부팅'; 'System' = '시스템' }
  $vs = Get-Service -Name 'vgc' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($vs) {
    $a1 = $svcKo[[string]$vs.Status]; if (-not $a1) { $a1 = [string]$vs.Status }
    $a2 = $stKo[[string]$vs.StartType]; if (-not $a2) { $a2 = [string]$vs.StartType }
    $result.vgc = ("{0} ({1})" -f $a1, $a2)
  } else { $result.vgc = '설치 안 됨' }
  if (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Services\vgk') { $result.vgk = '설치됨' } else { $result.vgk = '설치 안 됨' }
  # 윈도우 업데이트 서비스
  $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($wu) {
    $b1 = $svcKo[[string]$wu.Status]; if (-not $b1) { $b1 = [string]$wu.Status }
    $b2 = $stKo[[string]$wu.StartType]; if (-not $b2) { $b2 = [string]$wu.StartType }
    $result.wuService = ("{0} ({1})" -f $b1, $b2)
  }
} catch {}
Say ("      메모리 무결성: {0} / 뱅가드: {1} / 윈도우 업데이트: {2}" -f $result.hvci, $result.vgc, $result.wuService)
# 재부팅 대기
try {
  $result.rebootPending = ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'))
} catch {}
# 게임 모드 / 하드웨어 가속 GPU 예약(HAGS)
try {
  $gm = RegVal 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled'
  if ($null -eq $gm) { $gm = RegVal 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' }
  if ($null -eq $gm) { $result.gameMode = '켜짐(기본값)' } elseif ([int]$gm -eq 0) { $result.gameMode = '꺼짐' } else { $result.gameMode = '켜짐' }
  $hs = RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode'
  if ($null -eq $hs) { $result.hags = '설정 없음(기본값)' } elseif ([int]$hs -eq 2) { $result.hags = '켜짐' } else { $result.hags = '꺼짐' }
} catch {}
# 마우스 가속(향상된 포인터 정밀도)
try {
  $ms = RegVal 'HKCU:\Control Panel\Mouse' 'MouseSpeed'
  if ($null -ne $ms) { $result.mouseAccel = ([string]$ms).Trim() -ne '0' }
  $sens = RegVal 'HKCU:\Control Panel\Mouse' 'MouseSensitivity'
  if ($null -ne $sens) { $result.mouseSens = [int]([string]$sens).Trim() }
} catch {}
$maTxt = '꺼짐'; if ($result.mouseAccel) { $maTxt = '향상된 포인터 정밀도 켜짐' }
Say ("      게임 모드: {0} / HAGS: {1} / 마우스 가속: {2} / 재부팅 대기: {3}" -f $result.gameMode, $result.hags, $maTxt, $(if ($result.rebootPending) { '있음' } else { '없음' }))

# ---------- 입력 장치·오디오 ----------
Say '[6/9] 마우스·키보드·오디오 확인' Yellow
$vidMap = @{ '046D' = 'Logitech'; '1532' = 'Razer'; '1038' = 'SteelSeries'; '1B1C' = 'Corsair'; '0951' = 'HyperX'; '03F0' = 'HP'; '0B05' = 'ASUS'; '045E' = 'Microsoft'; '05AC' = 'Apple'; '3434' = 'Keychron'; '1E7D' = 'ROCCAT'; '2516' = 'Cooler Master'; '1AF3' = 'ZOWIE' }
$pnpOk = [bool](Get-Command Get-PnpDeviceProperty -ErrorAction SilentlyContinue)
if ($pnpOk) { Import-Module PnpDevice -ErrorAction SilentlyContinue }
$pnpSw = [System.Diagnostics.Stopwatch]::StartNew()
function DevLabel($pnpId, $fallback) {
  $label = ''
  if ($script:pf) { [System.Windows.Forms.Application]::DoEvents() }
  if ($pnpId -and $pnpOk -and $pnpSw.ElapsedMilliseconds -lt 5000) {
    try {
      $v = (Get-PnpDeviceProperty -InstanceId $pnpId -KeyName 'DEVPKEY_Device_BusReportedDeviceDesc' -ErrorAction Stop).Data
      if ($v) { $label = [string]$v }
      if (-not $label) {
        $par = (Get-PnpDeviceProperty -InstanceId $pnpId -KeyName 'DEVPKEY_Device_Parent' -ErrorAction Stop).Data
        if ($par) { $v2 = (Get-PnpDeviceProperty -InstanceId $par -KeyName 'DEVPKEY_Device_BusReportedDeviceDesc' -ErrorAction Stop).Data; if ($v2) { $label = [string]$v2 } }
      }
    } catch {}
  }
  if (-not $label) { $label = [string]$fallback }
  $label = ($label -replace '\s+', ' ').Trim()
  if ($label -and $pnpId -match 'VID_([0-9A-Fa-f]{4})') {
    $vn = $vidMap[$matches[1].ToUpper()]
    if ($vn -and $label -notmatch [regex]::Escape($vn)) { $label = "$vn $label" }
  }
  return $label
}
$genRx = 'HID|PS/2|표준|규격|USB 입력|USB Input|Terminal Server|터미널 서버|Remote Desktop|원격 데스크톱|Keyboard Device|Mouse Device|키보드 장치|마우스 장치'
try {
  $mn = @(Get-CimInstance Win32_PointingDevice -OperationTimeoutSec 5 | ForEach-Object { DevLabel $_.PNPDeviceID $_.Name })
  $result.mice = [object[]](CleanList $mn $genRx)
} catch {}
try {
  $kn = @(Get-CimInstance Win32_Keyboard -OperationTimeoutSec 5 | ForEach-Object { DevLabel $_.PNPDeviceID $_.Name })
  $result.keyboards = [object[]](CleanList $kn $genRx)
} catch {}
try {
  $an = @(Get-CimInstance Win32_SoundDevice -OperationTimeoutSec 5 | ForEach-Object { $_.Name })
  $result.audio = [object[]](CleanList $an $null)
} catch {}
if ($result.mice) { Say ("      마우스: {0}" -f ($result.mice -join ', ')) }
if ($result.keyboards) { Say ("      키보드: {0}" -f ($result.keyboards -join ', ')) }
if ($result.audio) { Say ("      오디오: {0}" -f ($result.audio -join ', ')) }

# ---------- 네트워크 어댑터·게이트웨이 ----------
Say '[7/9] 네트워크 연결 확인' Yellow
# 기본 경로(메트릭이 가장 낮은 것) = 실제 인터넷으로 나가는 어댑터. VPN·가상 어댑터를 피함
$rt = $null
try { $rt = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -PolicyStore ActiveStore -ErrorAction Stop | Sort-Object { $_.RouteMetric + [int](Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric } | Select-Object -First 1 } catch {}
$cfg = $null
if ($rt) { $cfg = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter ("InterfaceIndex={0}" -f $rt.ifIndex) }
if (-not $cfg) { $cfg = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE' | Where-Object { $_.DefaultIPGateway } | Select-Object -First 1 }
$gateway = $null
if ($rt -and $rt.NextHop -match '^\d+\.\d+\.\d+\.\d+$' -and $rt.NextHop -ne '0.0.0.0') { $gateway = $rt.NextHop }
if ($cfg) {
  if (-not $gateway) { $gateway = @($cfg.DefaultIPGateway | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })[0] }
  $ad = Get-CimInstance Win32_NetworkAdapter -Filter ("Index={0}" -f $cfg.Index)
  $speed = ''
  if ($ad.Speed) { $speed = (" {0}Mbps" -f [math]::Round([double]$ad.Speed / 1e6)) }
  $kind = '유선'
  if ($ad.Name -match 'Wi-?Fi|Wireless|WLAN|802\.11') { $kind = '무선(와이파이)' }
  # 이름에 Wi-Fi 가 없는 USB 무선 랜(ipTIME A3000UA·Archer T3U 등): 매체 종류(802.11)나 어댑터 종류(9=무선)로 판별 — 관리자 권한 필요 없음
  if ($kind -eq '유선') {
    try { $na = Get-NetAdapter -InterfaceIndex $cfg.InterfaceIndex -ErrorAction Stop; if ([string]$na.PhysicalMediaType -match '802\.11|Wireless' -or [string]$na.NdisPhysicalMedium -eq '9') { $kind = '무선(와이파이)' } } catch {}
    if ($kind -eq '유선' -and $ad.AdapterTypeID -eq 9) { $kind = '무선(와이파이)' }
  }
  $result.adapter = ("{0} · {1}{2}" -f $kind, $ad.Name, $speed)
  Say ("      {0}" -f $result.adapter)
  Say ("      게이트웨이: {0}" -f $gateway)
}

# ---------- 핑 (ICMP) ----------
Say '[8/9] 핑 측정 (대상마다 20회)' Yellow
$targets = @()
if ($gateway) { $targets += ,@('게이트웨이(공유기/스위치)', $gateway, $true) }
$targets += ,@('KT DNS', '168.126.63.1', $false)
$targets += ,@('SK브로드밴드 DNS', '210.220.163.82', $false)
$targets += ,@('LG U+ DNS', '164.124.101.2', $false)
$targets += ,@('구글 DNS', '8.8.8.8', $false)
$targets += ,@('클라우드플레어 DNS', '1.1.1.1', $false)

$pinger = New-Object System.Net.NetworkInformation.Ping
$pings = @()
foreach ($t in $targets) {
  $rtts = New-Object System.Collections.ArrayList
  # 처음 5번 모두 응답이 없으면 그만(막힌 대상 때문에 오래 멈추지 않게)
  for ($i = 0; $i -lt 20; $i++) {
    try { $r = $pinger.Send($t[1], 1000); if ($r.Status -eq 'Success') { [void]$rtts.Add([double]$r.RoundtripTime) } } catch {}
    if ($i -eq 4 -and $rtts.Count -eq 0) { $i++; break }
    Nap 50
  }
  $sent = $i
  $recv = $rtts.Count
  $o = [ordered]@{ name = $t[0]; host = $t[1]; isGateway = $t[2]; sent = $sent; recv = $recv; loss = [math]::Round((($sent - $recv) / $sent) * 100) }
  if ($recv -gt 0) {
    $o.avg = Round1 (($rtts | Measure-Object -Average).Average)
    $o.min = [double]($rtts | Measure-Object -Minimum).Minimum
    $o.max = [double]($rtts | Measure-Object -Maximum).Maximum
    $srt = @($rtts | Sort-Object); $o.med = Round1 $srt[[int][math]::Floor(($srt.Count - 1) / 2)]  # 중간값: 한두 번 튐에 흔들리지 않는 기준
    $j = 0; for ($k = 1; $k -lt $recv; $k++) { $j += [math]::Abs($rtts[$k] - $rtts[$k - 1]) }
    if ($recv -gt 1) { $o.jitter = Round1 ($j / ($recv - 1)) } else { $o.jitter = 0 }
    $col = 'Green'; if ($o.loss -ge 10 -or ($t[2] -and $o.med -gt 3) -or $o.avg -gt 60) { $col = 'Red' } elseif ($o.loss -gt 0 -or ($t[2] -and $o.avg -gt 3)) { $col = 'Yellow' }
    Say ("      {0,-22} 평균 {1,5}ms  최소 {2,4}  최대 {3,4}  지터 {4,4}ms  손실 {5}%" -f $t[0], $o.avg, $o.min, $o.max, $o.jitter, $o.loss) $col
  } else {
    Say ("      {0,-22} 응답 없음 (손실 100%)" -f $t[0]) Red
  }
  $pings += $o
}
$result.pings = [object[]]$pings

# ---------- 게임사 서버 접속 시간 (TCP 443) ----------
Say '[9/9] 게임사 웹 서버 접속 시간 (TCP, 게임 매치 서버가 아니라 가까운 웹/CDN 서버)' Yellow
$hosts = @(
  @('라이엇 (롤·발로란트)', 'www.leagueoflegends.com'),
  @('크래프톤 (배그)', 'pubg.com'),
  @('넥슨 (FC·서든·메이플)', 'www.nexon.com'),
  @('블리자드 (오버워치)', 'kr.battle.net'),
  @('스토브 (로스트아크)', 'lostark.game.onstove.com'),
  @('로블록스', 'www.roblox.com'),
  @('엔씨소프트 (리니지)', 'www.plaync.com')
)
$tcp = @()
foreach ($h in $hosts) {
  $o = [ordered]@{ name = $h[0]; host = $h[1]; port = 443; n = 5; fail = 0; ok = $false }
  $ip = $null
  try { $dt = [System.Net.Dns]::GetHostAddressesAsync($h[1]); if ($dt.Wait(3000)) { $ip = $dt.Result | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | Select-Object -First 1 } } catch {}
  $times = New-Object System.Collections.ArrayList
  if ($ip) {
    # 첫 번째 시도는 준비 시간(소켓 초기화)이 섞여 버림
    for ($i = 0; $i -lt 6; $i++) {
      $c = New-Object System.Net.Sockets.TcpClient
      $sw = [System.Diagnostics.Stopwatch]::StartNew()
      try {
        $task = $c.ConnectAsync($ip, 443)
        $okc = $task.Wait(1500) -and $c.Connected; $sw.Stop()
        if ($i -gt 0) { if ($okc) { [void]$times.Add($sw.Elapsed.TotalMilliseconds) } else { $o.fail++ } }
      } catch { if ($i -gt 0) { $o.fail++ } } finally { $c.Close() }
      # 처음 3번 모두 실패하면 그 서버는 막힌 것으로 보고 넘어감(오래 멈추지 않게)
      if ($i -ge 2 -and $times.Count -eq 0) { $o.fail = 5; break }
      Nap 80
    }
  } else { $o.fail = 5 }
  if ($times.Count) {
    $o.ok = $true
    $o.avg = Round1 (($times | Measure-Object -Average).Average)
    $o.min = Round1 (($times | Measure-Object -Minimum).Minimum)
    Say ("      {0,-24} 평균 {1,5}ms  최소 {2,5}ms" -f $h[0], $o.avg, $o.min)
  } else { Say ("      {0,-24} 접속 실패" -f $h[0]) Red }
  $tcp += $o
}
$result.tcp = [object[]]$tcp

# ---------- 요약 ----------
$warns = New-Object System.Collections.ArrayList
$oks = New-Object System.Collections.ArrayList
try {
  # 롤·발로란트(뱅가드) 실행 조건(게임이 아예 안 켜지는 문제라 맨 앞에): 윈도우 11 은 보안 부팅·TPM 2.0, 윈도우 10 은 빌드 19041(2004) 이상
  $sbOff = ($result.os -eq 'win11' -and [string]$result.secureBoot -match '꺼짐')
  $tpmBad = ($result.os -eq 'win11' -and [string]$result.tpm -match '없음|\b1\.2\b')
  if ($sbOff) {
    if ($result.diskless) { [void]$warns.Add('보안 부팅 꺼짐 - 롤·발로란트 실행 안 됨(VAN9003): 노하드는 CSM 을 바로 끄면 네트워크 부팅이 안 될 수 있어 업체에 UEFI·보안 부팅 지원부터 확인') }
    else { [void]$warns.Add('보안 부팅 꺼짐 - 롤·발로란트 실행 안 됨(VAN9003): BIOS(부팅 때 Del/F2) > Boot 에서 CSM 끄기·Secure Boot 켜기') }
  }
  if ($tpmBad) {
    if ([string]$result.tpm -match '1\.2') { [void]$warns.Add('TPM 1.2 - 롤·발로란트는 TPM 2.0 필요(VAN9001): BIOS 에서 펌웨어 TPM(인텔 PTT·AMD fTPM)으로') }
    else { [void]$warns.Add('TPM 2.0 없음·꺼짐 - 롤·발로란트 실행 안 됨(VAN9001): BIOS 에서 인텔은 PTT, AMD 는 fTPM 켜기') }
  }
  if ($result.os -eq 'win11' -and -not $sbOff -and -not $tpmBad -and $result.secureBoot -eq '켜짐' -and [string]$result.tpm -match '2\.0') { [void]$oks.Add('보안 부팅 켜짐 · TPM 2.0 (롤·발로란트 실행 조건 충족)') }
  if ($result.osBuild -and $result.osBuild -lt 19041) { [void]$warns.Add(("윈도우 빌드 {0} - 롤·발로란트 실행 안 됨(VAN 9004): 윈도우 업데이트로 22H2 이상으로" -f $result.osBuild)) }
  if ($result.os -eq 'win10-32') { [void]$warns.Add('32비트 윈도우 - 인기 게임은 모두 64비트 전용이라 64비트 윈도우를 새로 설치해야 해요') }
  # 모니터 주사율 (웹 앱과 같은 기준: 60Hz 인데 더 높게 되거나, 60Hz 넘게 쓰는데 최대보다 10Hz 이상 낮게 설정)
  function HzLow($cur, $mx) { return ($cur -gt 1 -and $mx -and (($cur -le 61 -and $mx -gt 61) -or ($cur -gt 61 -and $mx -ge ($cur + 10)))) }
  $hzChecked = $false
  # 내장 그래픽 단자에 꽂혔으면 그것부터(주사율도 그 때문에 묶였을 수 있어 주 모니터 주사율 판정은 뺌)
  if ($result.monitorOnIgpu) { [void]$warns.Add('모니터가 메인보드(내장 그래픽) 단자에 연결됨 - 그래픽카드 단자로 옮기기(게임이 내장 그래픽으로 돌아 프레임이 크게 떨어지고, 주사율이 60Hz로 묶일 수 있음)'); $hzChecked = $true }
  foreach ($d in $displays) {
    if ($result.monitorOnIgpu -and $d.primary) { continue }
    $nmTxt = $d.name; if (-not $nmTxt) { $nmTxt = '모니터' }
    if (HzLow $d.hz $d.maxHz) {
      [void]$warns.Add(("{0}: {1}Hz로 설정됨 (최대 {2}Hz 가능) - 디스플레이 설정 > 고급 디스플레이에서 변경, 목록에 없으면 DP 케이블·그래픽카드 단자 확인" -f $nmTxt, $d.hz, $d.maxHz)); $hzChecked = $true
    } elseif ($d.hz -gt 1) {
      $t60 = ''; if ($d.hz -le 61) { $t60 = ' (60Hz 모니터 - FPS 게임 좌석은 144Hz 이상 권장)' }
      [void]$oks.Add(("{0}: {1}Hz{2}" -f $nmTxt, $d.hz, $t60)); $hzChecked = $true
    }
  }
  if (-not $hzChecked -and $result.hz) {
    if (HzLow $result.hz $result.monitorMaxHz) { [void]$warns.Add(("모니터 {0}Hz로 설정됨 (최대 {1}Hz 가능) - 디스플레이 설정 > 고급 디스플레이에서 변경" -f $result.hz, $result.monitorMaxHz)) }
    else { [void]$oks.Add(("모니터 {0}Hz" -f $result.hz)) }
  }
  # 전원 관리
  if ($result.power) {
    # 복제한 고성능·최고의 성능(새 GUID, 영문 이름)도 정상으로. 절전·균형만 경고, 그 밖의 사용자 지정은 확인 안내
    if ($result.cpu -match '(7900|7950|9900|9950)X3D' -and $result.power -match '균형|Balanced') { [void]$oks.Add(("전원 관리: {0} (듀얼 CCD X3D 는 균형 조정이 맞음 - AMD 코어 파킹)" -f $result.power)) }
    elseif ($result.cpu -match '(7900|7950|9900|9950)X3D' -and $result.power -match '고성능|최고|High performance|Ultimate') { [void]$warns.Add(("전원 관리 [{0}] - 듀얼 CCD X3D CPU 는 균형 조정이어야 게임이 캐시 코어로 가요(AMD 칩셋 드라이버)" -f $result.power)) }
    elseif ($result.power -match '고성능|최고|High performance|Ultimate') { [void]$oks.Add(("전원 관리: {0}" -f $result.power)) }
    elseif ($result.power -match '절전|균형|Power saver|Balanced') { [void]$warns.Add(("전원 관리가 [{0}] - 고성능으로 바꾸면 좋아요" -f $result.power)) }
    else { [void]$oks.Add(("전원 관리: {0} (사용자 지정 - 고성능 계열인지 확인)" -f $result.power)) }
  }
  # XMP
  if ($result.ramXmpOff -eq $true) { [void]$warns.Add(("메모리가 정격보다 느리게 동작 ({0} / 정격 {1}MT/s) - BIOS에서 XMP/EXPO 켜기 확인" -f $result.ramSpeed, $result.ramRated)) }
  elseif ($result.ramXmpOff -eq $false -and $result.ramRatedSrc -eq 'spd' -and $result.ramRated -and $result.ramSpeed -lt ($result.ramRated * 0.97)) { [void]$oks.Add(("메모리 {0}MT/s (램은 {1}까지 지원) - XMP 없는 일반 램이 CPU 규격 속도로 동작, 정상(원하면 BIOS에서 수동 설정)" -f $result.ramSpeed, $result.ramRated)) }
  elseif ($result.ramXmpOff -eq $false) { [void]$oks.Add(("메모리 속도 정상 ({0}MT/s)" -f $result.ramSpeed)) }
  elseif ($result.ramXmpLocked) { [void]$oks.Add(("메모리 {0}MT/s - 이 보드 칩셋은 메모리 오버클럭(XMP)을 지원하지 않아 기본 속도로 동작(정상)" -f $result.ramSpeed)) }
  # 재부팅 대기
  # 노하드는 재부팅하면 서버 이미지로 돌아가 이 표시가 남을 수 있어 참고로만(웹 앱과 같게)
  if ($result.rebootPending) {
    if ($result.diskless) { [void]$oks.Add('재부팅 대기 표시 있음 - 노하드: 업데이트는 서버 이미지(수퍼 PC)에서 적용·재부팅(참고)') }
    else { [void]$warns.Add('윈도우 업데이트 후 재부팅 대기 중 - 영업 전 재부팅') }
  }
  # 디스크 여유 공간
  # 드라이브마다 10% 미만이면(웹 앱과 같은 기준). 노하드 드라이브는 서버 이미지·게임 디스크라 참고로만
  $lowDrv = 0
  foreach ($dk in $disks) {
    if (-not $dk.size -or $null -eq $dk.free -or ($dk.free / $dk.size) -ge 0.1) { continue }
    $lowDrv++
    $dkTxt = ("{0} 드라이브 여유 공간 {1}GB ({2}%)" -f $dk.name, $dk.free, [int][math]::Round($dk.free / $dk.size * 100))
    if ($result.diskless) { [void]$oks.Add($dkTxt + ' - 노하드: 좌석에서 지우지 말고 노하드 서버에서 정리(참고)') }
    else { [void]$warns.Add($dkTxt + ' - 게임 패치가 실패할 수 있어요, 필요 없는 파일·게임 정리') }
  }
  if (-not $lowDrv -and $null -ne $result.sysFreePct) { [void]$oks.Add(("{0} 드라이브 여유 공간 {1}%" -f $sysDrv, $result.sysFreePct)) }
  foreach ($pd in $physDisks) { if ($pd.health -and $pd.health -notmatch '^(Healthy|OK|Unknown)$') { [void]$warns.Add(("디스크 상태 이상: {0} ({1})" -f $pd.name, $pd.health)) } }
  # 그래픽 드라이버 날짜 (주 그래픽카드)
  $mainGpu = $null
  # 외장 그래픽 먼저(내장 'AMD Radeon(TM) Graphics' 가 목록 앞에 있어도 NVIDIA·Radeon RX·Arc 를 고르도록)
  foreach ($gp in $gpus) { if (-not $gp.virtual -and $gp.name -match 'NVIDIA|GeForce|Radeon RX|Radeon Pro|Arc') { $mainGpu = $gp; break } }
  if (-not $mainGpu) { foreach ($gp in $gpus) { if (-not $gp.virtual -and $gp.name -match 'Radeon|AMD') { $mainGpu = $gp; break } } }
  if (-not $mainGpu) { foreach ($gp in $gpus) { if (-not $gp.virtual) { $mainGpu = $gp; break } } }
  if ($mainGpu -and $mainGpu.driverDate) {
    $ddt = [datetime]::ParseExact($mainGpu.driverDate, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
    if ($ddt -lt (Get-Date).AddDays(-365)) { [void]$warns.Add(("그래픽 드라이버가 오래됨 ({0}) - 최신 드라이버 설치 권장" -f $mainGpu.driverDate)) }
    else { [void]$oks.Add(("그래픽 드라이버 날짜 {0}" -f $mainGpu.driverDate)) }
  }
  # GPU 온도
  if ($gpuLive -and $null -ne $gpuLive.tempC) {
    if ($gpuLive.tempC -gt 85) { [void]$warns.Add(("그래픽카드 온도 {0}도 (85도 초과) - 먼지·팬 점검" -f $gpuLive.tempC)) }
    else { [void]$oks.Add(("그래픽카드 온도 {0}도" -f $gpuLive.tempC)) }
  }
  # 마우스 가속
  # K 없는 인텔 12~14세대 + B·H 칩셋 보드: 장기 전력(PL1)이 65W로 묶이는 경우가 많음(사용자 PC에서 확인된 원인)
  if ($result.cpu -match 'i[579]-1[234]\d{3}F?\b' -and $result.cpu -notmatch 'i[579]-1[234]\d{3}KF?\b' -and $result.board -match '\b[BH][67]\d0') { [void]$warns.Add('K 없는 인텔 CPU + B/H 보드: 장기 전력 제한(PL1)이 65W로 묶였을 수 있어요 - HWiNFO로 PL1 확인, 65W면 BIOS에서 95~150W로') }
  if ($result.mouseAccel -eq $true) { [void]$warns.Add('마우스: 향상된 포인터 정밀도 켜짐 (FPS 게임은 끄는 게 좋아요)') }
  elseif ($result.mouseAccel -eq $false) { [void]$oks.Add('마우스 가속 꺼짐') }
  # 메모리 사용량
  if ($result.memUsedPct -gt 85) { [void]$warns.Add(("메모리 사용 {0}% - 백그라운드 프로그램 확인" -f $result.memUsedPct)) }
  # 백그라운드 프로그램 CPU(웹 앱과 같은 기준 25%, 점검 프로그램 자신은 이미 빠짐)
  $tp0 = @($result.topProcs)[0]
  if ($tp0 -and $tp0.pct -ge 25) { [void]$warns.Add(("백그라운드 프로그램이 CPU를 많이 씀: {0} {1}% - 모르는 프로그램이면 작업 관리자에서 확인(채굴·광고 프로그램일 수 있음)" -f $tp0.name, [int]$tp0.pct)) }
  # 게이트웨이
  $gwp = $null
  foreach ($pp in $pings) { if ($pp.isGateway) { $gwp = $pp; break } }
  $gwFine = ($gwp -and $gwp.recv -gt 0 -and $gwp.loss -lt 10 -and $gwp.med -le 3)
  if (-not $gateway) { [void]$warns.Add('게이트웨이(공유기/스위치)를 찾지 못함 - 랜선·네트워크 설정 확인') }
  elseif ($gwp) {
    if ($gwp.recv -eq 0) { [void]$warns.Add('게이트웨이 핑 응답 없음 (장비가 핑을 막았거나 연결 문제)') }
    # 공유기·스위치는 자기 앞으로 온 핑을 늦게·가끔 버리며 답하기도 함 → 1번 손실·몇 번 튐은 참고, 2/20 이상 손실이나 중간값이 느리면 문제
    elseif ($gwp.loss -ge 10 -or $gwp.med -gt 3) { [void]$warns.Add(("게이트웨이 핑 불안정 (중간값 {0}ms, 손실 {1}%) - 랜선·스위치 점검" -f $gwp.med, $gwp.loss)) }
    elseif ($gwp.loss -gt 0 -or $gwp.avg -gt 3) { [void]$oks.Add(("게이트웨이 핑 대체로 정상 (중간값 {0}ms, 최대 {1}ms, 손실 {2}%) - 가끔 튐은 공유기 특성일 수 있음" -f $gwp.med, $gwp.max, $gwp.loss)) }
    else { [void]$oks.Add(("게이트웨이 핑 정상 ({0}ms)" -f $gwp.avg)) }
  }
  # 외부 인터넷: 핑이 모두 막혔어도 게임사 서버 접속(TCP)이 되면 방화벽이 핑만 막은 것
  $extAll = @($pings | Where-Object { -not $_.isGateway })
  $extOk = @($extAll | Where-Object { $_.recv -gt 0 -and $null -ne $_.avg })
  if ($extAll.Count -and -not $extOk.Count) {
    if (@($tcp | Where-Object { $_.ok }).Count) { [void]$oks.Add('외부 핑은 모두 막힘 - 게임사 서버 접속은 정상(매장 방화벽·공유기가 핑만 막은 경우, 게임엔 보통 문제없음)') }
    elseif ($gwFine) { [void]$warns.Add('외부 인터넷 응답 없음(매장 안 게이트웨이는 정상) - 공유기 바깥(통신사 회선) 문제일 수 있어요: 공유기·모뎀 WAN 표시등, 통신사 장애 확인') }
    else { [void]$warns.Add('외부 인터넷 응답 없음 - 랜선·공유기·모뎀 전원과 연결 확인') }
  } elseif ($extOk.Count) {
    $ea = @($extOk | ForEach-Object { [double]$_.avg } | Sort-Object); $em = $ea[[int][math]::Floor($ea.Count / 2)]
    if ($ea.Count % 2 -eq 0) { $em = ($ea[$ea.Count / 2 - 1] + $ea[$ea.Count / 2]) / 2 }
    if ($gwFine -and $em -gt 40) { [void]$warns.Add(("외부 핑이 높음 (중간값 {0}ms) - 매장 안은 정상, 통신사에 회선 상태 문의" -f [math]::Round($em))) }
    else { [void]$oks.Add(("외부 핑 {0}ms (중간값)" -f [math]::Round($em))) }
  }
  # 랜: 와이파이, 1Gbps 아닌 유선 연결(랜선 8가닥 중 4가닥만 연결 등)
  if ($result.adapter) {
    if ([string]$result.adapter -match '무선|Wi-?Fi|Wireless|WLAN|802\.11') { [void]$warns.Add('와이파이로 연결됨 - 게임용 좌석은 유선 랜 권장') }
    elseif ([string]$result.adapter -match '(\d+)\s*Mbps') {
      $lk = [int]$matches[1]
      if ($lk -gt 0 -and $lk -lt 1000) { [void]$warns.Add(("랜 연결 속도 {0}Mbps - 1Gbps 가 아니에요: 랜선(8가닥 모두 연결된 Cat5e 이상)·허브 포트 확인" -f $lk)) }
      elseif ($lk -ge 1000) { [void]$oks.Add(("유선 랜 {0}Mbps" -f $lk)) }
    }
  }
} catch {}
$result.warns = [object[]]@($warns)

# ---------- 결과 코드 ----------
$json = $result | ConvertTo-Json -Depth 6 -Compress
$code = 'PCBANG1:' + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
$copied = $false
try { Set-Clipboard -Value $code -ErrorAction Stop; $copied = $true } catch { $code | clip.exe; $copied = ($LASTEXITCODE -eq 0) }
# 공유 폴더에서 실행하면 모든 좌석이 같은 파일을 덮어쓰므로 바탕화면에 저장
$base2 = $base; $onNet = $base2 -like '\\*'
if (-not $onNet) { try { $onNet = (New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($base2))).DriveType -eq 'Network' } catch {} }
if ($onNet) { $base2 = [Environment]::GetFolderPath('Desktop') }
$outFile = Join-Path $base2 'pc-check-result.txt'; $saved = $false
try { $code | Out-File -FilePath $outFile -Encoding ascii -ErrorAction Stop; $saved = $true } catch {
  $outFile = Join-Path ([Environment]::GetFolderPath('Desktop')) 'pc-check-result.txt'
  try { $code | Out-File -FilePath $outFile -Encoding ascii -ErrorAction Stop; $saved = $true } catch {}
}
# 공유 폴더에도 저장 (응답 없으면 8초 뒤 포기)
$shareMsg = $null
if ($Share) {
  try {
    $tag = $computer; if ($null -ne $seatVal) { $tag = [string]$seatVal }
    $tag = ([string]$tag) -replace '[\\/:*?"<>|\s]', '_'
    if (-not $tag) { $tag = 'unknown' }
    $fname = 'seat-' + $tag + '.txt'
    $writer = 'param($dir, $name, $text) try { if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null }; $p = Join-Path $dir $name; [System.IO.File]::WriteAllText($p, $text, (New-Object System.Text.UTF8Encoding($false))); $p } catch { ''ERR:'' + $_.Exception.Message }'
    Say ("      공유 폴더에 저장 중: {0}" -f $Share)
    $shareMsg = InvokeTimed $writer @($Share, $fname, ($code + "`r`n")) 8000
  } catch { $shareMsg = 'ERR:' + $_.Exception.Message }
}

Say ''
Say '==============================================' Cyan
Say '  점검 요약' Cyan
Say '==============================================' Cyan
$okMark = [string][char]0x25CB; $warnMark = [string][char]0x25B2
if ($env:WT_SESSION) { $okMark = [string][char]0x2714; $warnMark = [string][char]0x26A0 }
foreach ($w in $warns) { Say ("  {0} {1}" -f $warnMark, $w) Yellow }
foreach ($k in $oks) { Say ("  {0} {1}" -f $okMark, $k) Green }
if (-not $warns.Count) { Say '  특별히 손볼 곳이 없어요.' Green }

Say ''
Say '==============================================' Cyan
if ($copied) { Say '  결과 코드를 클립보드에 복사했어요.' Green } else { Say '  클립보드 복사 실패: 아래 파일을 열어 복사하세요.' Red }
if ($saved) { Say ("  파일로도 저장: {0}" -f $outFile) }
if ($Share) {
  if ($shareMsg -and -not ([string]$shareMsg).StartsWith('ERR:')) { Say ("  공유 폴더에도 저장: {0}" -f $shareMsg) Green }
  else { Say ("  공유 폴더 저장 실패 ({0}): {1}" -f $Share, ([string]$shareMsg -replace '^ERR:', '')) Red }
}
Say '  웹 앱 [내 사양] 탭 -> 결과 붙여넣기 칸에 Ctrl+V 하세요.'
Say '==============================================' Cyan
Say ''
if ($gui) {
  $script:pfAllowClose = $true
  try { if ($script:pf -and -not $script:pf.IsDisposed) { $script:pf.Close(); $script:pf.Dispose() } } catch {}
  $script:pf = $null
  $notes = @()
  if ($copied) { $notes += '결과 코드를 클립보드에 복사했어요. 웹 앱 [내 사양] 탭 → 결과 붙여넣기 칸에 Ctrl+V 하세요.' } else { $notes += '클립보드 복사 실패: [결과 코드 복사]를 다시 누르거나 결과 파일을 여세요.' }
  if ($saved) { $notes += ('파일: {0}' -f $outFile) }
  if ($Share) {
    if ($shareMsg -and -not ([string]$shareMsg).StartsWith('ERR:')) { $notes += ('공유 폴더에도 저장: {0}' -f $shareMsg) }
    else {
      $why = (([string]$shareMsg -replace '^ERR:', '') -replace '\s+', ' ').Trim()
      $nt0 = ('공유 폴더 저장 실패 ({0})' -f $Share); if ($why) { $nt0 += (': ' + $why) }
      $notes += $nt0
      # 윈도우 11 24H2 는 암호 없는(게스트) 공유 폴더 접속을 막고 SMB 서명을 요구함
      if ($why -match '게스트|guest|서명|signing|signature') { $notes += '윈도우 11 24H2 는 암호 없는(게스트) 공유 폴더를 막아요 - 공유 폴더에 계정·암호를 쓰거나 서버의 SMB 설정을 확인하세요.' }
      elseif ($why -match '시간 초과') { $notes += '공유 폴더 PC(카운터·NAS)가 꺼져 있거나 네트워크가 막혀 있어요.' }
      elseif ($why -match '액세스|거부|access|denied|권한') { $notes += '공유 폴더에 쓰기 권한(Everyone 쓰기 또는 계정)을 확인하세요.' }
    }
  }
  $rf = $null; if ($saved) { $rf = $outFile }
  try { ShowResult @($warns) @($oks) $notes $code $rf } catch { $gui = $false; NeedConsole; Say ('결과 창을 열지 못했어요: {0}' -f $_.Exception.Message) Yellow }
}
# bat 으로 콘솔 모드 실행이면 결과를 읽을 수 있게 기다림(bat 은 더 이상 pause 하지 않음)
# (콘솔을 보여 줄 수 없으면 보이지 않는 창에서 기다리지 않음)
if (-not $gui -and $env:PCB_BAT) { if ((ShowConsole) -or -not $env:PCB_HIDE) { try { [void](Read-Host '엔터를 누르면 닫혀요') } catch {} } }
# 응답 없는 공유 폴더 작업이 남아 있으면 창이 닫히지 않을 수 있어 바로 종료
if ($timedOutJobs) { [Environment]::Exit(0) }
exit 0
