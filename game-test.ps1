# PC방 게임 점검 - 실전 게임 테스트 (Windows PowerShell 5.1 이상)
# 실제 게임을 하는 동안 FPS·프레임 시간(PresentMon), CPU·그래픽 사용률, 그래픽 온도·클럭,
# 메모리, 게이트웨이·외부·게임 서버 핑을 1초마다 기록하고 결과 코드(PCBANGG1:...)를 만듭니다.
# 사용법:
#   game-test.bat                      (측정 시간을 물어봄)
#   game-test.bat -Seconds 120 -Delay 20 -Seat 23 -Share \\SERVER\pcbang
#   game-test.bat -UntilStop             (멈출 때까지: 진행 창의 [측정 끝내기], 콘솔은 Enter 를 누른 순간까지 기록, 최대 60분)
# FPS 측정(PresentMon)은 관리자 권한이 필요합니다. bat이 관리자 권한을 요청해요.
# 정보는 어디로도 전송하지 않습니다(핑 신호만 나감).
# 진단 기록: %TEMP%\pcbang-game-test-log.txt - 단계별 진행·화면에 나온 글·측정 중 1초마다의 값(프로그램이나 게임이 멈췄을 때 확인용, 지난 실행은 -prev).
#   공유 폴더(-Share)를 정하면 10초마다 거기에도 game-좌석-시각-log.txt 로 이어 씀(노하드·복원 PC 는 다시 켜면 임시 폴더가 지워져서)

param(
  [int]$Seconds = 0,
  [int]$Delay = -1,
  [string]$Seat = '',
  [string]$Share = '',
  [switch]$NoGui,
  # 멈출 때까지 측정(설정 창의 '멈출 때까지'와 같음): [측정 끝내기](콘솔은 Enter)를 누른 순간까지, 최대 60분. 이때 -Seconds 는 쓰지 않음
  [switch]$UntilStop,
  # bat 이 관리자 권한으로 다시 띄운 것인지(bat 이 붙임: 권한 요청을 두 번 하지 않게)
  [switch]$PcbElevated
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
Remove-TypeData System.Array -ErrorAction SilentlyContinue

function Say($t, $c) { if ($c) { Write-Host $t -ForegroundColor $c } else { Write-Host $t }; if ($script:capture) { [void]$script:capLines.Add([string]$t) }; Log $t }
# 진단 기록(아래 '진단 기록'에서 파일을 엶): 시각을 붙여 한 줄씩. 파일을 못 열었거나 빈 줄이면 아무것도 안 함
$script:logW = $null
function Log($m) { if ($script:logW -and ([string]$m).Trim()) { try { $script:logW.WriteLine(('[{0}] {1}' -f [DateTime]::Now.ToString('HH:mm:ss.fff', [Globalization.CultureInfo]::InvariantCulture), $m)) } catch {} } }
function LogV($v) { if ($null -eq $v) { return '-' }; return [string]$v }
# 끝날 때: 조용히 넘긴 오류(같은 것은 묶어 많은 순서로 12개 - 대부분 이 PC에 없는 기능이라 정상)와 끝난 이유
function LogEnd($why) {
  if (-not $script:logW -or $script:logEnded) { return }
  $script:logEnded = $true
  try {
    $ed = @($Error | Select-Object -First 300 | ForEach-Object { $ln = $null; try { $ln = $_.InvocationInfo.ScriptLineNumber } catch {}; ('{0}줄: {1}' -f $ln, ([string]$_.Exception.Message).Split("`n")[0].Trim()) } | Group-Object | Sort-Object Count -Descending | Select-Object -First 12)
    foreach ($x in $ed) { Log ('조용히 넘긴 오류 {0}번 - {1}' -f $x.Count, $x.Name) }
  } catch {}
  Log ('끝: {0}' -f $why)
  # 공유 폴더 사본: 마지막 줄까지 쓰고 멈추게 함(공유 폴더가 응답하지 않으면 3초만 기다림)
  if ($script:logCp) {
    try {
      $script:logCp.st.stop = $true; $w = [System.Diagnostics.Stopwatch]::StartNew()
      while (-not $script:logCp.st.done -and $w.Elapsed.TotalSeconds -lt 3) { if ($gui) { try { [System.Windows.Forms.Application]::DoEvents() } catch {} }; Start-Sleep -Milliseconds 50 }
      if ($script:logCp.st.done) { try { $script:logCp.ps.Dispose() } catch {} }
    } catch {}
  }
}
$script:capture = $false; $script:capLines = New-Object System.Collections.ArrayList

# ---------- 창 화면(GUI) ----------
# 윈도우 기본 WinForms 사용(설치 필요 없음). 창을 못 띄우면(서버 코어 등) 기존 콘솔 방식으로 진행
$gui = $false
# 콘솔 창 보이기/숨기기(bat 은 콘솔을 숨긴 채 시작함. 창 화면을 못 쓰면 콘솔을 다시 보여 줌)
$script:conOk = $false
try { Add-Type -Name Win -Namespace PcbCon -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n); [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid); [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] list, uint n);' -IgnoreWarnings -ErrorAction Stop; $script:conOk = $true } catch {}
function ShowConsole { if (-not $script:conOk) { return $false }; try { $h = [PcbCon.Win]::GetConsoleWindow(); if ($h -ne [IntPtr]::Zero) { [void][PcbCon.Win]::ShowWindow($h, 5); return $true } } catch {}; return $false }
# 콘솔로 진행해야 하는데 bat 이 숨긴 콘솔을 다시 보여 줄 수 없으면(보안 정책으로 Add-Type 이 막힌 PC 등) 보이지 않는 창에서 입력을 기다리지 않게 끝냄 → bat 이 오류 창을 띄움
function NeedConsole {
  if (-not (ShowConsole) -and $env:PCB_HIDE) {
    $why = '창 화면을 못 띄우고 숨긴 콘솔도 다시 보여 줄 수 없어 끝냄(보안 정책으로 창 화면 기능이 막힌 PC 등)'
    if ($script:logW) { LogEnd $why }
    else { try { [System.IO.File]::AppendAllText((Join-Path $env:TEMP 'pcbang-game-test-log.txt'), ('[{0}] 실전 게임 테스트 - {1}{2}' -f [DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture), $why, [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($true))) } catch {} }
    exit 1
  }
}
# 지금 맨 앞에 있는 창의 프로세스 번호(측정 중 게임을 내리고 다른 창을 본 시간을 세는 데 씀). 응답 없는 창 대신 윈도우가 띄운 대체 창
#  (창 종류 Ghost - 게임이 5초 넘게 멈추면 나옴, 주인은 dwm 등 다른 프로세스)은 모르는 것($null) - 게임 창을 내린 게 아님(확인은 아래 맨 앞 창 감시의 C#)
function FgPid { if (-not $script:conOk) { return $null }; try { $h = [PcbCon.Win]::GetForegroundWindow(); if ($h -eq [IntPtr]::Zero) { return $null }; if ($script:fgwOk -and [PcbFgW]::IsGhost($h)) { return $null }; $fp = [uint32]0; [void][PcbCon.Win]::GetWindowThreadProcessId($h, [ref]$fp); if ($fp -gt 0) { return [int]$fp } } catch {}; return $null }
if (-not $NoGui) { try { Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop; [System.Windows.Forms.Application]::EnableVisualStyles(); $gui = $true } catch { $gui = $false } }
if (-not $gui) { NeedConsole }
# 바로가기(인수 포함)·관리자 권한으로 실행 등으로 cmd 가 이 프로그램만을 위해 콘솔을 만든 경우(콘솔에 cmd·PowerShell 뿐)에도 콘솔을 숨김.
# PowerShell·명령 프롬프트 창에서 실행했으면 그 창(콘솔을 같이 쓰는 프로그램이 더 있음)은 그대로 둠
if ($gui -and $env:PCB_MAYHIDE -and -not $env:PCB_HIDE -and $script:conOk) {
  try { $cl = New-Object 'uint32[]' 8; if ([PcbCon.Win]::GetConsoleProcessList($cl, 8) -le 2) { $h = [PcbCon.Win]::GetConsoleWindow(); if ($h -ne [IntPtr]::Zero) { [void][PcbCon.Win]::ShowWindow($h, 0); $env:PCB_HIDE = 'self' } } } catch {}
}
# 한 번에 하나만: 측정 중에 또 실행하면 두 번째 PresentMon 이 첫 번째 측정을 끊어 버림
$script:mtx = $null; $own = $true
try { $script:mtx = New-Object System.Threading.Mutex($false, 'Local\pcbang_game_test'); $own = $script:mtx.WaitOne(0) }
catch { $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }; $own = -not ($ex -is [System.UnauthorizedAccessException]) }
if (-not $own) {
  $msg = '실전 게임 테스트가 이미 실행 중이에요. 먼저 띄운 창(작업 표시줄)을 확인하세요.'
  if ($gui) { try { [void][System.Windows.Forms.MessageBox]::Show($msg, 'PC방 실전 게임 테스트') } catch {} } else { Say $msg Yellow; if ($env:PCB_BAT) { try { [void](Read-Host '엔터를 누르면 닫혀요') } catch {} } }
  exit 0
}
# ---------- 진단 기록 ----------
# 프로그램이나 게임이 멈췄을 때 어디까지 했는지·그때 PC 상태가 어땠는지 보도록 임시 폴더에 남김(결과 코드에는 안 들어감. 공유 폴더가 있으면 사본도 - 아래 LogCopyStart).
# 단계별 진행·화면에 나온 글·측정 중 1초마다의 값. 지난 실행 기록은 -prev 로 하나만 남김. 쓰는 중에도 메모장으로 열어 볼 수 있음
# (한 번에 하나만 실행되는 것을 확인한 뒤에 엶: 두 번째 실행이 측정 중인 기록을 밀어내지 않게)
$script:logPath = $null
try {
  $script:logPath = Join-Path $env:TEMP 'pcbang-game-test-log.txt'
  if (Test-Path -LiteralPath $script:logPath) { Move-Item -LiteralPath $script:logPath -Destination (Join-Path $env:TEMP 'pcbang-game-test-log-prev.txt') -Force -ErrorAction SilentlyContinue }
  $lfs = New-Object System.IO.FileStream($script:logPath, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
  $script:logW = New-Object System.IO.StreamWriter($lfs, (New-Object System.Text.UTF8Encoding($true)))
  $script:logW.AutoFlush = $true
} catch { $script:logW = $null }
Log ('실전 게임 테스트 시작 - PowerShell {0} · {1} · 인수: {2}' -f $PSVersionTable.PSVersion, [Environment]::OSVersion.VersionString, ((@($PSBoundParameters.GetEnumerator()) | ForEach-Object { '-{0} {1}' -f $_.Key, $_.Value }) -join ' '))
$uiFont = $null; $uiBig = $null
if ($gui) { $uiFont = New-Object System.Drawing.Font('Malgun Gothic', 10); $uiBig = New-Object System.Drawing.Font('Malgun Gothic', 14, [System.Drawing.FontStyle]::Bold) }
function UiLabel($form, $text, $x, $y, $w, $h) { $l = New-Object System.Windows.Forms.Label; $l.Text = $text; $l.SetBounds($x, $y, $w, $h); $form.Controls.Add($l); return $l }
function UiButton($form, $text, $x, $y, $w) { $b = New-Object System.Windows.Forms.Button; $b.Text = $text; $b.SetBounds($x, $y, $w, 34); $form.Controls.Add($b); return $b }
# 기다리는 동안에도 창이 멈추지 않게 메시지를 처리하며 쉼
function GuiPump($ms) { $end = [DateTime]::Now.AddMilliseconds($ms); while ([DateTime]::Now -lt $end) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 40 } }
function ShowSettings($seatDefault, $admin) {
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'PC방 실전 게임 테스트'; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.Font = $uiFont; $f.TopMost = $true
  $f.ClientSize = New-Object System.Drawing.Size(440, 384)
  $h = UiLabel $f 'PC방 실전 게임 테스트' 18 14 400 30; $h.Font = $uiBig
  [void](UiLabel $f '게임을 하는 동안 FPS·끊김·CPU/그래픽 사용률·온도·핑을 1초마다 기록해요.' 18 50 410 40)
  $g = New-Object System.Windows.Forms.GroupBox; $g.Text = '측정 시간'; $g.SetBounds(18, 94, 404, 96); $f.Controls.Add($g)
  $r1 = New-Object System.Windows.Forms.RadioButton; $r1.Text = '1분'; $r1.SetBounds(12, 24, 62, 26); $g.Controls.Add($r1)
  $r2 = New-Object System.Windows.Forms.RadioButton; $r2.Text = '2분 (권장)'; $r2.SetBounds(78, 24, 118, 26); $r2.Checked = $true; $g.Controls.Add($r2)
  $r3 = New-Object System.Windows.Forms.RadioButton; $r3.Text = '5분'; $r3.SetBounds(200, 24, 62, 26); $g.Controls.Add($r3)
  $r4 = New-Object System.Windows.Forms.RadioButton; $r4.Text = '멈출 때까지'; $r4.SetBounds(266, 24, 132, 26); $g.Controls.Add($r4)
  $rh = New-Object System.Windows.Forms.Label; $rh.Text = '멈출 때까지: 게임을 다 하고 진행 창의 [측정 끝내기]를 누르면 그때까지 기록으로 결과가 나와요(최대 60분).'
  $rh.SetBounds(12, 54, 384, 36); $rh.ForeColor = [System.Drawing.Color]::DimGray; $g.Controls.Add($rh)
  [void](UiLabel $f '좌석 번호' 18 206 110 24)
  $tb = New-Object System.Windows.Forms.TextBox; $tb.SetBounds(140, 203, 120, 26); $tb.Text = [string]$seatDefault; $f.Controls.Add($tb)
  [void](UiLabel $f '시작 전 대기(초)' 18 242 120 24)
  $nd = New-Object System.Windows.Forms.NumericUpDown; $nd.SetBounds(140, 239, 80, 26); $nd.Minimum = 5; $nd.Maximum = 120; $nd.Value = 20; $f.Controls.Add($nd)
  $ad = UiLabel $f '' 18 278 404 40
  if ($admin) { $ad.Text = '✔ FPS까지 잴 수 있어요(관리자 권한).'; $ad.ForeColor = [System.Drawing.Color]::SeaGreen }
  else { $ad.Text = '⚠ 관리자 권한이 아니어서 FPS는 못 재요(사용률·온도·핑만 기록).'; $ad.ForeColor = [System.Drawing.Color]::DarkOrange }
  $ok = UiButton $f '시작' 232 330 92; $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $f.AcceptButton = $ok
  $no = UiButton $f '취소' 330 330 92; $no.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $f.CancelButton = $no
  $res = $f.ShowDialog()
  if ($res -ne [System.Windows.Forms.DialogResult]::OK) { $f.Dispose(); return $null }
  $sec = 120; if ($r1.Checked) { $sec = 60 } elseif ($r3.Checked) { $sec = 300 }
  $o = @{ seconds = $sec; until = [bool]$r4.Checked; seat = $tb.Text.Trim(); delay = [int]$nd.Value }
  $f.Dispose(); return $o
}
$script:pf = $null; $script:abort = $false; $script:finish = $false; $script:finishWhy = $null; $script:pfAllowClose = $false; $script:pCancel = $null; $script:pPhase = $null; $script:pBar = $null; $script:pLive = $null; $script:pHint = $null; $script:stage = 'prep'
# [취소]·창 닫기: 측정 전에는 바로 취소, 측정 중에는 물어보고 멈춤(기록은 버림), 결과 정리 중에는 무시.
# 멈출 때까지 측정 중에는 [측정 끝내기]로 지금까지 기록의 결과를 냄(창 닫기는 한 번 물어봄). 최소 시간 전이면 그만둘지(기록은 버림) 물어봄
function AskStop($close) {
  if ($script:abort -or $script:finish -or $script:stage -eq 'post') { return }
  if ($script:stage -ne 'measure') { $script:abort = $true; return }
  $mb = [System.Windows.Forms.MessageBox]; $yn = [System.Windows.Forms.MessageBoxButtons]::YesNo; $qi = [System.Windows.Forms.MessageBoxIcon]::Question; $yes = [System.Windows.Forms.DialogResult]::Yes
  if ($script:untilStop) {
    $el = 0; try { $el = [int][math]::Floor($script:swAll.Elapsed.TotalSeconds) } catch {}
    if ($el -lt $script:minS) {
      if ($mb::Show($script:pf, (('아직 {0}초예요. {1}초 이상 재야 결과가 나와요.' -f $el, $script:minS) + "`r`n" + '측정을 그만둘까요? 지금까지 기록은 저장되지 않아요.'), 'PC방 실전 게임 테스트', $yn, $qi, [System.Windows.Forms.MessageBoxDefaultButton]::Button2) -eq $yes) { $script:abort = $true }
      return
    }
    if ($close -and $mb::Show($script:pf, '측정을 끝내고 지금까지 기록으로 결과를 볼까요?', 'PC방 실전 게임 테스트', $yn, $qi) -ne $yes) { return }
    $script:finish = $true; $script:finishWhy = 'user'; return
  }
  $a = $mb::Show($script:pf, '측정을 멈출까요? 지금까지 기록은 저장되지 않아요.', 'PC방 실전 게임 테스트', $yn, $qi, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
  if ($a -eq $yes) { $script:abort = $true }
}
function ShowProgress {
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'PC방 실전 게임 테스트 - 측정 중'; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.Font = $uiFont
  $f.ClientSize = New-Object System.Drawing.Size(460, 190)
  $script:pPhase = UiLabel $f '준비 중...' 18 14 430 32; $script:pPhase.Font = $uiBig
  $script:pBar = New-Object System.Windows.Forms.ProgressBar; $script:pBar.SetBounds(18, 56, 424, 22); $script:pBar.Minimum = 0; $script:pBar.Maximum = 100; $f.Controls.Add($script:pBar)
  $script:pLive = UiLabel $f '' 18 90 430 52
  $script:pHint = UiLabel $f '이 창은 그대로 두고 게임을 하세요. 시작·끝날 때 "삑" 소리가 나요.' 18 150 430 30
  $f.ClientSize = New-Object System.Drawing.Size(460, 232)
  $script:pCancel = UiButton $f '취소' 350 186 92
  $script:pCancel.Add_Click({ AskStop $false })
  $f.Add_FormClosing({ param($s, $e) if (-not $script:pfAllowClose) { $e.Cancel = $true; AskStop $true } })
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
  $b2.Add_Click({ if ($filePath -and (Test-Path -LiteralPath $filePath)) { $f.TopMost = $false; Start-Process explorer.exe ('/select,"{0}"' -f $filePath) } else { $msg.Text = '결과 파일이 없어요.' } }.GetNewClosure())
  $web = Join-Path $base 'index.html'
  $b3 = UiButton $f '웹 앱 열기' 290 492 110; $b3.Anchor = 'Bottom, Left'
  # 결과 창은 게임 위에 뜨도록 맨 위에 두지만, 버튼으로 연 탐색기·브라우저가 그 뒤에 깔리지 않게 그때는 내림.
  # 관리자 권한으로 실행 중이라 브라우저를 직접 띄우면 브라우저까지 관리자 권한이 됨 → 일반 권한으로 도는 탐색기에 열어 달라고 맡김
  $b3.Add_Click({ if (Test-Path -LiteralPath $web) { $f.TopMost = $false; Start-Process explorer.exe ('"{0}"' -f $web) } else { $msg.Text = '이 폴더에 index.html(웹 앱)이 없어요.' } }.GetNewClosure())
  $b4 = UiButton $f '닫기' 482 492 100; $b4.Anchor = 'Bottom, Right'; $b4.DialogResult = [System.Windows.Forms.DialogResult]::OK; $f.AcceptButton = $b4
  [void]$f.ShowDialog(); $f.Dispose()
}
function R1($v) { if ($null -eq $v) { return $null } return [math]::Round([double]$v, 1) }
# 경과 시간 3:25, 측정 시간 12분 34초
function Mmss($s) { $s = [int]$s; return ('{0}:{1:00}' -f [int][math]::Floor($s / 60), ($s % 60)) }
function DurTxt($s) { $s = [int]$s; if ($s -lt 60) { return ('{0}초' -f $s) }; $m = [int][math]::Floor($s / 60); $r = $s % 60; if ($r) { return ('{0}분 {1}초' -f $m, $r) }; return ('{0}분' -f $m) }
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
# 멈출 때까지: 측정 시간 자리에 최대(60분)를 넣어 두고 측정하다가, 끝낸 순간까지 잰 시간으로 바꿈(최소 20초)
$untilStop = [bool]$UntilStop; $untilMax = 3600; $minS = 20
if ($Seconds -le 0 -and -not $untilStop) {
  $set = $null
  if ($gui) { try { $set = ShowSettings $seatVal $isAdmin; if ($null -eq $set) { Say '취소했어요.'; exit 0 } } catch { $gui = $false; NeedConsole; $set = $null } }
  if ($set) {
    $Seconds = $set.seconds; $untilStop = [bool]$set.until; if ($Delay -lt 0) { $Delay = $set.delay }
    if ($set.seat) { if ($set.seat -match '^\d{1,9}$') { $seatVal = [int]$set.seat } else { $seatVal = $set.seat } }
  } else {
    Say '측정 시간을 고르세요:  1) 1분   2) 2분 (권장)   3) 5분   4) 멈출 때까지(이 창에서 Enter를 누르면 끝, 최대 60분)'
    $ans = Read-Host '번호'
    if ($ans -eq '1') { $Seconds = 60 } elseif ($ans -eq '3') { $Seconds = 300 } elseif ($ans -eq '4') { $untilStop = $true } else { $Seconds = 120 }
  }
}
if ($untilStop) { $Seconds = $untilMax }
if ($Seconds -lt 20) { $Seconds = 20 }
if ($Seconds -gt 900 -and -not $untilStop) { $Seconds = 900 }
if ($Delay -lt 0) { $Delay = 20 }
# 진단 기록 사본: 공유 폴더(-Share·pc-check.config)가 있으면 10초마다 거기에도 이어 씀(PC 가 통째로 멈춰 다시 켜야 해도 남게 - 노하드·복원 PC 는 다시 켜면
#  임시 폴더가 지워짐). 따로 돌려서 공유 폴더가 느리거나 끊겨도 측정·창이 멈추지 않음. 끝날 때(LogEnd) 마지막까지 한 번 더 쓰고 멈춤(최대 3초 기다림)
$script:logCp = $null; $script:logShare = $null
function LogCopyStart {
  if (-not $Share -or -not $script:logW -or -not $script:logPath) { return }
  try {
    $tg = $(if ($null -ne $seatVal) { 'seat-' + $seatVal } else { $computer }); $tg = ([string]$tg) -replace '[\\/:*?"<>|\s]', '_'
    $script:logShare = Join-Path $Share ('game-{0}-{1}-log.txt' -f $tg, [DateTime]::Now.ToString('yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture))
    $cst = [hashtable]::Synchronized(@{ stop = $false; ok = $false; done = $false; err = $null })
    $cps = [powershell]::Create()
    [void]$cps.AddScript({
      param($src, $dst, $st)
      $pos = 0L; $buf = New-Object byte[] 65536
      while ($true) {
        $last = $st.stop
        try {
          $fi = New-Object System.IO.FileStream($src, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
          try {
            $len = $fi.Length
            if ($len -gt $pos -or -not $st.ok) {
              $dir = [System.IO.Path]::GetDirectoryName($dst); if (-not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
              $fo = New-Object System.IO.FileStream($dst, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
              try {
                # 사본이 바뀌었으면(길이가 다름) 처음부터 다시
                if ($fo.Length -ne $pos) { $pos = 0L; $fo.SetLength(0) }
                $fo.Position = $pos; $fi.Position = $pos
                while ($pos -lt $len) { $nr = $fi.Read($buf, 0, [int][math]::Min($buf.Length, $len - $pos)); if ($nr -le 0) { break }; $fo.Write($buf, 0, $nr); $pos += $nr }
                $fo.Flush()
              } finally { $fo.Dispose() }
            }
            $st.ok = $true
          } finally { $fi.Dispose() }
        } catch { $st.ok = $false; $st.err = [string]$_.Exception.Message }
        if ($last) { break }
        for ($i = 0; $i -lt 100 -and -not $st.stop; $i++) { Start-Sleep -Milliseconds 100 }
      }
      $st.done = $true
    }.ToString()).AddArgument($script:logPath).AddArgument($script:logShare).AddArgument($cst)
    $script:logCp = @{ ps = $cps; h = $cps.BeginInvoke(); st = $cst }
  } catch { $script:logCp = $null }
}
Log ('측정 설정: {0} · 시작 전 대기 {1}초 · 좌석 {2} · 관리자 {3} · 창 화면 {4}' -f $(if ($untilStop) { '멈출 때까지(최대 60분)' } else { '{0}초' -f $Seconds }), $Delay, (LogV $seatVal), $isAdmin, $gui)
LogCopyStart

# ---------- 진행 창 ----------
# 설정 창을 닫자마자 띄움: 측정 도구를 내려받는 동안(인터넷이 느리면 1~2분) 아무 창도 없으면 다시 실행하게 됨
if ($gui) { try { ShowProgress; SetProgress '준비 중...' 0 'FPS 측정 도구·그래픽카드 정보를 확인하고 있어요.' } catch { $gui = $false; NeedConsole } }
# 기다리는 동안에도 창이 멈추지 않게(콘솔 모드는 그냥 쉼)
function Pump($ms) { if ($gui) { GuiPump $ms } else { Start-Sleep -Milliseconds $ms } }
# 측정 전에 [취소]를 눌렀으면 끝냄
function Bail { if ($script:abort) { $script:pfAllowClose = $true; try { if ($script:pf) { $script:pf.Close(); $script:pf.Dispose() } } catch {}; Say '취소했어요.'; LogEnd '취소'; exit 0 } }
# 창 없이 프로그램을 실행하고 출력을 받음(기다리는 동안에도 창이 멈추지 않고, 정해진 시간이 지나면 끔)
function RunQuiet($exe, $argStr, $ms) {
  $o = @{ code = $null; out = ''; err = '' }
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo($exe, $argStr)
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $to = $p.StandardOutput.ReadToEndAsync(); $te = $p.StandardError.ReadToEndAsync()
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $p.HasExited -and $sw.ElapsedMilliseconds -lt $ms) { Pump 30 }
    if (-not $p.HasExited) { try { $p.Kill() } catch {}; return $o }
    $o.code = $p.ExitCode
    if ($to.Wait(2000)) { $o.out = [string]$to.Result }
    if ($te.Wait(2000)) { $o.err = [string]$te.Result }
  } catch {}
  return $o
}

# ---------- PresentMon 결과 계산(C#) ----------
# 프레임이 수십만 줄이라 PowerShell 5.1 로 한 줄씩 읽으면 수십 초 걸리고 창이 멈춤 → C# 으로 읽고 계산(아래 PowerShell 방식과 같은 계산).
# 컴파일이 안 되는 PC(보안 정책 등)는 PowerShell 방식으로 대신 계산(PCB_PM_PS=1 이면 일부러 PowerShell 방식: 검사용)
# PcbJob: 이 프로그램이 띄운 측정 도구(PresentMon·nvidia-smi)를, 이 프로그램이 어떻게 끝나든(작업 관리자로 강제 종료해도) 같이 끄도록 묶음
$pmSrc = @'
#pragma warning disable 0169, 0414, 0649
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
public class PcbPmAgg {
  public double gb; public int gbn; public double cb; public int cbn;
  public Dictionary<string, int> modes = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
  public int sync, syncN, tear, tearN, drop, dispN;
  public List<double> lat = new List<double>(); public double ae; public int aen;
}
public class PcbPmEntry {
  public List<double> ft = new List<double>(); public List<double> ts = new List<double>(); public int gapN, nw;
  // 프레임마다 그래픽·CPU 작업 시간(ms, 없으면 NaN - ft 와 같은 순서): 남긴 프레임만으로 작업 비율을 낼 때 씀
  public List<double> gbv = new List<double>(), cbv = new List<double>();
  public PcbPmAgg a = new PcbPmAgg(), w = new PcbPmAgg();
}
public class PcbPmStats {
  public int n, w1, w01, stut, smooth, rough, frz, band, hid; public bool abs, useT;
  public double tot, med, p99, max, s1, s01, stutMs, lowMs, frzMax, gapMs, shift;
  public int gbN, cbN; public double gbS, cbS;
  public int[] fpsTl = new int[0]; public double[] ftMaxTl = new double[0]; public double[] ftMaxAt = new double[0];
}
public static class PcbPm {
  public static bool TsAbs;
  static int Col(Dictionary<string, int> ix, params string[] names) { foreach (string nm in names) { int v; if (ix.TryGetValue(nm, out v)) return v; } return -1; }
  static bool Num(string[] f, int i, out double v) { v = 0; return i >= 0 && f.Length > i && double.TryParse(f[i], NumberStyles.Float, CultureInfo.InvariantCulture, out v); }
  static void Acc(PcbPmAgg x, string[] f, int[] c) {
    double g;
    if (Num(f, c[0], out g)) { x.gb += g; x.gbn++; }
    if (Num(f, c[1], out g)) { x.cb += g; x.cbn++; }
    if (c[2] >= 0 && f.Length > c[2]) { string m = f[c[2]]; if (m.Length > 0 && !string.Equals(m, "NA", StringComparison.OrdinalIgnoreCase)) { int k; x.modes.TryGetValue(m, out k); x.modes[m] = k + 1; } }
    if (c[3] >= 0 && f.Length > c[3]) { int si; if (int.TryParse(f[c[3]], out si)) { x.syncN++; if (si > 0) x.sync++; } }
    if (c[4] >= 0 && f.Length > c[4]) { if (f[c[4]] == "1") { x.tear++; x.tearN++; } else if (f[c[4]] == "0") x.tearN++; }
    if (c[5] >= 0 && f.Length > c[5]) { x.dispN++; if (f[c[5]] == "1") x.drop++; }
    else if (c[6] >= 0 && f.Length > c[6]) { x.dispN++; double dv; if (f[c[6]].Length == 0 || string.Equals(f[c[6]], "NA", StringComparison.OrdinalIgnoreCase) || (Num(f, c[6], out dv) && dv <= 0)) x.drop++; }
    if (c[7] >= 0 && f.Length > c[7] && x.lat.Count < 50000) { if (Num(f, c[7], out g) && g > 0 && g < 1000) x.lat.Add(g); }
    if (Num(f, c[8], out g)) { x.ae += Math.Abs(g); x.aen++; }
  }
  // qpc0·qpcFreq: 측정 시작 순간의 QPC 값과 초당 QPC 수. 시각 열이 QPC 면 프레임마다 측정 시작부터 몇 초인지 계산
  public static Dictionary<string, PcbPmEntry> Read(string path, long qpc0, double qpcFreq, int seconds) {
    TsAbs = false;
    Dictionary<string, PcbPmEntry> by = new Dictionary<string, PcbPmEntry>(StringComparer.OrdinalIgnoreCase);
    using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
    using (StreamReader sr = new StreamReader(fs, Encoding.UTF8, true)) {
      string h = sr.ReadLine(); if (h == null) return by;
      string[] hdr = h.TrimStart('﻿').Split(','); Dictionary<string, int> ix = new Dictionary<string, int>();
      for (int k = 0; k < hdr.Length; k++) ix[hdr[k].Trim().ToLowerInvariant()] = k;
      int iApp = Col(ix, "application"), iPid = Col(ix, "processid"), iSc = Col(ix, "swapchainaddress");
      int iFt = Col(ix, "msbetweenpresents", "frametime", "msbetweenappstart", "msbetweendisplaychange");
      int iCb = Col(ix, "cpubusy"), iCw = Col(ix, "cpuwait");
      int[] c = new int[] { Col(ix, "msgpubusy", "gpubusy", "msgpuactive"), Col(ix, "mscpubusy", "cpubusy"), Col(ix, "presentmode"), Col(ix, "syncinterval"), Col(ix, "allowstearing"), Col(ix, "dropped"),
        Col(ix, "displayedtime", "msbetweendisplaychange"), Col(ix, "msallinputtophotonlatency", "allinputtophotonlatency", "msclicktophotonlatency", "clicktophotonlatency"), Col(ix, "msanimationerror", "animationerror") };
      // QPC 시각 열: 2.4+ TimeInQPC, 1.6~1.10(-qpc_time) QPCTime, 2.0~2.3 CPUStartQPC
      int iQ = Col(ix, "timeinqpc", "qpctime", "cpustartqpc"), iS = Col(ix, "timeinseconds", "cpustarttimeinseconds", "cpustarttime"), iMs = Col(ix, "timeinms", "cpustarttimeinms");
      TsAbs = iQ >= 0 && qpcFreq > 0;
      // 2.0~2.3 의 CPUStart… 시각은 그 프레임을 시작한 때(프레임 시간 = 다음 프레임 시작까지) → 프레임 시간을 더해 끝난 때로(1.x·2.4+ 시각과 같은 뜻)
      bool tStart = iQ >= 0 ? !(ix.ContainsKey("timeinqpc") || ix.ContainsKey("qpctime")) : iS >= 0 ? !ix.ContainsKey("timeinseconds") : iMs >= 0 && !ix.ContainsKey("timeinms");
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
        double t = double.NaN; long q;
        if (iQ >= 0) { if (f.Length > iQ && long.TryParse(f[iQ], NumberStyles.Integer, CultureInfo.InvariantCulture, out q)) t = (q - qpc0) / qpcFreq; }
        else if (iS >= 0) { if (Num(f, iS, out g)) t = g; }
        else if (iMs >= 0) { if (Num(f, iMs, out g)) t = g * 0.001; }
        if (tStart && !double.IsNaN(t)) t += ft * 0.001;
        e.ft.Add(ft); e.ts.Add(t);
        double gv, cv; e.gbv.Add(Num(f, c[0], out gv) ? gv : double.NaN); e.cbv.Add(Num(f, c[1], out cv) ? cv : double.NaN);
        bool inW = TsAbs && t >= 0 && t < seconds;
        if (inW) e.nw++;
        if (ft > 5000) { e.gapN++; continue; }
        Acc(e.a, f, c); if (inW) Acc(e.w, f, c);
      }
    }
    return by;
  }
  static PcbPmStats Core(List<double> F, List<double> T, List<bool> R, int nb) {
    PcbPmStats s = new PcbPmStats();
    List<double> lst = new List<double>(F.Count);
    foreach (double x in F) { if (x <= 5000) lst.Add(x); if (x >= 1000) { s.frz++; if (x > s.frzMax) s.frzMax = x; if (x > 5000) s.gapMs += x; } }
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
    double lo = s.med * 0.97, hi = s.med * 1.03; foreach (double x in arr) if (x >= lo && x <= hi) s.band++;
    if (T == null) {
      List<int> tl = new List<int>(); List<double> tm = new List<double>(), ta = new List<double>();
      double acc = 0, mxf = 0, mxa = 0; int bucket = 0, cnt = 0;
      foreach (double x in F) { acc += x; while (acc >= 1000.0 * (bucket + 1)) { tl.Add(cnt); tm.Add(mxf); ta.Add(mxa); bucket++; cnt = 0; mxf = 0; mxa = 0; } cnt++; if (x > mxf) { mxf = x; mxa = acc / 1000; } }
      s.fpsTl = tl.ToArray(); s.ftMaxTl = tm.ToArray(); s.ftMaxAt = ta.ToArray();
    } else {
      int[] cn = new int[nb]; double[] mx = new double[nb], at = new double[nb];
      for (int k = 0; k < F.Count; k++) { int b = (int)Math.Floor(T[k]); if (b < 0 || b >= nb) continue; if (R[k]) cn[b]++; if (F[k] > mx[b]) { mx[b] = F[k]; at[b] = T[k]; } }
      s.fpsTl = cn; s.ftMaxTl = mx; s.ftMaxAt = at;
    }
    return s;
  }
  // all: 프레임 시간(ms), ts: 프레임 시각(초), tsAbs: ts 가 측정 시작 기준인지, seconds: 측정 시간, pre: 측정 시작 전후로 있을 수 있는 시간(이보다 먼 시각이 많으면 시계가 다른 것),
  // rel0: ts 가 PresentMon 시작부터 초(옛 PresentMon)일 때 측정 시작이 그 시계로 몇 초인지(모르면 NaN)
  public static PcbPmStats Stats(double[] all, double[] ts, bool tsAbs, int seconds, double pre, double rel0) { return StatsEx(all, ts, tsAbs, seconds, pre, rel0, null, null, null, null); }
  // 게임 창을 내려 둔(Alt+Tab) 때를 뺀 통계: awLo~awHi 구간(측정 시작 기준 초, 0.1초 칸으로 표시)에 끝난 프레임과 exAt(Alt+Tab 멈춤 프레임이 끝난 시각)의 프레임을 뺌.
  //  keepAt(게임 멈춤으로 본 프레임이 끝난 시각)은 그 구간에 있어도 남김. 시각 비교는 마이크로초로 반올림해서(PowerShell 계산과 같게).
  //  시각을 못 쓰면(useT 거짓) 뺄 수 없어 전체 프레임 그대로
  static long Us(double t) { return (long)Math.Round(t * 1e6); }
  static bool Drop(double t, bool[] cut, Dictionary<long, bool> exH, Dictionary<long, bool> kpH) {
    long u = Us(t);
    if (exH.ContainsKey(u)) return true;
    if (cut == null || kpH.ContainsKey(u)) return false;
    int c = (int)Math.Floor(t * 10); return c >= 0 && c < cut.Length && cut[c];
  }
  public static PcbPmStats StatsEx(double[] all, double[] ts, bool tsAbs, int seconds, double pre, double rel0, double[] awLo, double[] awHi, double[] exAt, double[] keepAt) { return StatsEx(all, ts, tsAbs, seconds, pre, rel0, awLo, awHi, exAt, keepAt, null, null); }
  // gb·cb: 프레임마다 그래픽·CPU 작업 시간(ms, 없으면 NaN - all 과 길이가 같을 때만 씀). 남긴 실제 프레임(5초 이하)의 합·개수를 gbS·gbN·cbS·cbN 에
  //  (프레임 시간 중 작업 비율 = 작업 시간 평균 ÷ 프레임 시간 평균을 FPS 와 같은 프레임으로)
  static void Bsy(double[] v, int k, ref double sum, ref int cnt) { if (v != null && !double.IsNaN(v[k])) { sum += v[k]; cnt++; } }
  public static PcbPmStats StatsEx(double[] all, double[] ts, bool tsAbs, int seconds, double pre, double rel0, double[] awLo, double[] awHi, double[] exAt, double[] keepAt, double[] gb, double[] cb) {
    int N = all.Length; bool rel = !tsAbs;
    if (gb != null && gb.Length != N) gb = null;
    if (cb != null && cb.Length != N) cb = null;
    double gbS = 0, cbS = 0; int gbN = 0, cbN = 0;
    bool useT = ts != null && ts.Length == N && N > 0 && seconds > 0;
    if (useT) foreach (double t in ts) if (double.IsNaN(t) || double.IsInfinity(t)) { useT = false; break; }
    if (useT && tsAbs) { int inb = 0; foreach (double t in ts) if (t >= -pre && t <= seconds + pre) inb++; if (inb < N * 0.9) tsAbs = false; }
    if (!useT) {
      for (int k = 0; k < N; k++) if (all[k] <= 5000) { Bsy(gb, k, ref gbS, ref gbN); Bsy(cb, k, ref cbS, ref cbN); }
      PcbPmStats s0 = Core(new List<double>(all), null, null, 0);
      s0.gbS = gbS; s0.gbN = gbN; s0.cbS = cbS; s0.cbN = cbN;
      return s0;
    }
    // 측정 시작과 비교할 수 없는 시계면 마지막 프레임을 측정 끝으로. PresentMon 시작부터의 시각이고 측정 시작이 그 시계로 몇 초인지 알면 그걸로
    //  (멈출 때까지는 측정을 끝내고 몇 초 뒤에 PresentMon 을 끄고 게임에서 나온 마지막 몇 초도 빼서, 마지막 프레임 기준이면 몇 초씩 어긋남)
    double shift = 0;
    if (!tsAbs) {
      shift = ts[N - 1] - seconds + 1e-6;
      if (rel && !double.IsNaN(rel0)) { int inb = 0; foreach (double t in ts) if (t - rel0 >= -pre && t - rel0 <= seconds + pre) inb++; if (inb >= N * 0.9) shift = rel0; }
    }
    Dictionary<long, bool> exH = new Dictionary<long, bool>(), kpH = new Dictionary<long, bool>(); bool[] cut = null;
    if (exAt != null) foreach (double x in exAt) exH[Us(x)] = true;
    if (keepAt != null) foreach (double x in keepAt) kpH[Us(x)] = true;
    if (awLo != null && awHi != null && awLo.Length > 0) {
      cut = new bool[seconds * 10 + 1];
      for (int i = 0; i < awLo.Length && i < awHi.Length; i++) {
        if (double.IsNaN(awLo[i]) || double.IsNaN(awHi[i])) continue;
        int c0 = (int)Math.Max(0, Math.Floor(awLo[i] * 10)), c1 = (int)Math.Min(seconds * 10, Math.Floor(awHi[i] * 10));
        for (int c = c0; c <= c1; c++) cut[c] = true;
      }
    }
    bool chk = cut != null || exH.Count > 0;
    List<double> F = new List<double>(N), T = new List<double>(N); List<bool> R = new List<bool>(N); int hid = 0;
    for (int k = 0; k < N; k++) {
      double tk = ts[k] - shift;
      if (k > 0) {
        double gap = (ts[k] - ts[k - 1]) * 1000 - all[k];
        if (gap >= 1000) { double th = tk - all[k] / 1000; if (th >= 0 && th < seconds && !(chk && Drop(th, cut, exH, kpH))) { F.Add(gap); T.Add(th); R.Add(false); hid++; } }
      }
      if (tk >= 0 && tk < seconds && !(chk && Drop(tk, cut, exH, kpH))) { F.Add(all[k]); T.Add(tk); R.Add(true); if (all[k] <= 5000) { Bsy(gb, k, ref gbS, ref gbN); Bsy(cb, k, ref cbS, ref cbN); } }
    }
    PcbPmStats s = Core(F, T, R, seconds);
    s.hid = hid; s.abs = tsAbs; s.shift = shift; s.useT = true;
    s.gbS = gbS; s.gbN = gbN; s.cbS = cbS; s.cbN = cbN;
    return s;
  }
}
public static class PcbJob {
  [StructLayout(LayoutKind.Sequential)] struct Basic { public long a, b; public uint flags; public UIntPtr c, d; public uint e; public UIntPtr f; public uint g, h; }
  [StructLayout(LayoutKind.Sequential)] struct Io { public ulong a, b, c, d, e, f; }
  [StructLayout(LayoutKind.Sequential)] struct Ext { public Basic basic; public Io io; public UIntPtr a, b, c, d; }
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr attr, string name);
  [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int cls, ref Ext info, uint len);
  [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr proc);
  static IntPtr job = IntPtr.Zero;
  public static bool Add(IntPtr proc) {
    try {
      if (job == IntPtr.Zero) {
        IntPtr j = CreateJobObject(IntPtr.Zero, null); if (j == IntPtr.Zero) return false;
        Ext x = new Ext(); x.basic.flags = 0x2000;
        if (!SetInformationJobObject(j, 9, ref x, (uint)Marshal.SizeOf(typeof(Ext)))) return false;
        job = j;
      }
      return AssignProcessToJobObject(job, proc);
    } catch { return false; }
  }
}
'@
$csOk = $false
# -IgnoreWarnings: PowerShell 5.1 은 경고도 오류로 봐서, PC 설정(LIB 환경 변수 등) 때문에 나는 경고 하나로 컴파일이 실패할 수 있음
try { if (-not ('PcbPm' -as [type])) { Add-Type -TypeDefinition $pmSrc -IgnoreWarnings -ErrorAction Stop }; $csOk = $true } catch { $csOk = $false }
$pmFast = $csOk -and -not $env:PCB_PM_PS
function Bind($p) { if ($csOk -and $p) { try { [void][PcbJob]::Add($p.Handle) } catch {} } }

# ---------- 게임 중 화면 모드(해상도·주사율) ----------
# 전체 화면 게임은 자기 해상도·주사율로 화면 모드를 바꿈(바탕 화면은 144Hz인데 게임은 60Hz 등) → 측정 중에 실제 화면 모드를 읽음.
# 측정 중에는 지금 모드만 읽고(가벼움), 모니터가 지원하는 모드 목록(그래픽 드라이버 조회)은 측정이 끝난 뒤 읽음
# 형식 이름은 pc-check.ps1 의 PcbDisp 와 다르게(한 PowerShell 창에서 두 프로그램을 차례로 돌려도 서로 안 깨지게)
$dispSrc = @'
using System;
using System.Runtime.InteropServices;
public static class PcbDispGt {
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
  [StructLayout(LayoutKind.Sequential)]
  public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct MONITORINFOEX {
    public int cbSize; public RECT rcMonitor; public RECT rcWork; public int dwFlags;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string szDevice;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
  [DllImport("user32.dll")]
  static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")]
  static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint dwFlags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFOEX lpmi);
  // 주 모니터의 장치 이름(바탕 화면에 붙어 있고 미러링 장치가 아닌 주 디스플레이)
  public static string Primary() {
    for (uint i = 0; i < 16; i++) {
      DISPLAY_DEVICE a = new DISPLAY_DEVICE(); a.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
      if (!EnumDisplayDevices(null, i, ref a, 0)) break;
      if ((a.StateFlags & 1) != 0 && (a.StateFlags & 8) == 0 && (a.StateFlags & 4) != 0) return a.DeviceName ?? "";
    }
    return "";
  }
  // 맨 앞 창(게임)이 떠 있는 모니터의 장치 이름(듀얼 모니터면 주 모니터가 아닐 수 있음), 모르면 ""
  public static string Fg() {
    IntPtr w = GetForegroundWindow(); if (w == IntPtr.Zero) return "";
    IntPtr m = MonitorFromWindow(w, 2); if (m == IntPtr.Zero) return "";
    MONITORINFOEX mi = new MONITORINFOEX(); mi.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
    if (!GetMonitorInfo(m, ref mi)) return "";
    return mi.szDevice ?? "";
  }
  static string Mode(string dev, int n) {
    DEVMODE c = new DEVMODE(); c.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    if (!EnumDisplaySettings(dev, n, ref c)) return "";
    return c.dmPelsWidth.ToString() + "|" + c.dmPelsHeight.ToString() + "|" + c.dmDisplayFrequency.ToString();
  }
  // 지금 화면 모드(전체 화면 게임이 바꾼 모드 포함): 가로|세로|주사율
  public static string Cur(string dev) { return Mode(dev, -1); }
  // 바탕 화면 모드(윈도우 디스플레이 설정에 저장된 값 - 전체 화면 게임이 잠깐 바꾼 모드가 아님)
  public static string Reg(string dev) { return Mode(dev, -2); }
  // 그 해상도에서 되는 최고 주사율|어느 해상도에서든 최고 주사율
  public static string MaxAt(string dev, int w, int h) {
    int maxRes = 0, maxAny = 0;
    for (int m = 0; m < 5000; m++) {
      DEVMODE d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
      if (!EnumDisplaySettings(dev, m, ref d)) break;
      int f = d.dmDisplayFrequency;
      if (f <= 1 || f > 1000) continue;
      if (f > maxAny) maxAny = f;
      if (d.dmPelsWidth == w && d.dmPelsHeight == h && f > maxRes) maxRes = f;
    }
    return maxRes.ToString() + "|" + maxAny.ToString();
  }
}
'@
$dispDev = $null
try { if (-not ('PcbDispGt' -as [type])) { Add-Type -TypeDefinition $dispSrc -IgnoreWarnings -ErrorAction Stop }; $dispDev = [string][PcbDispGt]::Primary(); if (-not $dispDev) { $dispDev = $null } } catch { $dispDev = $null }
function DispParse($s) { $f = ([string]$s) -split '\|'; if ($f.Count -ge 3 -and [int]$f[0] -gt 0 -and [int]$f[2] -gt 1 -and [int]$f[2] -le 1000) { return @{ w = [int]$f[0]; h = [int]$f[1]; hz = [int]$f[2] } }; return $null }
# 지금 화면 모드 @{ w; h; hz; dev } - 맨 앞 창(게임)이 있는 모니터(모르면 주 모니터), 못 읽으면 $null
function DispCur {
  if (-not $dispDev) { return $null }
  # 맨 앞 창의 모니터를 못 찾거나 그 모니터의 모드를 못 읽으면 주 모니터로
  $d = $null; try { $d = [string][PcbDispGt]::Fg() } catch { $d = $null }
  $devs = @($dispDev); if ($d -and $d -ne $dispDev) { $devs = @($d, $dispDev) }
  foreach ($x in $devs) { try { $m = DispParse ([PcbDispGt]::Cur($x)); if ($m) { $m.dev = $x; return $m } } catch {} }
  return $null
}
# 바탕 화면 모드(디스플레이 설정에 저장된 값) @{ w; h; hz }, 못 읽으면 $null
function DispReg($dev) {
  if (-not $dev) { $dev = $dispDev }; if (-not $dev) { return $null }
  try { return (DispParse ([PcbDispGt]::Reg($dev))) } catch {}
  return $null
}
# 그 해상도에서 되는 최고 주사율(res)·어느 해상도에서든 최고 주사율(any), 못 읽으면 $null
function DispMax($w, $h, $dev) {
  if (-not $dev) { $dev = $dispDev }; if (-not $dev) { return $null }
  try { $f = ([string][PcbDispGt]::MaxAt($dev, [int]$w, [int]$h)) -split '\|'; if ($f.Count -ge 2) { return @{ res = [int]$f[0]; any = [int]$f[1] } } } catch {}
  return $null
}
# 측정 전(아직 바탕 화면일 때) 화면 모드: 저장된 바탕 화면 모드를 못 읽으면 대신 씀
$dispStart = DispCur

# ---------- 맨 앞 창 감시 ----------
# 1초마다의 기록 사이에 잠깐 다른 창이 앞에 온 것(알림·팝업 창이 포커스를 뺏음, 짧은 Alt+Tab)까지 잡으려고, 측정하는 동안 따로 도는 스레드가
#  0.05초마다 맨 앞 창의 프로세스를 보고 바뀐 순간만 남김(Stopwatch 시각·프로세스 번호·이름 - 이름은 프로세스마다 처음 볼 때 한 번, 4000번까지.
#  넘치면 그 순간 감시를 끝냄(Full) - 못 남긴 채 돌면 마지막 구간이 측정 끝까지 이어진 것처럼 보여서, 그 뒤는 1초마다 기록으로만).
#  이 점검 프로그램의 콘솔 창(창 주인이 콘솔을 만든 cmd 등으로 나옴 - 윈도우 터미널이면 GetConsoleWindow 는 숨은 창이라 그 주인인 터미널 창)은
#  이 프로세스로, 응답 없는 창 대신 윈도우가 띄운 대체 창(Ghost)은 0(맨 앞 창 없음 - 게임 창을 내린 게 아님)으로 남김. 스레드 안의 오류는 잡아 Err 에
#  남김(점검 프로그램이 죽지 않게). 감시가 끝난 시각(E - 멈추거나 오류로 끝나거나 기록이 가득 찬 때)도 남겨 그 뒤로 이어지던 구간은 거기서 닫음.
#  컴파일·실행이 안 되면 1초마다 기록만으로(예전처럼)
$fgwSrc = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
public static class PcbFgW {
  [DllImport("user32.dll")]
  static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")]
  static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("kernel32.dll")]
  static extern IntPtr GetConsoleWindow();
  [DllImport("user32.dll")]
  static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  static readonly object lk = new object();
  // 응답 없는 창 대신 윈도우가 띄운 대체 창(창 종류 Ghost)인지
  public static bool IsGhost(IntPtr h) {
    if (h == IntPtr.Zero) return false;
    StringBuilder s = new StringBuilder(64);
    return GetClassName(h, s, 64) > 0 && s.ToString() == "Ghost";
  }
  static readonly List<long> qs = new List<long>();
  static readonly List<int> ps = new List<int>();
  static readonly List<string> ns = new List<string>();
  static Thread th;
  static volatile bool run;
  // 감시가 끝난 시각(Stopwatch 값 - 멈추거나 오류로 끝난 때, 0 = 아직 돎)
  static long endQ;
  public static volatile string Err;
  // 바뀐 순간이 Max 번을 넘어 감시를 끝냈는지(그 순간이 E)
  public static volatile bool Full;
  public const int Max = 4000;
  // ms 마다 봄(10 아래는 10). 이미 도는 중이면 false(Stop 하고 다시)
  public static bool Start(int ms) {
    if (th != null && th.IsAlive) return false;
    lock (lk) { qs.Clear(); ps.Clear(); ns.Clear(); endQ = 0; }
    Err = null; Full = false; run = true;
    int w = Math.Max(10, ms);
    Thread t = new Thread(delegate () { Loop(w); });
    t.IsBackground = true; t.Priority = ThreadPriority.AboveNormal; t.Name = "PcbFgW";
    th = t; t.Start();
    return true;
  }
  static void Loop(int ms) {
    int last = -1;
    Dictionary<int, string> names = new Dictionary<int, string>();
    try {
      int self; using (Process me = Process.GetCurrentProcess()) { self = me.Id; }
      IntPtr con = GetConsoleWindow();
      IntPtr lastH = IntPtr.Zero; int lastHp = 0;
      while (run) {
        int p = 0;
        IntPtr h = GetForegroundWindow();
        if (h != IntPtr.Zero && h == lastH) { p = lastHp; }
        else if (h != IntPtr.Zero) {
          // 윈도우 터미널: GetConsoleWindow 는 숨은 PseudoConsoleWindow 라 맨 앞에 안 옴 - 보이는 창은 그 주인(GA_ROOTOWNER = 3, 보통 콘솔이면 자기 자신)
          if (h == con || (con != IntPtr.Zero && h == GetAncestor(con, 3))) { p = self; }
          else if (IsGhost(h)) { p = 0; }
          else { uint u; GetWindowThreadProcessId(h, out u); p = (int)u; }
          lastH = h; lastHp = p;
        }
        if (p != last) {
          long q = Stopwatch.GetTimestamp();
          string n = null;
          if (p > 0 && !names.TryGetValue(p, out n)) {
            try { using (Process pr = Process.GetProcessById(p)) { n = pr.ProcessName; } } catch { n = null; }
            names[p] = n;
          }
          // 가득 차면 그 순간을 감시가 끝난 때로 하고 끝냄
          bool full = false;
          lock (lk) { if (qs.Count < Max) { qs.Add(q); ps.Add(p); ns.Add(n); } else { if (endQ == 0) endQ = q; full = true; } }
          if (full) { Full = true; break; }
          last = p;
        }
        Thread.Sleep(ms);
      }
    } catch (Exception e) { Err = e.GetType().Name + ": " + e.Message; }
    finally { lock (lk) { if (endQ == 0) endQ = Stopwatch.GetTimestamp(); } }
  }
  public static void Stop() {
    run = false;
    Thread t = th;
    if (t != null) { try { t.Join(1000); } catch { } lock (lk) { if (endQ == 0) endQ = Stopwatch.GetTimestamp(); } }
  }
  public static long[] Q() { lock (lk) { return qs.ToArray(); } }
  public static int[] P() { lock (lk) { return ps.ToArray(); } }
  public static string[] N() { lock (lk) { return ns.ToArray(); } }
  public static long E() { lock (lk) { return endQ; } }
}
'@
$script:fgwOk = $false
try { if (-not ('PcbFgW' -as [type])) { Add-Type -TypeDefinition $fgwSrc -IgnoreWarnings -ErrorAction Stop }; $script:fgwOk = $true } catch {}
# 지난 측정의 감시가 남아 있으면(같은 PowerShell 창에서 Ctrl+C 로 끊은 뒤 다시 실행 등) 멈추고 새로 시작, 그래도 안 되면 감시 없이(지난 기록을 읽지 않게)
function FgWStart { if (-not $script:fgwOk) { return }; try { if (-not [PcbFgW]::Start(50)) { [PcbFgW]::Stop(); if (-not [PcbFgW]::Start(50)) { $script:fgwOk = $false } } } catch { $script:fgwOk = $false } }
function FgWStop { if (-not $script:fgwOk) { return }; try { [PcbFgW]::Stop() } catch {} }
# 바뀐 순간 @{ q 시각(Stopwatch 값); p 프로세스 번호(0 = 맨 앞 창 없음); n 이름; err 스레드 오류; e 감시가 끝난 시각(0 = 모름); full 기록이 가득 차 끝남 },
#  감시를 못 했으면 $null
function FgWRead { if (-not $script:fgwOk) { return $null }; try { return @{ q = [long[]][PcbFgW]::Q(); p = [int[]][PcbFgW]::P(); n = [string[]][PcbFgW]::N(); err = [string][PcbFgW]::Err; e = [long][PcbFgW]::E(); full = [bool][PcbFgW]::Full } } catch { return $null } }
# 바뀐 순간 → 게임 창이 아닌 구간 @{ a; b; n; k; pre; seg }(측정 시작 기준 초, [0, 감시가 끝난 때(측정 끝을 넘지 않게)] 로 자름 - 밖은 버림).
#  pre: 게임 창이 아직 한 번도 맨 앞에 안 왔을 때 시작한 구간(카운트다운이 끝날 때 앞에 있던 런처·브라우저 등 - 게임 창 앞에 온 것이 아님).
#  seg: 그동안 맨 앞이던 프로그램 차례 @{ p; n; a; b; sh(윈도우 셸) }. k: 게임 창 앞에 먼저 온 프로그램(이 점검 프로그램 창과 윈도우 셸 - 작업 전환·바탕 화면·
#  작업 표시줄·시작 메뉴·검색·터치 키보드·잠금 화면 - 은 건너뜀: 알림 창이 포커스를 뺏은 뒤 Alt+Tab·바탕 화면을 거쳐 돌아와도 알림 창의 프로그램),
#  n: 이름(k, 없으면 가장 오래 맨 앞이던 프로그램). 게임 = $ids(게임·PresentMon 이 본 프로세스) 또는 $uwp(UWP 게임 창 주인).
#  프로세스 번호 0(맨 앞 창 없음 - 창이 바뀌는 순간·잠금·보안 화면)은 모르는 것이라 앞 상태를 이어 감(1초마다 기록과 같게). 이 점검 프로그램($self) 창은 '점검 프로그램 창'.
#  감시가 측정보다 일찍 끝났으면($w.e - 스레드 오류 등) 이어지던 구간은 그때 닫음(그 뒤는 모름)
function FgIvOf($w, $q0, $qf, $sec, $ids, $uwp, $self) {
  if (-not $w -or $null -eq $w.q) { return }
  $q = @($w.q); $p = @($w.p); $n = @($w.n); $sec = [double]$sec
  $tEnd = $sec; if ($null -ne $w.e -and [long]$w.e -gt 0) { $tEnd = [math]::Min($sec, [math]::Max(0.0, ([double]$w.e - $q0) / $qf)) }
  $shell = @('explorer', 'StartMenuExperienceHost', 'SearchHost', 'SearchApp', 'SearchUI', 'ShellExperienceHost', 'TextInputHost', 'LockApp')
  $ivs = New-Object System.Collections.ArrayList; $cur = $null; $sg = $null; $seenG = $false
  for ($k = 0; $k -lt $q.Count -and $k -lt $p.Count; $k++) {
    $pk = [int]$p[$k]; if ($pk -le 0) { continue }
    $t = [math]::Min($tEnd, [math]::Max(0.0, ([double]$q[$k] - $q0) / $qf))
    if ($ids -contains $pk -or ($uwp -and $uwp.ContainsKey($pk))) {
      $seenG = $true
      if ($null -ne $cur) { $sg.b = $t; $cur.b = $t; [void]$ivs.Add($cur); $cur = $null; $sg = $null }
      continue
    }
    if ($null -ne $sg -and $sg.p -eq $pk) { continue }
    $nm = $(if ($pk -eq $self) { '점검 프로그램 창' } elseif ($k -lt $n.Count -and $n[$k]) { [string]$n[$k] } else { '알 수 없음' })
    if ($null -eq $cur) { $cur = @{ a = $t; b = $tEnd; n = $null; k = $null; pre = (-not $seenG); seg = (New-Object System.Collections.ArrayList) } } else { $sg.b = $t }
    $sg = @{ p = $pk; n = $nm; a = $t; b = $tEnd; sh = ($shell -contains $nm) }; [void]$cur.seg.Add($sg)
  }
  if ($null -ne $cur) { [void]$ivs.Add($cur) }
  foreach ($iv in $ivs) {
    if ($iv.b -le $iv.a) { continue }
    $best = $null; foreach ($s in $iv.seg) { if ($null -eq $best -or ($s.b - $s.a) -gt ($best.b - $best.a)) { $best = $s } }
    foreach ($s in $iv.seg) { if ($s.b -gt $s.a -and $s.n -ne '점검 프로그램 창' -and -not $s.sh) { $iv.k = $s.n; break } }
    $iv.n = $(if ($iv.k) { $iv.k } else { $best.n })
    $iv
  }
}
# 멈춤(측정 시작 기준 x0 초에 시작)과 겹친 감시 구간: 멈추기 0.5초 전 ~ 시작하고 0.25초 안에 게임 창이 아니던 때가 있으면 그중 x0 에 가장 가까운 것
#  (x0 을 품은 것, 없으면 가까운 것 - 같으면 x0 뒤에 시작한 것: 포커스를 뺏겨 멈춤)으로 @{ iv; n }, 없으면 $null.
#  n: 멈추기 시작한 때(없으면 그 뒤 처음) 맨 앞이던 프로그램부터 윈도우 셸(작업 전환·바탕 화면·시작 메뉴 등 - Alt+Tab 하면 먼저 앞에 옴)이 아닌 첫 것,
#  없으면 그 구간의 k(셸만 있던 구간이면 $null - 멈춤 기록에는 'Alt+Tab' 으로 나옴). 구간은 시간 순이라 반으로 나눠 찾음(감시 구간이 많아도 빠르게).
#  (감시는 0.05초마다라 조금 넉넉히. 게임 창이 앞에 있는 채로 멈췄다가 0.25초 넘게 지나 다른 창으로 간 것은 아님)
function FgHit($ivs, [double]$x0) {
  $ivs = @($ivs); $lo = 0; $hi = $ivs.Count
  while ($lo -lt $hi) { $md = [int][math]::Floor(($lo + $hi) / 2); if ([double]$ivs[$md].b -le $x0 - 0.5) { $lo = $md + 1 } else { $hi = $md } }
  $hit = $null; $hd = [double]::MaxValue
  for ($i = $lo; $i -lt $ivs.Count; $i++) {
    $a = [double]$ivs[$i].a; $b = [double]$ivs[$i].b
    if ($a -gt $x0 + 0.25) { break }
    if ($b -le $x0 - 0.5) { continue }
    $d = $(if ($a -le $x0 -and $b -gt $x0) { 0.0 } elseif ($a -gt $x0) { $a - $x0 } else { $x0 - $b + 1e-6 })
    if ($d -lt $hd) { $hit = $ivs[$i]; $hd = $d }
  }
  if ($null -eq $hit) { return $null }
  $sg = @($hit.seg); $i0 = -1
  for ($i = 0; $i -lt $sg.Count; $i++) { if ([double]$sg[$i].a -le $x0 -and [double]$sg[$i].b -gt $x0) { $i0 = $i; break } }
  if ($i0 -lt 0) { for ($i = 0; $i -lt $sg.Count; $i++) { if ([double]$sg[$i].b -gt $x0 - 0.5) { $i0 = $i; break } } }
  $nm = $null
  if ($i0 -ge 0) { for ($i = $i0; $i -lt $sg.Count; $i++) { if (-not $sg[$i].sh) { $nm = $sg[$i].n; break } } }
  if (-not $nm) { $nm = $hit.k }
  return @{ iv = $hit; n = $nm }
}
# 맨 앞 창 감시로만 찾은 다른 창 구간(1초마다 기록이 못 본 짧은 것): 1초 기록의 다른 창 구간($lo~$hi)과 안 겹치고, 끝내려고 나간 끝 구간
#  ($tailLo 가 있고 측정 끝까지 이어짐)이 아닌 것. 감시는 0.05초마다라 앞 0.1초, 돌아온 뒤 게임이 다시 제대로 그리기까지 0.5초를 더한 뺄 구간 @{ lo; hi; iv }
function FwWin($ivs, $lo, $hi, $tailLo, [double]$sec) {
  $lo = @($lo); $hi = @($hi)
  foreach ($iv in @($ivs)) {
    $a = [double]$iv.a; $b = [double]$iv.b; $ov = $false
    for ($w = 0; $w -lt $lo.Count -and $w -lt $hi.Count; $w++) { if ($a -le [double]$hi[$w] -and $b -ge [double]$lo[$w]) { $ov = $true; break } }
    if ($ov -or ($null -ne $tailLo -and $b -ge $sec - 0.05)) { continue }
    @{ lo = [math]::Max(0.0, $a - 0.1); hi = [math]::Min($sec, $b + 0.5); iv = $iv }
  }
}
# 감시 구간마다 br: 잠깐 앞에 온 것(3초 아래 - 1초마다 기록이 봤든 못 봤든 같게. 그동안 1초 기록이 본 초는 게임 창이 맨 앞에 없던 시간 판정에서
#  뺌 - $awayPopS). 끝내려고 나간 끝 구간($tailLo 가 있고 측정 끝까지 이어짐)과 게임 창이 아직 맨 앞에 안 왔을 때 시작한 구간(pre - 카운트다운이 끝날 때
#  앞에 있던 런처 등)은 아님. pop: 그중 다른 프로그램(k)이 먼저 앞에 온 것(알림·팝업 창이 포커스를 뺏음 - 이 점검 프로그램 창·윈도우 셸만 있던
#  것은 아님). 판정·fgBrief·fgApps.b·멈춤의 pp 에 씀(FPS 계산에서 뺄 구간은 FwWin)
function FgMark($ivs, $tailLo, [double]$sec) {
  foreach ($iv in @($ivs)) {
    if ($null -eq $iv) { continue }
    $br = [bool]((([double]$iv.b - [double]$iv.a) -lt 3) -and -not ($null -ne $tailLo -and [double]$iv.b -ge $sec - 0.05) -and -not $iv.pre)
    $iv.br = $br; $iv.pop = [bool]($br -and $iv.k)
  }
}

# ---------- 측정 중 함께 돈 프로그램 ----------
# 측정 직전·직후의 프로세스별 누적 CPU 시간(성능 카운터)으로 측정 동안 CPU를 쓴 프로그램을 찾음.
# 관리자 권한이면 서비스·SYSTEM 프로그램(백신 검사·윈도우 업데이트)도 보이고, 프로그램을 하나씩 열지 않아 보호된 프로세스도 잼 (pc-check 와 같은 방식)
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
# 성능 카운터를 못 읽는 PC(카운터가 꺼졌거나 망가짐)를 위해 프로세스 목록(Get-Process)으로도 기록(pc-check 와 같은 대체 방법):
#  이때는 열 수 없는 프로그램(보호된 백신·다른 계정 프로그램)이 빠질 수 있음. 누적 CPU 시간(초)을 성능 카운터처럼 100ns 단위로
function ProcGp {
  $m = @{}
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
    try { $id = [int]$p.Id; if ($id -gt 0 -and $id -ne $PID -and $null -ne $p.CPU) { $m[$id] = @(([double]$p.CPU * 1e7), [string]$p.ProcessName) } } catch {}
  }
  # 시각은 시스템 시계(시간 동기화로 바뀔 수 있음) 대신 Stopwatch 로, 100ns 단위
  return @{ m = $m; ts = [double][System.Diagnostics.Stopwatch]::GetTimestamp() * 1e7 / [System.Diagnostics.Stopwatch]::Frequency; gp = $true }
}
# 윈도우 자체·이 프로그램이 쓰는 것(측정 도구·성능 카운터 조회)은 뺌
$bgSkipRx = '^(System|Registry|Memory Compression|Secure System|smss|csrss|wininit|winlogon|services|lsass|LsaIso|svchost|dwm|fontdrvhost|audiodg|conhost|WmiPrvSE|WmiApSrv|powershell|pwsh|cmd|PresentMon.*|nvidia-smi|Idle|sihost|ctfmon|taskhostw|RuntimeBroker|dllhost|SecurityHealthService|spoolsv)$'
# 안티치트(게임에 필요): 목록에는 보여 주되 끄라고 하지 않음. 게임가드(GameMon64.des)·넥슨 게임 보안(BlackCipher64.aes)은
# 실행 파일 확장자가 .exe 가 아니라 프로세스 이름에 확장자가 남음 → 확장자를 뗀 이름으로 맞춤(BgAdd)
$bgAcRx = '^(vgc|vgtray|BEService|BEService_x64|EasyAntiCheat|EasyAntiCheat_EOS|GameMon|GameMon64|GameGuard|BlackCipher|BlackCipher64|BlackXchg|BlackXchg64|NGClient|NGClient64)$'
# 알려진 프로그램은 쉬운 이름을 붙임
$bgLabels = [ordered]@{
  '^(MsMpEng|MpDefenderCoreService|NisSrv|MpCmdRun)$' = 'Windows 보안 검사'
  '^(TiWorker|TrustedInstaller|wuauclt|MoUsoCoreWorker|UsoClient|WaaSMedicAgent|SIHClient)$' = 'Windows 업데이트'
  '^(SearchIndexer|SearchProtocolHost|SearchFilterHost)$' = 'Windows 검색 색인'
  '^(chrome|msedge|whale|firefox|opera|brave)$' = '웹 브라우저'
  '^KakaoTalk$' = '카카오톡'
  '^Discord$' = '디스코드'
  '^(obs64|obs32|PRISMLiveStudio|XSplit.*|bdcam|Bandicam)$' = '녹화·방송'
  '^(nvcontainer|NVIDIA Share|NVIDIA Overlay|NVIDIA app|nvsphelper64)$' = 'NVIDIA 앱 오버레이·녹화'
  '^(steamwebhelper|steam)$' = '스팀'
  '^(EpicGamesLauncher|EpicWebHelper)$' = '에픽 게임즈 런처'
  '^(LeagueClient|LeagueClientUx|LeagueClientUxRender|RiotClientServices|RiotClientUx|RiotClientUxRender)$' = '라이엇 클라이언트'
  '^OneDrive$' = '원드라이브 동기화'
  '^(xmrig|nicehash.*|t-rex|lolMiner|PhoenixMiner|nbminer|gminer)$' = '채굴 프로그램 의심'
  '^(wallpaper32|wallpaper64|Lively)$' = '움직이는 배경화면'
  '^(vgc|vgtray)$' = '라이엇 뱅가드 안티치트'
  '^(BEService|BEService_x64)$' = '배틀아이 안티치트'
  '^(EasyAntiCheat|EasyAntiCheat_EOS)$' = 'EAC 안티치트'
  '^(GameMon|GameMon64|GameGuard)$' = '게임가드 안티치트'
  '^(BlackCipher|BlackCipher64|BlackXchg|BlackXchg64|NGClient|NGClient64)$' = '넥슨 게임 보안 안티치트'
}

# ---------- PresentMon 결과 계산(PowerShell, C# 과 같은 계산) ----------
function NewAgg { return @{ gb = 0.0; gbn = 0; cb = 0.0; cbn = 0; modes = @{}; sync = 0; syncN = 0; tear = 0; tearN = 0; drop = 0; dispN = 0; lat = (New-Object System.Collections.Generic.List[double]); ae = 0.0; aen = 0 } }
function PmReadPs($path, $qpc0, $qpcF, $seconds) {
  $by = @{}; $tsAbs = $false; $sr = $null
  try {
    $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true)
    $h = $sr.ReadLine()
    if ($null -eq $h) { return @{ by = $by; tsAbs = $false } }
    $hdr = $h.TrimStart([char]0xFEFF).Split(',')
    $ix = @{}; for ($k = 0; $k -lt $hdr.Length; $k++) { $ix[$hdr[$k].Trim().ToLowerInvariant()] = $k }
    # 버전마다 열 이름이 다름: main/2.4+ MsBetweenPresents·MsGPUBusy, 2.1~2.3 FrameTime·GPUBusy, 2.0 CPUBusy+CPUWait, 1.x msBetweenPresents·msGPUActive
    function C1 { foreach ($cn in $args) { if ($ix.ContainsKey($cn)) { return $ix[$cn] } }; return $null }
    $iApp = C1 'application'; $iPid = C1 'processid'; $iSc = C1 'swapchainaddress'
    $iFt = C1 'msbetweenpresents' 'frametime' 'msbetweenappstart' 'msbetweendisplaychange'
    $iCb = C1 'cpubusy'; $iCw = C1 'cpuwait'
    # 표시 정보: GPU·CPU 작업 시간, 표시 방식, 수직 동기화, 찢김 허용, 화면에 못 나간 프레임(1.x Dropped=1, 2.x 표시 시간 NA - 2.0 은 0), 입력→화면 지연, 애니메이션 오차
    $iGb = C1 'msgpubusy' 'gpubusy' 'msgpuactive'; $iCpuB = C1 'mscpubusy' 'cpubusy'; $iPm = C1 'presentmode'; $iSync = C1 'syncinterval'; $iTear = C1 'allowstearing'; $iDrop = C1 'dropped'
    $iDisp = C1 'displayedtime' 'msbetweendisplaychange'; $iLat = C1 'msallinputtophotonlatency' 'allinputtophotonlatency' 'msclicktophotonlatency' 'clicktophotonlatency'; $iAe = C1 'msanimationerror' 'animationerror'
    # 시각 열: --qpc_time 이면 QPC(측정 시작과 같은 시계 - 2.4+ TimeInQPC, 1.6~1.10 QPCTime, 2.0~2.3 CPUStartQPC), 아니면 PresentMon 시작부터 초
    $iQ = C1 'timeinqpc' 'qpctime' 'cpustartqpc'; $iS = C1 'timeinseconds' 'cpustarttimeinseconds' 'cpustarttime'; $iMs = C1 'timeinms' 'cpustarttimeinms'
    $tsAbs = ($null -ne $iQ -and $qpcF -gt 0)
    # 2.0~2.3 의 CPUStart… 시각은 그 프레임을 시작한 때(프레임 시간 = 다음 프레임 시작까지) → 프레임 시간을 더해 끝난 때로(1.x·2.4+ 시각과 같은 뜻)
    $tStart = $(if ($null -ne $iQ) { -not ($ix.ContainsKey('timeinqpc') -or $ix.ContainsKey('qpctime')) } elseif ($null -ne $iS) { -not $ix.ContainsKey('timeinseconds') } elseif ($null -ne $iMs) { -not $ix.ContainsKey('timeinms') } else { $false })
    if ($null -eq $iApp) { return @{ by = $by; tsAbs = $tsAbs } }
    $inv = [Globalization.CultureInfo]::InvariantCulture; $flt = [Globalization.NumberStyles]::Float; $ist = [Globalization.NumberStyles]::Integer
    $lnN = 0
    while ($null -ne ($ln = $sr.ReadLine())) {
      if ($gui -and ((++$lnN) % 4000) -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
      $f = $ln.Split(',')
      $ft = 0.0
      if ($null -ne $iFt) { if ($f.Length -le $iFt -or -not [double]::TryParse($f[$iFt], $flt, $inv, [ref]$ft)) { continue } }
      elseif ($null -ne $iCb -and $null -ne $iCw -and $f.Length -gt [math]::Max($iCb, $iCw)) { $a1 = 0.0; $b1 = 0.0; if (-not ([double]::TryParse($f[$iCb], $flt, $inv, [ref]$a1) -and [double]::TryParse($f[$iCw], $flt, $inv, [ref]$b1))) { continue }; $ft = $a1 + $b1 }
      else { continue }
      if ($ft -le 0) { continue }
      # 한 프로세스가 창(스왑체인)을 여러 개 쓰면 프레임이 섞여 FPS가 부풀려짐 → 스왑체인별로 나눔
      $key = $(if ($f.Length -gt $iApp) { $f[$iApp] } else { '' }) + '|' + $(if ($null -ne $iPid -and $f.Length -gt $iPid) { $f[$iPid] } else { '' })
      if ($null -ne $iSc -and $f.Length -gt $iSc) { $key += '|' + $f[$iSc] }
      $e = $by[$key]
      if ($null -eq $e) { $e = @{ ft = (New-Object System.Collections.Generic.List[double]); ts = (New-Object System.Collections.Generic.List[double]); gbv = (New-Object System.Collections.Generic.List[double]); cbv = (New-Object System.Collections.Generic.List[double]); gapN = 0; nw = 0; a = (NewAgg); w = (NewAgg) }; $by[$key] = $e }
      $t = [double]::NaN
      if ($null -ne $iQ) { $q = [long]0; if ($f.Length -gt $iQ -and [long]::TryParse($f[$iQ], $ist, $inv, [ref]$q)) { $t = ($q - $qpc0) / $qpcF } }
      elseif ($null -ne $iS) { $g = 0.0; if ($f.Length -gt $iS -and [double]::TryParse($f[$iS], $flt, $inv, [ref]$g)) { $t = $g } }
      elseif ($null -ne $iMs) { $g = 0.0; if ($f.Length -gt $iMs -and [double]::TryParse($f[$iMs], $flt, $inv, [ref]$g)) { $t = $g * 0.001 } }
      if ($tStart -and -not [double]::IsNaN($t)) { $t += $ft * 0.001 }
      $e.ft.Add($ft); $e.ts.Add($t)
      # 프레임마다 그래픽·CPU 작업 시간(없으면 NaN - C# 과 같게): 남긴 프레임만으로 작업 비율을 낼 때 씀
      $gv = [double]::NaN; if ($null -ne $iGb -and $f.Length -gt $iGb) { $g = 0.0; if ([double]::TryParse($f[$iGb], $flt, $inv, [ref]$g)) { $gv = $g } }; $e.gbv.Add($gv)
      $cv = [double]::NaN; if ($null -ne $iCpuB -and $f.Length -gt $iCpuB) { $g = 0.0; if ([double]::TryParse($f[$iCpuB], $flt, $inv, [ref]$g)) { $cv = $g } }; $e.cbv.Add($cv)
      # 측정 시간 안의 프레임인지(측정 시작 전 대기 시간의 프레임은 표시 방식·지연 같은 값에 섞지 않음)
      $inW = ($tsAbs -and $t -ge 0 -and $t -lt $seconds)
      if ($inW) { $e.nw++ }
      # 5초 넘는 프레임 = 게임이 멈췄거나 내려가 있던 시간: 그래프 시간축에는 넣고 FPS·끊김 계산에서는 뺌
      if ($ft -gt 5000) { $e.gapN++; continue }
      $tg = $(if ($inW) { @($e.a, $e.w) } else { @($e.a) })
      foreach ($x in $tg) {
        if ($null -ne $iGb -and $f.Length -gt $iGb) { $g = 0.0; if ([double]::TryParse($f[$iGb], $flt, $inv, [ref]$g)) { $x.gb += $g; $x.gbn++ } }
        if ($null -ne $iCpuB -and $f.Length -gt $iCpuB) { $g = 0.0; if ([double]::TryParse($f[$iCpuB], $flt, $inv, [ref]$g)) { $x.cb += $g; $x.cbn++ } }
        if ($null -ne $iPm -and $f.Length -gt $iPm) { $m = $f[$iPm]; if ($m -and $m -ne 'NA') { if ($x.modes.ContainsKey($m)) { $x.modes[$m]++ } else { $x.modes[$m] = 1 } } }
        if ($null -ne $iSync -and $f.Length -gt $iSync) { $si = 0; if ([int]::TryParse($f[$iSync], [ref]$si)) { $x.syncN++; if ($si -gt 0) { $x.sync++ } } }
        if ($null -ne $iTear -and $f.Length -gt $iTear) { if ($f[$iTear] -eq '1') { $x.tear++; $x.tearN++ } elseif ($f[$iTear] -eq '0') { $x.tearN++ } }
        if ($null -ne $iDrop -and $f.Length -gt $iDrop) { $x.dispN++; if ($f[$iDrop] -eq '1') { $x.drop++ } }
        elseif ($null -ne $iDisp -and $f.Length -gt $iDisp) { $x.dispN++; $dv = 0.0; if ($f[$iDisp] -eq 'NA' -or $f[$iDisp] -eq '' -or ([double]::TryParse($f[$iDisp], $flt, $inv, [ref]$dv) -and $dv -le 0)) { $x.drop++ } }
        if ($null -ne $iLat -and $f.Length -gt $iLat -and $x.lat.Count -lt 50000) { $g = 0.0; if ([double]::TryParse($f[$iLat], $flt, $inv, [ref]$g) -and $g -gt 0 -and $g -lt 1000) { $x.lat.Add($g) } }
        if ($null -ne $iAe -and $f.Length -gt $iAe) { $g = 0.0; if ([double]::TryParse($f[$iAe], $flt, $inv, [ref]$g)) { $x.ae += [math]::Abs($g); $x.aen++ } }
      }
    }
  } finally { if ($sr) { $sr.Close() } }
  return @{ by = $by; tsAbs = $tsAbs }
}
function PmCorePs($F, $T, $R, $nb) {
  $lst = New-Object System.Collections.Generic.List[double]
  $frz = 0; $frzMax = 0.0; $gapMs = 0.0
  # 화면 멈춤: 1초 넘는 프레임(5초 넘는 공백 포함) 횟수·가장 긴 시간
  foreach ($x in $F) { if ($x -le 5000) { $lst.Add($x) }; if ($x -ge 1000) { $frz++; if ($x -gt $frzMax) { $frzMax = $x }; if ($x -gt 5000) { $gapMs += $x } } }
  $arr = $lst.ToArray(); $n = $arr.Length
  $s = @{ n = $n; tot = 0.0; med = 0.0; p99 = 0.0; max = 0.0; s1 = 0.0; w1 = 0; s01 = 0.0; w01 = 0; stut = 0; stutMs = 0.0; lowMs = 0.0; smooth = 0; rough = 0; frz = $frz; frzMax = $frzMax; gapMs = $gapMs; band = 0; hid = 0; abs = $false; useT = $false; shift = 0.0; gbS = 0.0; gbN = 0; cbS = 0.0; cbN = 0; fpsTl = (New-Object 'int[]' 0); ftMaxTl = (New-Object 'double[]' 0); ftMaxAt = (New-Object 'double[]' 0) }
  if ($n -eq 0) { return $s }
  $tot = 0.0; foreach ($x in $arr) { $tot += $x }
  $srt = [double[]]$arr.Clone(); [Array]::Sort($srt)
  $med = $srt[[math]::Min($n - 1, [int][math]::Floor(0.5 * ($n - 1)))]; $p99 = $srt[[math]::Min($n - 1, [int][math]::Floor(0.99 * ($n - 1)))]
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
  # 프레임 시간이 중간값 ±3% 안에 드는 수(거의 다 들면 FPS 제한에 걸려 있다는 뜻)
  $band = 0; $lo = $med * 0.97; $hi = $med * 1.03; foreach ($x in $arr) { if ($x -ge $lo -and $x -le $hi) { $band++ } }
  $s.tot = $tot; $s.med = $med; $s.p99 = $p99; $s.max = $srt[$n - 1]; $s.s1 = $s1; $s.w1 = $w1; $s.s01 = $s01; $s.w01 = $w01; $s.stut = $stut; $s.stutMs = $stutMs; $s.lowMs = $lowMs; $s.smooth = $dSmooth; $s.rough = $dRough; $s.band = $band
  if ($null -eq $T) {
    # 시각 열이 없으면 프레임 시간을 차례로 더해 1초 단위로 나눔(옛 방식)
    $tlF = New-Object System.Collections.Generic.List[int]; $tlM = New-Object System.Collections.Generic.List[double]; $tlA = New-Object System.Collections.Generic.List[double]
    $acc = 0.0; $bucket = 0; $cnt = 0; $mxf = 0.0; $mxa = 0.0
    foreach ($x in $F) {
      $acc += $x
      while ($acc -ge 1000.0 * ($bucket + 1)) { $tlF.Add($cnt); $tlM.Add($mxf); $tlA.Add($mxa); $bucket++; $cnt = 0; $mxf = 0.0; $mxa = 0.0 }
      $cnt++; if ($x -gt $mxf) { $mxf = $x; $mxa = $acc / 1000 }
    }
    $s.fpsTl = $tlF.ToArray(); $s.ftMaxTl = $tlM.ToArray(); $s.ftMaxAt = $tlA.ToArray()
  } else {
    # 1초 단위 타임라인: 프레임 시각으로 나눔(멈춘 초는 0fps, 숨은 멈춤은 가장 긴 프레임 시간에만). ftMaxAt: 그 초의 가장 긴 프레임이 끝난 시각(멈춤 기록의 시작 시각 계산용)
    $cn = New-Object 'int[]' $nb; $mx = New-Object 'double[]' $nb; $at = New-Object 'double[]' $nb
    for ($k = 0; $k -lt $F.Count; $k++) { $b = [int][math]::Floor($T[$k]); if ($b -lt 0 -or $b -ge $nb) { continue }; if ($R[$k]) { $cn[$b]++ }; if ($F[$k] -gt $mx[$b]) { $mx[$b] = $F[$k]; $at[$b] = $T[$k] } }
    $s.fpsTl = $cn; $s.ftMaxTl = $mx; $s.ftMaxAt = $at
  }
  return $s
}
function PmStatsPs($all, $ts, $tsAbs, $seconds, $pre, $rel0, $awLo = $null, $awHi = $null, $exAt = $null, $keepAt = $null, $gb = $null, $cb = $null) {
  $N = $all.Length; $rel = -not $tsAbs; $r0 = [double]::NaN; if ($null -ne $rel0) { $r0 = [double]$rel0 }
  # 프레임마다 그래픽·CPU 작업 시간(C# StatsEx 와 같게 - 길이가 다르면 안 씀): 남긴 실제 프레임(5초 이하)의 합·개수
  if ($null -ne $gb -and $gb.Length -ne $N) { $gb = $null }; if ($null -ne $cb -and $cb.Length -ne $N) { $cb = $null }
  $gbS = 0.0; $gbN = 0; $cbS = 0.0; $cbN = 0; $bz = ($null -ne $gb -or $null -ne $cb)
  $useT = ($null -ne $ts -and $ts.Length -eq $N -and $N -gt 0 -and $seconds -gt 0)
  if ($useT) { foreach ($t in $ts) { if ([double]::IsNaN($t) -or [double]::IsInfinity($t)) { $useT = $false; break } } }
  # 측정 시작과 비교할 수 없는 시계(프레임 시각이 측정 앞뒤 범위를 크게 벗어남)면 마지막 프레임을 기준으로 측정 시간만큼
  if ($useT -and $tsAbs) { $inb = 0; foreach ($t in $ts) { if ($t -ge -$pre -and $t -le $seconds + $pre) { $inb++ } }; if ($inb -lt $N * 0.9) { $tsAbs = $false } }
  if (-not $useT) {
    if ($bz) { for ($k = 0; $k -lt $N; $k++) { if ($all[$k] -le 5000) { if ($null -ne $gb -and -not [double]::IsNaN($gb[$k])) { $gbS += $gb[$k]; $gbN++ }; if ($null -ne $cb -and -not [double]::IsNaN($cb[$k])) { $cbS += $cb[$k]; $cbN++ } } } }
    $s = PmCorePs $all $null $null 0; $s.gbS = $gbS; $s.gbN = $gbN; $s.cbS = $cbS; $s.cbN = $cbN; return $s
  }
  # PresentMon 시작부터의 시각(옛 PresentMon)이고 측정 시작이 그 시계로 몇 초인지 알면 그걸로(멈출 때까지는 마지막 프레임 기준이면 몇 초씩 어긋남)
  $shift = 0.0
  if (-not $tsAbs) {
    $shift = $ts[$N - 1] - $seconds + 1e-6
    if ($rel -and -not [double]::IsNaN($r0)) { $inb = 0; foreach ($t in $ts) { if ($t - $r0 -ge -$pre -and $t - $r0 -le $seconds + $pre) { $inb++ } }; if ($inb -ge $N * 0.9) { $shift = $r0 } }
  }
  # 게임 창을 내려 둔 때 빼기(C# StatsEx 와 같게): 구간은 0.1초 칸으로, 프레임이 끝난 시각은 마이크로초로 반올림해 비교
  $exH = @{}; $kpH = @{}; $cut = $null
  foreach ($x in @($exAt)) { if ($null -ne $x) { $exH[[long][math]::Round([double]$x * 1e6)] = $true } }
  foreach ($x in @($keepAt)) { if ($null -ne $x) { $kpH[[long][math]::Round([double]$x * 1e6)] = $true } }
  if ($null -ne $awLo -and $null -ne $awHi) {
    $aL = @($awLo); $aH = @($awHi)
    if ($aL.Count) {
      $cut = New-Object 'bool[]' ($seconds * 10 + 1)
      for ($i = 0; $i -lt $aL.Count -and $i -lt $aH.Count; $i++) {
        if ([double]::IsNaN([double]$aL[$i]) -or [double]::IsNaN([double]$aH[$i])) { continue }
        $c0 = [int][math]::Max(0.0, [math]::Floor([double]$aL[$i] * 10)); $c1 = [int][math]::Min([double]($seconds * 10), [math]::Floor([double]$aH[$i] * 10))
        for ($c = $c0; $c -le $c1; $c++) { $cut[$c] = $true }
      }
    }
  }
  $chk = ($null -ne $cut -or $exH.Count -gt 0)
  $F = New-Object System.Collections.Generic.List[double]; $T = New-Object System.Collections.Generic.List[double]; $R = New-Object System.Collections.Generic.List[bool]; $hid = 0
  for ($k = 0; $k -lt $N; $k++) {
    if ($gui -and ($k % 20000) -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
    $tk = $ts[$k] - $shift
    if ($k -gt 0) {
      # 숨은 멈춤: PresentMon 은 4초 넘게 화면을 안 그린 창을 목록에서 지웠다가 다시 잡아서, 긴 프레임 줄 없이 시각만 건너뜀 → 그 시간을 멈춘 프레임으로 넣음
      $gap = ($ts[$k] - $ts[$k - 1]) * 1000 - $all[$k]
      if ($gap -ge 1000) { $th = $tk - $all[$k] / 1000; if ($th -ge 0 -and $th -lt $seconds) { $dr = $false; if ($chk) { $u = [long][math]::Round($th * 1e6); if ($exH.ContainsKey($u)) { $dr = $true } elseif ($null -ne $cut -and -not $kpH.ContainsKey($u)) { $c = [int][math]::Floor($th * 10); $dr = $c -ge 0 -and $c -lt $cut.Length -and $cut[$c] } }; if (-not $dr) { $F.Add($gap); $T.Add($th); $R.Add($false); $hid++ } } }
    }
    if ($tk -ge 0 -and $tk -lt $seconds) { $dr = $false; if ($chk) { $u = [long][math]::Round($tk * 1e6); if ($exH.ContainsKey($u)) { $dr = $true } elseif ($null -ne $cut -and -not $kpH.ContainsKey($u)) { $c = [int][math]::Floor($tk * 10); $dr = $c -ge 0 -and $c -lt $cut.Length -and $cut[$c] } }; if (-not $dr) { $F.Add($all[$k]); $T.Add($tk); $R.Add($true); if ($bz -and $all[$k] -le 5000) { if ($null -ne $gb -and -not [double]::IsNaN($gb[$k])) { $gbS += $gb[$k]; $gbN++ }; if ($null -ne $cb -and -not [double]::IsNaN($cb[$k])) { $cbS += $cb[$k]; $cbN++ } } } }
  }
  $s = PmCorePs $F $T $R $seconds
  $s.hid = $hid; $s.abs = $tsAbs; $s.shift = $shift; $s.useT = $true; $s.gbS = $gbS; $s.gbN = $gbN; $s.cbS = $cbS; $s.cbN = $cbN
  return $s
}

# ---------- PresentMon 준비 ----------
$pm = $null; $pmNote = $null; $pmHelp = ''; $pmStdout = $false; $pmQpc = $false
if (-not $isAdmin) { $pmNote = '관리자 권한이 아님(bat 을 실행할 때 나오는 권한 요청에서 [예])' }
# 내려받은 PresentMon 을 두는 곳: 관리자만 쓸 수 있는 폴더. 누구나 쓸 수 있는 TEMP 에 두면 다른 프로그램이 바꿔 넣은 파일을 관리자 권한으로 실행하게 될 수 있음
$admSid = @('S-1-5-32-544', 'S-1-5-18', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
function OwnerOk($path) { try { return ($admSid -contains (Get-Acl -LiteralPath $path -ErrorAction Stop).GetOwner([System.Security.Principal.SecurityIdentifier]).Value) } catch { return $false } }
function PmDir {
  if (-not $env:ProgramData) { return $null }
  $d = Join-Path $env:ProgramData 'pcbang-presentmon'
  try {
    if (Test-Path -LiteralPath $d) { if (OwnerOk $d) { return $d }; Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction Stop }
    New-Item -ItemType Directory -Path $d -Force -ErrorAction Stop | Out-Null
    $null = & icacls.exe $d '/setowner' '*S-1-5-32-544' 2>&1
    $null = & icacls.exe $d '/inheritance:r' '/grant:r' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' 2>&1
    if (OwnerOk $d) { return $d }
  } catch {}
  return $null
}
function PmPick($dir, $needOwner) {
  if (-not $dir) { return $null }
  $ver = { if ($_.Name -match '(\d+(\.\d+)+)') { try { [version]$matches[1] } catch { [version]'0.0' } } else { [version]'0.0' } }
  foreach ($c in @(Get-ChildItem -LiteralPath $dir -Filter 'PresentMon*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'arm' } | Sort-Object $ver -Descending)) {
    if (-not $needOwner -or (OwnerOk $c.FullName)) { return $c.FullName }
  }
  return $null
}
# 이 폴더(bat 옆)에 둔 것 먼저, 없으면 관리자 전용 폴더에 받아 둔 것
function FindPM { $c = PmPick $base $false; if ($c) { return $c }; if ($env:ProgramData) { $d = Join-Path $env:ProgramData 'pcbang-presentmon'; if ((Test-Path -LiteralPath $d) -and (OwnerOk $d)) { return (PmPick $d $true) } }; return $null }
# 인터넷에서 받기: 별도 실행 공간에서 받고 그동안 창 메시지를 처리(창이 '응답 없음'이 되지 않게), [취소]도 받음
function NetGet($url, $file, $timeoutS) {
  $ps = [powershell]::Create()
  [void]$ps.AddScript('param($u, $o, $t) $ProgressPreference = ''SilentlyContinue''; try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}; if ($o) { Invoke-WebRequest -Uri $u -OutFile $o -UseBasicParsing -TimeoutSec $t -UserAgent ''pcbang-check'' -ErrorAction Stop; $true } else { Invoke-RestMethod -Uri $u -TimeoutSec $t -UserAgent ''pcbang-check'' -ErrorAction Stop }').AddArgument($url).AddArgument($file).AddArgument($timeoutS)
  $h = $ps.BeginInvoke(); $done = $false
  try {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $h.IsCompleted) { if ($script:abort -or $sw.Elapsed.TotalSeconds -gt $timeoutS + 5) { throw 'net: stopped' }; Pump 100 }
    $done = $true
    $r = $ps.EndInvoke($h)
    if ($ps.HadErrors -or -not $r -or -not $r.Count) { throw 'net: failed' }
    return $r[0]
  } finally { if ($done) { $ps.Dispose() } else { try { [void]$ps.BeginStop($null, $null) } catch {} } }
}
if ($isAdmin) {
  $pm = FindPM
  if (-not $pm) {
    Say 'FPS 측정 도구(PresentMon, 인텔 공개 프로그램)를 내려받는 중...' Yellow
    if ($gui) { SetProgress 'FPS 측정 도구 내려받는 중...' 0 'PresentMon(인텔 공개 프로그램)을 GitHub에서 받고 있어요. 처음 한 번만 받아요.' }
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
    $url = $null; $name = $null; $size = 0
    try {
      $rel = NetGet 'https://api.github.com/repos/GameTechDev/PresentMon/releases/latest' $null 15
      $asset = @($rel.assets | Where-Object { $_.name -match '^PresentMon-[\d\.]+-x64\.exe$' })[0]
      if ($asset) { $url = $asset.browser_download_url; $name = $asset.name; $size = [long]$asset.size }
    } catch {}
    Bail
    # GitHub API는 매장 IP 하나당 시간당 60회 제한 → 실패하면 고정 버전 주소
    if (-not $url) { $name = 'PresentMon-2.6.1-x64.exe'; $url = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.1/' + $name }
    # 이 폴더(공유 폴더면 모든 좌석이 같이 씀)에 먼저, 안 되면(읽기 전용 등) 관리자 전용 폴더에
    foreach ($k in 0, 1) {
      $dir = $(if ($k -eq 0) { $base } else { PmDir })
      if (-not $dir) { continue }
      $dest = Join-Path $dir $name; $tmp = ('{0}.{1}.tmp' -f $dest, $PID)
      try {
        [void](NetGet $url $tmp 90)
        $len = (Get-Item -LiteralPath $tmp -ErrorAction Stop).Length
        if ($size -and $len -ne $size) { throw 'size' }
        if ($len -lt 100000) { throw 'small' }
        Move-Item -LiteralPath $tmp -Destination $dest -Force -ErrorAction Stop; $pm = $dest; break
      } catch { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
      Bail
    }
    if (-not $pm) {
      Say '  내려받지 못했어요. https://github.com/GameTechDev/PresentMon/releases 에서' Red
      Say '  PresentMon-버전-x64.exe 를 받아 이 폴더에 넣으면 FPS도 잴 수 있어요. (이번에는 FPS 없이 진행)' Red
      $pmNote = 'FPS 측정 도구(PresentMon)를 내려받지 못함 - 인터넷 연결을 확인하거나 이 폴더에 PresentMon-버전-x64.exe 를 넣으세요'
    }
  }
}
if ($pm) {
  # 인터넷에서 받은 표시(Zone.Identifier) 지우기
  try { Unblock-File -LiteralPath $pm -ErrorAction Stop } catch {}
  # 이 PresentMon 이 아는 옵션 확인(-h 도움말, 버전마다 다름): 새 버전(2.x)은 결과를 표준 출력으로 내보내 측정 중에도 읽을 수 있음
  $hp = RunQuiet $pm '-h' 8000
  $pmHelp = [string]$hp.out + [string]$hp.err
  $pmStdout = ($pmHelp -match 'output_stdout' -and $pmHelp -match 'qpc_time')
  $pmQpc = ($pmHelp -match 'qpc_time')
}
# 이 프로그램 전용 PresentMon 세션 멈추기(PresentMon 이 스스로 정리하고 끝남. 강제로 끈 뒤 남은 세션 정리에도 씀). 2.x -terminate_existing_session, 1.x -terminate_existing
function PmStopSession {
  if (-not $pm) { return }
  if ($pmHelp -match 'terminate_existing_session') { [void](RunQuiet $pm '-terminate_existing_session -session_name pcbang_game' 8000) }
  elseif ($pmHelp -match 'terminate_existing') { [void](RunQuiet $pm '-terminate_existing -session_name pcbang_game' 8000) }
}

# ---------- nvidia-smi ----------
$smi = $null
foreach ($cand in @((Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue).Source, "$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe")) {
  if ($cand -and (Test-Path $cand)) { $smi = $cand; break }
}
$nvInfo = $null; $rsnField = $null
if ($smi) {
  if ($gui) { SetProgress '준비 중...' 0 '그래픽카드 정보를 읽고 있어요.' }
  # 그래픽카드 고정 정보(이름·드라이버·VRAM 총량·전력 한도·PCIe 최대)
  try {
    $r = RunQuiet $smi '-i 0 --query-gpu=name,driver_version,memory.total,power.limit,pcie.link.gen.max,pcie.link.width.max --format=csv,noheader,nounits' 8000
    $si = @(([string]$r.out) -split "`r?`n" | Where-Object { $_.Trim() })
    if ($r.code -eq 0 -and $si.Count) { $sf = @(([string]$si[0]).Split(',') | ForEach-Object { $_.Trim() }); if ($sf.Count -ge 6) { $nvInfo = @{ name = $sf[0]; driver = $sf[1]; vramTotal = $sf[2]; powerLimit = $sf[3]; pcieGenMax = $sf[4]; pcieWidthMax = $sf[5] } } }
  } catch {}
  # 클럭 제한 이유: 새 드라이버는 clocks_event_reasons, 옛 드라이버는 clocks_throttle_reasons (없는 이름을 넣으면 전체 기록이 실패하므로 먼저 확인)
  foreach ($cand in @('clocks_event_reasons.active', 'clocks_throttle_reasons.active')) {
    try { $r = RunQuiet $smi ('-i 0 --query-gpu=' + $cand + ' --format=csv,noheader') 8000; if ($r.code -eq 0 -and ([string]$r.out) -match '0x[0-9a-fA-F]+') { $rsnField = $cand; break } } catch {}
  }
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
Log ('측정 도구: PresentMon {0} · nvidia-smi {1} · 게이트웨이 {2}' -f $(if ($pm) { '{0} ({1})' -f $pm, $(if ($pmStdout) { '실시간 표준 출력' } else { '결과 파일' }) } else { '없음 - ' + $pmNote }), $(if ($smi) { '{0} ({1})' -f $smi, $(if ($nvInfo) { '{0}, 드라이버 {1}' -f $nvInfo.name, $nvInfo.driver } else { '정보 못 읽음' }) } else { '없음' }), (LogV $gateway))
Bail

# ---------- 측정 준비 ----------
$pmCsv = Join-Path $env:TEMP ("pcbang_pm_{0}.csv" -f $PID)
$pmErr = Join-Path $env:TEMP ("pcbang_pm_{0}.err" -f $PID)
$pmOut = Join-Path $env:TEMP ("pcbang_pm_{0}.out" -f $PID)
$nvCsv = Join-Path $env:TEMP ("pcbang_nv_{0}.csv" -f $PID)
$nvOut = Join-Path $env:TEMP ("pcbang_nv_{0}.out" -f $PID)
$nvErr = Join-Path $env:TEMP ("pcbang_nv_{0}.err" -f $PID)
$tmpFiles = @($pmCsv, $pmErr, $pmOut, $nvCsv, $nvOut, $nvErr)
Remove-Item -LiteralPath $tmpFiles -Force -ErrorAction SilentlyContinue
# 지난 실행이 Ctrl+C·강제 종료로 남긴 측정 임시 파일(FPS 기록은 수백 MB 일 수 있음). 한 번에 하나만 실행되므로 다른 실행이 쓰는 중일 수 없음
try { Get-ChildItem -LiteralPath $env:TEMP -Filter 'pcbang_*' -File -ErrorAction Stop | Where-Object { $_.Name -match '^pcbang_(pm|nv)_\d+\.(csv|err|out)$' } | Remove-Item -Force -ErrorAction SilentlyContinue } catch {}
$script:measDone = $false
$pmProc = $null; $nvProc = $null; $script:pmQ0 = $null
# 측정 시작 순간의 QPC(PresentMon 프레임 시각과 같은 시계): 이 순간부터 $Seconds 초 안의 프레임만 계산
$qpc0 = [System.Diagnostics.Stopwatch]::GetTimestamp(); $qpcF = [double][System.Diagnostics.Stopwatch]::Frequency
$pmPre = $Delay + 120
# 멈출 때까지(콘솔): 이 창에서 Enter·Esc·Q·스페이스를 눌렀는지(쌓인 키는 모두 읽어 비움). 키를 못 읽는 창(입력 리디렉션)이면 다시 묻지 않음
$script:keyOk = $true
function StopKey {
  if (-not $script:keyOk) { return $false }
  $hit = $false
  try { while ([Console]::KeyAvailable) { $k = [Console]::ReadKey($true); if (@('Enter', 'Escape', 'Q', 'Spacebar') -contains [string]$k.Key) { $hit = $true } } } catch { $script:keyOk = $false }
  return $hit
}
# 멈출 때까지: FPS 기록 파일(PresentMon 출력, 1시간에 수백 MB)이 임시 폴더를 너무 많이 차지하는지(노하드 쓰기 캐시·작은 램 디스크 보호).
#  기록 파일이 측정 시작 때 남은 공간의 절반(64MB~1GB)을 넘었거나, 남은 공간이 128MB 아래로 떨어졌고 측정 시작 뒤로 64MB 넘게 줄었으면 끝냄
#  (처음부터 남은 공간이 적은 PC 라고 바로 끝내지 않게 이번 측정이 쓴 양으로 봄)
function TmpFree { try { $d = New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($env:TEMP))); if ($d.IsReady) { return [double]$d.AvailableFreeSpace } } catch {}; return $null }
$script:tmpFree0 = $null
function TmpLow {
  $len = 0.0; try { $len = [double](Get-Item -LiteralPath $pmCsv -ErrorAction Stop).Length } catch {}
  # [math]::Min(1GB, …)처럼 정수 상수가 앞이면 Int32 로 바꾸다 2GB 넘는 값에서 오류가 나므로 실수로
  $lim = [double]1GB; if ($null -ne $script:tmpFree0) { $lim = [math]::Min([double]1GB, [math]::Max([double]64MB, $script:tmpFree0 / 2)) }
  if ($len -gt $lim) { return $true }
  $fr = TmpFree
  return ($null -ne $fr -and $null -ne $script:tmpFree0 -and $fr -lt 128MB -and $script:tmpFree0 - $fr -gt 64MB)
}
# 저장 장치 응답 시간(ms): 물리 디스크마다 지난번 조회 뒤 끝난 읽기·쓰기 한 번에 걸린 평균 시간을 구해 가장 느린 값(성능 카운터 원시 값의 차이).
#  디스크마다 보는 이유: 노하드는 시스템·게임 디스크가 따로인 경우가 많아, 모든 디스크 합(_Total)이면 한 디스크가 멈춘 것이 다른 디스크의 빠른 읽기에 묻힘.
#  카운터가 32비트라 넘치면 되돌려 계산. 평소 SSD 1ms 안팎·노하드 수 ms, 저장 장치나 노하드 서버가 잠깐 멈추면 수백 ms로 튐.
#  그동안 끝난 읽기·쓰기가 없는데 기다리는 것이 계속 있었으면 멈춘 것 → 지난 조회부터 지금까지(ms), 하는 일이 없던 디스크는 뺌.
#  빼는 저장 장치(USB 메모리·카드 리더 - $script:dkSkip 의 디스크 번호)도 뺌. 처음 부를 때·모든 디스크가 쉬었거나 말이 안 되는 값뿐이면 $null
$script:dkPrev = @{}; $script:dkSkip = @{}
function DiskLat {
  $rows = @(Get-CimInstance Win32_PerfRawData_PerfDisk_PhysicalDisk -OperationTimeoutSec 2 -ErrorAction Stop)
  $best = $null; $now = @{}
  foreach ($r in $rows) {
    $nm = [string]$r.Name; if (-not $nm -or $nm -eq '_Total') { continue }
    if ($nm -match '^(\d+)' -and $script:dkSkip.ContainsKey([int]$matches[1])) { continue }
    $c = [double]$r.AvgDisksecPerTransfer; $n = [double]$r.AvgDisksecPerTransfer_Base; $f = [double]$r.Frequency_PerfTime; $ts = [double]$r.Timestamp_PerfTime; $q = [double]$r.CurrentDiskQueueLength
    $now[$nm] = @($c, $n, $ts, $q)
    $p = $script:dkPrev[$nm]
    if (-not $p -or $f -le 0) { continue }
    $dc = $c - $p[0]; $dn = $n - $p[1]
    if ($dc -lt 0) { $dc += 4294967296 }
    if ($dn -lt 0) { $dn += 4294967296 }
    $v = $null
    if ($dn -gt 0) { $v = $dc / $f / $dn * 1000 }
    elseif ($p[3] -gt 0 -and $q -gt 0 -and $ts -gt $p[2]) { $v = ($ts - $p[2]) / $f * 1000 }
    if ($null -ne $v -and $v -le 60000 -and ($null -eq $best -or $v -gt $best)) { $best = $v }
  }
  $script:dkPrev = $now
  if ($null -eq $best) { return $null }
  return [math]::Round($best, 1)
}
# 측정 중 윈도우 이벤트(시스템·응용 프로그램 로그의 경고·오류) 중 게임 멈춤·끊김과 관련된 것만 종류로 나눔(나머지는 버림):
#  drv 그래픽 드라이버 응답 중지·오류, iscsi 노하드(iSCSI) 연결, disk 저장 장치·파일 시스템, whea 하드웨어 오류 보고, cpu 펌웨어(바이오스)의 CPU 속도 제한,
#  mem 메모리(가상 메모리) 부족, nic 랜카드 끊김·재설정, app 프로그램 응답 없음·오류 종료
function EvKind($p, $id) {
  if (($p -eq 'Display' -and $id -eq 4101) -or $p -match '^(nvlddmkm|amdkmdag|amdkmdap|amdwddmg|igfx\w*|igdkmd\w*)$') { return 'drv' }
  if ($p -match '^(iScsiPrt|MSiSCSI)$') { return 'iscsi' }
  if ($p -match '^(disk|Ntfs|Microsoft-Windows-Ntfs|storahci|stornvme|storport|iaStor\w*|nvme\w*|secnvme)$') { return 'disk' }
  if ($p -eq 'Microsoft-Windows-WHEA-Logger') { return 'whea' }
  if ($p -eq 'Microsoft-Windows-Kernel-Processor-Power' -and $id -eq 37) { return 'cpu' }
  if ($p -eq 'Microsoft-Windows-Resource-Exhaustion-Detector') { return 'mem' }
  if ($p -match '^(e1\w*express|e2f\w*|rt\w*x64|ixgb\w*|b57nd60a|Netwtw\d+|Microsoft-Windows-NDIS)$') { return 'nic' }
  if ($p -eq 'Application Hang' -or $p -eq 'Application Error') { return 'app' }
  return $null
}
# 윈도우 이벤트 로그 읽기: 측정 시간(앞 1초~끝 5초 뒤) 안의 경고·오류·위험만 오래된 것부터, 로그마다 2만 개까지 훑어 게임 멈춤 관련(EvKind)만 남김.
#  내용 글은 느려서 원본·번호마다 글을 얻을 때까지 3개만 읽음(글을 못 만드는 이벤트가 있어도 그 이벤트만 글 없이 넘어감). 저장 장치(disk) 이벤트는 디스크 이름도
#  (빼는 저장 장치 - USB 메모리·카드 리더 - 의 것은 여기서 버려 글 읽기를 쓰지 않음). 프로그램 응답 없음·오류 종료는 프로그램 이름(첫 값)별로 따로 글을 읽음.
#  이벤트 로그 서비스가 늦게 답해도 창이 멈추지 않게 따로 돌리고 15초까지만 기다림(그때까지 읽은 것은 씀).
#  결과: 두 로그 다 못 열면(서비스 꺼짐 등) $null, 아니면 @{ list = 이벤트 목록; ok = 끝까지 읽은 로그 수(2 보다 작으면 일부만 읽음) }
$evScript = {
  param($f, $t, $kindSrc, $res, $dkSkip)
  $kind = [scriptblock]::Create($kindSrc)
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $xp = "*[System[(Level=1 or Level=2 or Level=3) and TimeCreated[@SystemTime>='{0}' and @SystemTime<='{1}']]]" -f $f.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", $inv), $t.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", $inv)
  foreach ($ln in @('System', 'Application')) {
    $rd = $null
    try { $rd = New-Object System.Diagnostics.Eventing.Reader.EventLogReader((New-Object System.Diagnostics.Eventing.Reader.EventLogQuery($ln, [System.Diagnostics.Eventing.Reader.PathType]::LogName, $xp))) } catch { continue }
    [void]$res.Add('open')
    $tries = @{}; $n = 0; $done = $false
    try {
      while ($n -lt 20000) {
        $e = $null
        try { $e = $rd.ReadEvent([TimeSpan]::FromSeconds(10)) } catch { break }
        if ($null -eq $e) { $done = $true; break }
        $n++
        try {
          $p = [string]$e.ProviderName; $id = [int]$e.Id
          if (& $kind $p $id) {
            $m = $null; $dev = $null; $exe = $null; $di = $null
            if ($p -eq 'disk') { try { $dev = [string]$e.Properties[0].Value } catch {}; if ($dev -match '\\Harddisk(\d+)\\') { $di = [int]$matches[1] } elseif ($dev -match '^\d+$') { $di = [int]$dev } }
            if ($p -eq 'Application Hang' -or $p -eq 'Application Error') { try { $x = ([string]$e.Properties[0].Value).Trim(); if ($x -match '^[^\\/:*?"<>|\x00-\x1f]{1,80}\.exe$') { $exe = $x } } catch {} }
            if ($null -eq $di -or @($dkSkip) -notcontains $di) {
              $key = $p + '|' + $id + '|' + ([string]$exe).ToLowerInvariant()
              if (-not $tries.ContainsKey($key)) { $tries[$key] = 0 }
              if ($tries[$key] -ge 0 -and $tries[$key] -lt 3) { $tries[$key]++; try { $m = [string]$e.FormatDescription() } catch {}; if ($m -and $m.Trim()) { $tries[$key] = -1 } }
              [void]$res.Add([pscustomobject]@{ p = $p; id = $id; lv = [int]$e.Level; tc = $e.TimeCreated; msg = $m; dev = $dev; exe = $exe })
            }
          }
        } catch {} finally { try { $e.Dispose() } catch {} }
      }
    } finally { try { $rd.Dispose() } catch {} }
    if ($done) { [void]$res.Add('ok') }
  }
}
function EvRead($from, $to) {
  $ps = $null; $res = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
  try {
    $ps = [powershell]::Create()
    [void]$ps.AddScript($evScript.ToString()).AddArgument($from).AddArgument($to).AddArgument(${function:EvKind}.ToString()).AddArgument($res).AddArgument([int[]]@($script:dkSkip.Keys))
    $h = $ps.BeginInvoke(); $w = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $h.IsCompleted -and $w.Elapsed.TotalSeconds -lt 15) { Pump 100 }
    # 시간 안에 안 끝나면 멈추라고만 하고 기다리지 않음(Dispose 는 끝날 때까지 기다림). 그때까지 읽은 것은 씀(끝까지 읽은 로그로 안 셈)
    if (-not $h.IsCompleted) { try { [void]$ps.BeginStop($null, $null) } catch {}; $ps = $null }
    $r = @($res.ToArray())
    if (-not @($r | Where-Object { $_ -is [string] -and $_ -eq 'open' }).Count) { return $null }
    return @{ list = @($r | Where-Object { $_ -isnot [string] }); ok = @($r | Where-Object { $_ -is [string] -and $_ -eq 'ok' }).Count }
  } catch { return $null } finally { if ($ps) { try { $ps.Dispose() } catch {} } }
}
function StartPM {
  # PresentMon 1.x~2.x 모두 -옵션 형식을 받음. 다른 프로그램 세션을 건드리지 않게 전용 세션 이름 사용.
  # 2.x: 결과를 표준 출력(이 프로그램이 정한 파일)으로 받아 측정 중에도 읽음(-output_file 은 PresentMon 이 파일을 잠가 측정이 끝나야 읽힘).
  #      대기 시간부터 켜 둬서 게임이 잡혔는지 미리 보여 주고, 측정 시간의 프레임은 시각(QPC)으로 골라냄. 끝은 이 프로그램이 세션을 멈춰서 냄
  # 1.x: 측정 시작에 켜고 -timed 로 끝남
  # 이 콘솔에서 창 없이 실행(-NoNewWindow): 탐색기 방식(ShellExecute)처럼 '인터넷에서 받은 파일' 보안 경고 창이 게임 중에 뜨지 않음
  if ($pmStdout) { $a = @('-output_stdout', '-qpc_time', '-timed', ($Delay + $Seconds + 30)); $so = $pmCsv }
  else { $a = @('-output_file', ('"{0}"' -f $pmCsv)); if ($pmQpc) { $a += '-qpc_time' }; $a += @('-timed', ($Seconds + 1)); $so = $pmOut }
  $a += @('-terminate_after_timed', '-session_name', 'pcbang_game', '-stop_existing_session')
  # 옛 PresentMon 의 시각(PresentMon 시작부터 초)을 측정 시작과 맞추려고 켜는 순간을 적어 둠
  $script:pmQ0 = [System.Diagnostics.Stopwatch]::GetTimestamp()
  try { $script:pmProc = Start-Process -FilePath $pm -ArgumentList $a -NoNewWindow -RedirectStandardOutput $so -RedirectStandardError $pmErr -PassThru -ErrorAction Stop } catch { $script:pmProc = $null; $script:pmNote = 'PresentMon 을 실행하지 못함(백신·보안 프로그램이 막았는지 확인)' }
  # 끝난 뒤 종료 코드를 읽으려면 핸들을 미리 잡아 둬야 함(PowerShell 5.1)
  if ($script:pmProc) { try { $null = $script:pmProc.Handle } catch {}; Bind $script:pmProc }
}
# 실시간 FPS: PresentMon 이 쓰고 있는 결과에서 새로 쓰인 줄만 읽어 지난 1초 남짓의 FPS 계산(파일은 공유 모드로 열어 PresentMon 을 방해하지 않음)
$script:lvPos = 0; $script:lvBuf = ''; $script:lvIx = $null; $script:lvDec = $null; $script:lvT = $null
function LiveFps {
  if (-not $pmProc -or -not $pmStdout) { return $null }
  $fs = $null; $rd = 0; $buf = $null
  try {
    $fs = [System.IO.File]::Open($pmCsv, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
    if ($fs.Length -le $script:lvPos) { return $null }
    [void]$fs.Seek($script:lvPos, [System.IO.SeekOrigin]::Begin)
    $len = [int][math]::Min(4194304, $fs.Length - $script:lvPos)
    $buf = New-Object byte[] $len; $rd = $fs.Read($buf, 0, $len)
  } catch { return $null } finally { if ($fs) { $fs.Close() } }
  if ($rd -le 0) { return $null }
  $st = 0
  if ($null -eq $script:lvDec) {
    # 표준 출력을 파일로 받으면 PresentMon 이 UTF-16(맨 앞 FF FE)으로 씀
    if ($rd -lt 2) { return $null }
    if ($buf[0] -eq 0xFF -and $buf[1] -eq 0xFE) { $script:lvDec = [System.Text.Encoding]::Unicode.GetDecoder(); $st = 2 } else { $script:lvDec = [System.Text.Encoding]::UTF8.GetDecoder() }
  }
  $script:lvPos += $rd
  $ch = New-Object char[] ($script:lvDec.GetCharCount($buf, $st, $rd - $st)); [void]$script:lvDec.GetChars($buf, $st, $rd - $st, $ch, 0)
  $lines = ($script:lvBuf + (New-Object string (,$ch))).Split([char]10)
  $script:lvBuf = $lines[$lines.Length - 1]
  $inv = [Globalization.CultureInfo]::InvariantCulture; $flt = [Globalization.NumberStyles]::Float
  $cnt = @{}; $sum = @{}
  for ($k = 0; $k -lt $lines.Length - 1; $k++) {
    $ln = $lines[$k].TrimEnd([char]13)
    if (-not $script:lvIx) {
      $h = $ln.TrimStart([char]0xFEFF).Split(','); $ix = @{}; for ($j = 0; $j -lt $h.Length; $j++) { $ix[$h[$j].Trim().ToLowerInvariant()] = $j }
      # 프레임 시간 열(버전마다 이름이 다름 - 2.0 은 CPUBusy+CPUWait), 시각 열(QPC - 2.4+ TimeInQPC·1.6~1.10 QPCTime 은 프레임이 끝난 때, 2.0~2.3 CPUStartQPC 는 시작한 때)
      $iF = $null; foreach ($cn in @('msbetweenpresents', 'frametime', 'msbetweenappstart')) { if ($ix.ContainsKey($cn)) { $iF = $ix[$cn]; break } }
      $iF2 = $null; if ($null -eq $iF -and $ix.ContainsKey('cpubusy') -and $ix.ContainsKey('cpuwait')) { $iF = $ix['cpubusy']; $iF2 = $ix['cpuwait'] }
      # 읽을 수 없는 형식이면 그렇다고만 적어 둠(다음 줄을 머리글로 잘못 읽지 않게)
      if ($null -eq $iF -or -not $ix.ContainsKey('application')) { $script:lvIx = @{ bad = $true }; return $null }
      $iT = $null; $tS = $false; foreach ($cn in @('timeinqpc', 'qpctime', 'cpustartqpc')) { if ($ix.ContainsKey($cn)) { $iT = $ix[$cn]; $tS = ($cn -eq 'cpustartqpc'); break } }
      $script:lvIx = @{ app = $ix['application']; pid = $ix['processid']; ft = $iF; ft2 = $iF2; t = $iT; ts = $tS }; continue
    }
    $L = $script:lvIx; if ($L.bad) { return $null }
    $f = $ln.Split(',')
    $v = 0.0; $vOk = ($f.Length -gt $L.ft -and [double]::TryParse($f[$L.ft], $flt, $inv, [ref]$v))
    if ($vOk -and $null -ne $L.ft2) { $v2 = 0.0; $vOk = ($f.Length -gt $L.ft2 -and [double]::TryParse($f[$L.ft2], $flt, $inv, [ref]$v2)); $v += $v2 }
    # 기록된 마지막 프레임이 끝난 시각(측정이 끝난 뒤 마지막 1초까지 다 기록됐는지 보는 데 씀 - 시작한 때 열이면 프레임 시간을 더함)
    if ($null -ne $L.t -and $f.Length -gt $L.t -and ($vOk -or -not $L.ts)) { $q = [long]0; if ([long]::TryParse($f[$L.t], [ref]$q)) { if ($L.ts) { $q += [long]($v * $qpcF / 1000) }; if ($null -eq $script:lvT -or $q -gt $script:lvT) { $script:lvT = $q } } }
    if (-not $vOk -or $v -le 0 -or $v -gt 5000) { continue }
    $key = $f[$L.app] + '|' + $f[$L.pid]
    if ($cnt.ContainsKey($key)) { $cnt[$key]++; $sum[$key] += $v } else { $cnt[$key] = 1; $sum[$key] = $v }
  }
  $best = $null
  foreach ($key in $cnt.Keys) { if ((($key -split '\|')[0] -replace '\.exe$', '') -match $skipRx) { continue }; if (-not $best -or $cnt[$key] -gt $cnt[$best]) { $best = $key } }
  if (-not $best -or $sum[$best] -le 0) { return $null }
  return @{ fps = [int][math]::Round($cnt[$best] * 1000.0 / $sum[$best]); app = ($best -split '\|')[0] }
}

try {
  if ($pm -and $pmStdout) { StartPM }
  # 성능 카운터 첫 조회는 몇 초 걸릴 수 있어 대기 시간 동안 따로 미리 해 둠(창이 멈추지 않게)
  $warm = $null; $warmH = $null
  try { $warm = [powershell]::Create(); [void]$warm.AddScript('try { $null = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor; $null = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -Filter "Name LIKE ''%engtype_3D%''"; $null = Get-CimInstance Win32_PerfRawData_PerfProc_Process; $null = Get-CimInstance Win32_PerfRawData_PerfDisk_PhysicalDisk } catch {}'); $warmH = $warm.BeginInvoke() } catch { $warm = $null }

  # ---------- 대기 ----------
  $script:stage = 'count'
  Log ('시작 전 대기 {0}초' -f $Delay)
  Say ''
  if ($untilStop) {
    Say ("게임을 켜고 실제로 플레이하세요. {0}초 뒤에 측정을 시작해서 끝낼 때까지 기록해요(최대 {1}분)." -f $Delay, [int]($untilMax / 60)) Green
    if ($gui) { Say '게임을 다 했으면 진행 창의 [측정 끝내기]를 누르세요. 그때까지 기록으로 결과를 내요.' } else { Say '게임을 다 했으면 이 창에서 Enter를 누르세요. 그때까지 기록으로 결과를 내요.' }
  } else { Say ("게임을 켜고 실제로 플레이하세요. {0}초 뒤에 측정을 시작해서 {1}초 동안 기록해요." -f $Delay, $Seconds) Green }
  Say '시작·끝날 때 "삑" 소리가 나요. 측정 중에는 게임만 하세요(이 창은 그대로 두세요).'
  for ($i = $Delay; $i -gt 0; $i--) {
    $lv = $null; try { $lv = LiveFps } catch {}
    $ftx = ''; if ($lv) { $ftx = (' · 지금 {0}fps ({1})' -f $lv.fps, $lv.app) }
    Write-Host -NoNewline ("`r  시작까지 {0,3}초{1}      " -f $i, $ftx)
    if ($gui) {
      $lt = $(if ($untilStop) { '측정이 시작되면 게임만 하고, 다 했으면 [측정 끝내기]를 누르세요.' } else { '측정이 시작되면 게임만 하세요.' })
      if ($lv) { $lt = ('FPS 측정 준비 끝: 지금 {0}fps ({1})' -f $lv.fps, $lv.app) + "`r`n" + $lt }
      elseif ($pmProc -and $pmProc.HasExited) { $lt = 'FPS 측정 도구(PresentMon)가 꺼져서 FPS 없이 기록해요.' + "`r`n" + $lt }
      elseif (-not $pm -or ($pmStdout -and -not $pmProc)) { $lt = 'FPS 측정 안 함' + $(if ($pmNote) { ' - ' + $pmNote } else { '' }) }
      elseif ($pmProc -and $i -le $Delay - 3) { $lt = '게임 화면을 아직 못 찾았어요 - 게임을 켜고 플레이 화면으로 들어가세요.' + "`r`n" + $lt }
      SetProgress ('시작까지 {0}초 - 게임을 켜고 플레이하세요' -f $i) (($Delay - $i) * 100 / $Delay) $lt; GuiPump 1000
    } else { Start-Sleep -Seconds 1 }
    Bail
  }
  if ($warm) { $w = [System.Diagnostics.Stopwatch]::StartNew(); while (-not $warmH.IsCompleted -and $w.Elapsed.TotalSeconds -lt 10) { Pump 100; Bail }; if ($warmH.IsCompleted) { try { $warm.Dispose() } catch {} } }
  # 빼는 저장 장치(USB 메모리·카드 리더)의 디스크 번호: 저장 장치 응답·이벤트에서 뺌(게임과 상관없음)
  try { foreach ($dd in @(Get-CimInstance Win32_DiskDrive -OperationTimeoutSec 3 -ErrorAction Stop)) { if ([string]$dd.InterfaceType -eq 'USB' -or [string]$dd.MediaType -match 'Removable') { $script:dkSkip[[int]$dd.Index] = 1 } } } catch {}
  # 저장 장치 응답 시간의 첫 기준값(측정 첫 초부터 값이 나오게)
  try { [void](DiskLat) } catch {}
  # 측정 동안 CPU를 쓴 다른 프로그램을 찾으려고 측정 직전의 프로세스별 CPU 시간을 기록
  $procA = $null; try { $procA = ProcRaw; if (-not $procA.m.Count -or $procA.ts -le 0) { $procA = $null } } catch { $procA = $null }
  $procGA = $null; try { $procGA = ProcGp; if (-not $procGA.m.Count) { $procGA = $null } } catch { $procGA = $null }

  # ---------- 측정 ----------
  $script:stage = 'measure'
  if ($gui -and $script:pCancel) {
    try {
      if ($untilStop) {
        $script:pCancel.Text = '측정 끝내기'; $script:pCancel.SetBounds(322, 186, 120, 34)
        $script:pHint.Text = ('게임을 다 했으면 [측정 끝내기]를 누르세요(최대 {0}분).' -f [int]($untilMax / 60))
        $script:pBar.Style = [System.Windows.Forms.ProgressBarStyle]::Marquee; $script:pBar.MarqueeAnimationSpeed = 40
      } else { $script:pCancel.Text = '멈추기' }
    } catch {}
  }
  # 멈출 때까지(콘솔): 측정 전에 눌러 둔 키는 버림
  if ($untilStop -and -not $gui) { [void](StopKey) }
  Write-Host ''
  try { [Console]::Beep(880, 250) } catch {}
  $stamp = Get-Date
  Log '측정 시작 - 1초마다: 경과 초 · CPU % · 가장 바쁜 코어 % · 그래픽 % · 메모리 % · 저장 장치 응답 ms · 핑 ms(게이트웨이/외부/게임 서버, -1 = 손실) · CPU 클럭 MHz · 맨 앞 창 프로세스 번호 · 실시간 FPS'
  if ($pm -and -not $pmStdout) { StartPM }
  if ($smi) {
    $q = 'temperature.gpu,utilization.gpu,clocks.sm,power.draw,fan.speed,memory.used,clocks.mem,pstate'
    if ($rsnField) { $q += ',' + $rsnField }
    try { $nvProc = Start-Process -FilePath $smi -ArgumentList @('-i', '0', ('--query-gpu=' + $q), '--format=csv,noheader,nounits', '-l', '1', '-f', ('"{0}"' -f $nvCsv)) -NoNewWindow -RedirectStandardOutput $nvOut -RedirectStandardError $nvErr -PassThru -ErrorAction Stop; Bind $nvProc } catch { $nvProc = $null }
  }
  $tl = New-Object System.Collections.ArrayList
  # 그래픽을 쓴 프로세스별 사용률 합과 이름(처음 볼 때 적어 둠 - 멈출 때까지에서 한 판을 다 하고 끝내면 게임이 이미 꺼져 있어 끝난 뒤에는 이름을 못 읽음)
  $gpuByPid = @{}; $gpuPn = @{}
  # 영상 인코더(녹화·방송)를 쓴 프로그램별 사용률 합, 게임 중 화면 모드 읽은 값
  $encByPid = @{}; $encN = 0; $dispRd = New-Object System.Collections.ArrayList
  $gameSrv = $null
  $pingGw = New-Object System.Net.NetworkInformation.Ping; $pingEx = New-Object System.Net.NetworkInformation.Ping; $pingGs = New-Object System.Net.NetworkInformation.Ping
  $qpc0 = [System.Diagnostics.Stopwatch]::GetTimestamp()
  $swAll = [System.Diagnostics.Stopwatch]::StartNew(); $evT0 = Get-Date
  FgWStart
  if ($untilStop) { $script:tmpFree0 = TmpFree }
  $liveMin = $null
  for ($sec = 0; $sec -lt $Seconds; $sec++) {
    if ($script:abort -or $script:finish) { break }
    $pgGw = $null; $pgEx = $null; $pgGs = $null
    try { if ($gateway) { $pgGw = $pingGw.SendPingAsync($gateway, 900) } } catch {}
    try { $pgEx = $pingEx.SendPingAsync($extHost, 900) } catch {}
    try { if ($gameSrv) { $pgGs = $pingGs.SendPingAsync($gameSrv, 900) } } catch {}
    $smp = [ordered]@{ t = [math]::Round($swAll.Elapsed.TotalSeconds, 1); cpu = $null; core = $null; gpu = $null; mem = $null; gw = $null; ext = $null; gs = $null; clk = $null; dlat = $null; fg = (FgPid) }
    # 게임 중 화면 모드: 5초마다(지금 모드만 읽어 가벼움). 그때 맨 앞 창의 주인과 같이 기록해 게임 화면일 때 읽은 값을 고름
    if (($sec % 5) -eq 4) { $dm = DispCur; if ($dm) { $dm.fg = $smp.fg; $dm.sec = $sec; [void]$dispRd.Add($dm) } }
    try {
      $cp = @(Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -OperationTimeoutSec 2)
      $tot = $cp | Where-Object { $_.Name -eq '_Total' } | Select-Object -First 1
      if ($tot) { $smp.cpu = [int]$tot.PercentProcessorTime }
      $cores = @($cp | Where-Object { $_.Name -ne '_Total' } | ForEach-Object { [int]$_.PercentProcessorTime })
      if ($cores.Count) { $smp.core = ($cores | Measure-Object -Maximum).Maximum }
    } catch {}
    try {
      $eng = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -Filter "Name LIKE '%engtype_3D%' OR Name LIKE '%engtype_VideoEncode%'" -OperationTimeoutSec 2)
      if ($eng.Count) { $encN++ }
      $byEng = @{}
      foreach ($e in $eng) {
        $u = [double]$e.UtilizationPercentage
        # 영상 인코더(녹화·방송: 인스턴트 리플레이·OBS·디스코드 방송)는 프로그램별로 따로 모음(그래픽 사용률·게임 찾기에는 안 씀)
        if ($e.Name -match 'engtype_VideoEncode') { if ($u -gt 0 -and $e.Name -match '^pid_(\d+)_') { $k = [int]$matches[1]; if ($encByPid.ContainsKey($k)) { $encByPid[$k] += $u } else { $encByPid[$k] = $u } }; continue }
        $ek = ($e.Name -replace '^pid_\d+_', ''); if ($byEng.ContainsKey($ek)) { $byEng[$ek] += $u } else { $byEng[$ek] = $u }
        if ($u -gt 0 -and $e.Name -match '^pid_(\d+)_') { $k = [int]$matches[1]; if ($gpuByPid.ContainsKey($k)) { $gpuByPid[$k] += $u } else { $gpuByPid[$k] = $u; try { $gpuPn[$k] = (Get-Process -Id $k -ErrorAction Stop).ProcessName } catch {} } }
      }
      if ($byEng.Count) { $smp.gpu = [int][math]::Min(100, ($byEng.Values | Measure-Object -Maximum).Maximum) }
    } catch {}
    # CPU 실제 클럭(MHz) = 기본 클럭 × 성능% (관리자 권한 없이 읽는 성능 카운터)
    try { $pi = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -OperationTimeoutSec 2; if ($pi -and $pi.ProcessorFrequency) { $smp.clk = [int]([double]$pi.ProcessorFrequency * [double]$pi.PercentProcessorPerformance / 100) } } catch {}
    try { $os = Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 2; $smp.mem = [int](100 - [double]$os.FreePhysicalMemory / [double]$os.TotalVisibleMemorySize * 100) } catch {}
    try { $smp.dlat = DiskLat } catch {}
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
    $tTxt = $(if ($untilStop) { '경과 {0,5}{1}' -f (Mmss $tl.Count), $(if ($gui) { '' } else { '(Enter로 끝)' }) } else { '남은 {0,3}초' -f $left })
    Write-Host -NoNewline ("`r  {0} | FPS {5,4} | CPU {1,3}% | 그래픽 {2,3}% | 메모리 {3,3}% | 게이트웨이 {4}      " -f $tTxt, $smp.cpu, $smp.gpu, $smp.mem, $pingTxt, $fpsTxt)
    Log ('{0,6:0.0}초 CPU {1} 코어 {2} 그래픽 {3} 메모리 {4} 저장 {5}ms 핑 {6}/{7}/{8} 클럭 {9} 앞 {10} FPS {11}' -f [double]$smp.t, (LogV $smp.cpu), (LogV $smp.core), (LogV $smp.gpu), (LogV $smp.mem), (LogV $smp.dlat), (LogV $smp.gw), (LogV $smp.ext), (LogV $smp.gs), (LogV $smp.clk), (LogV $smp.fg), $(if ($lv) { '{0} {1}' -f $lv.fps, $lv.app } else { '-' }))
    if ($gui) {
      $fl = '실시간 FPS는 이 PresentMon 버전에서 안 나와요(끝나면 계산해요)'
      if ($lv) { $fl = ('실시간 FPS {0}   (가장 낮았던 {1})   {2}' -f $lv.fps, $liveMin, $lv.app) }
      elseif (-not $pmProc) { $fl = 'FPS 측정 안 함'; if ($pmNote) { $fl += ' - ' + $pmNote } }
      elseif ($pmProc.HasExited) { $fl = 'FPS 측정 도구(PresentMon)가 꺼짐 - 사용률·온도·핑만 기록해요' }
      elseif ($pmStdout) { $fl = '실시간 FPS: 게임 화면을 찾는 중(게임을 맨 앞에 두고 플레이하세요)' }
      $ph = $(if ($untilStop) { '측정 중 - {0} 지남' -f (Mmss $tl.Count) } else { '측정 중 - 남은 {0}초' -f $left })
      SetProgress $ph $(if ($untilStop) { 0 } else { ($sec + 1) * 100 / $Seconds }) ("{4}`r`nCPU {0}%   그래픽 {1}%   메모리 {2}%   게이트웨이 핑 {3}" -f $smp.cpu, $smp.gpu, $smp.mem, $pingTxt, $fl)
    }
    $rest = ($sec + 1) * 1000 - [int]$swAll.ElapsedMilliseconds
    if ($rest -gt 0) { if ($gui) { GuiPump $rest } else { Start-Sleep -Milliseconds $rest } }
    elseif ($rest -lt -1500) {
      # 측정이 1.5초 넘게 밀리면(성능 카운터 응답 지연 등) 건너뛴 초를 빈 칸으로 채워 그래프 시간축을 FPS 그래프와 맞춤
      Log ('측정이 {0:0.0}초 밀림 - 성능 카운터·화면 조회가 늦게 끝남(밀린 초는 빈 칸)' -f (-$rest / 1000.0))
      $nsec = [int][math]::Floor($swAll.ElapsedMilliseconds / 1000) - 1
      for ($m = $sec + 1; $m -le $nsec -and $m -lt $Seconds; $m++) { [void]$tl.Add([ordered]@{ t = $m; cpu = $null; core = $null; gpu = $null; mem = $null; gw = $null; ext = $null; gs = $null; clk = $null; dlat = $null; fg = $null }) }
      $sec = $nsec
    }
    if ($untilStop) {
      # 콘솔: Enter 등을 눌렀으면 이번 초까지 재고 끝냄(최소 시간 전이면 알려 주고 계속)
      if (-not $gui -and (StopKey)) {
        if ($tl.Count -ge $minS) { $script:finish = $true; $script:finishWhy = 'user' }
        else { Write-Host ''; Say ('아직 {0}초예요. {1}초 이상 재야 결과가 나와요(그만두려면 Ctrl+C).' -f $tl.Count, $minS) Yellow }
      }
      # 15초마다 FPS 기록 파일 크기·임시 폴더 드라이브의 남은 공간 확인
      if (-not $script:finish -and ($sec % 15) -eq 14 -and $tl.Count -ge $minS -and (TmpLow)) { $script:finish = $true; $script:finishWhy = 'disk' }
    }
  }
  FgWStop
  Write-Host ''
  if ($script:abort) {
    # 측정 중 [멈추기]: 기록은 버림(측정 도구·임시 파일은 아래 finally 에서 정리)
    Say '측정을 멈췄어요. 기록은 저장하지 않았어요.' Yellow
    $script:pfAllowClose = $true; try { if ($script:pf) { $script:pf.Close(); $script:pf.Dispose() } } catch {}
    LogEnd '측정 중 멈춤(기록 버림)'
    exit 0
  }
  # 멈출 때까지: 끝낸 순간까지 잰 시간이 측정 시간(이 시간 안의 프레임·nvidia-smi 기록만 계산)
  if ($untilStop) {
    if (-not $script:finishWhy) { $script:finishWhy = 'cap' }
    $Seconds = [int][math]::Min($tl.Count, $untilMax)
    if ($script:finishWhy -eq 'cap') { Say ('최대 {0}분이 지나 측정을 끝냈어요.' -f [int]($untilMax / 60)) Yellow }
    elseif ($script:finishWhy -eq 'disk') { Say '임시 폴더 공간을 아끼려고 측정을 끝냈어요(FPS 기록 파일이 커져서 - 노하드·램 디스크 보호).' Yellow }
    if ($Seconds -lt $minS) {
      Say ('{0}초밖에 안 돼 결과를 내지 않았어요({1}초 이상 재야 해요).' -f $Seconds, $minS) Yellow
      $script:abort = $true; $script:pfAllowClose = $true; try { if ($script:pf) { $script:pf.Close(); $script:pf.Dispose() } } catch {}
      LogEnd '측정 시간이 짧아 결과 없음'
      exit 0
    }
  }
  $script:stage = 'post'
  Log ('측정 끝: {0}초 기록{1}' -f $tl.Count, $(if ($untilStop) { ' · 멈출 때까지 - ' + (LogV (@{ user = '[측정 끝내기]·Enter'; cap = '최대 시간'; disk = '임시 폴더 공간' })[[string]$script:finishWhy]) } else { '' }))
  # 측정 직후 프로세스별 CPU 시간(측정 직전 값과의 차이 = 측정 동안 쓴 양)
  $procB = $null; if ($procA) { try { $procB = ProcRaw; if (-not $procB.m.Count -or $procB.ts -le $procA.ts) { $procB = $null } } catch { $procB = $null } }
  # 성능 카운터를 직전·직후 중 한 번이라도 못 읽었으면 프로세스 목록으로(측정 직전에 같이 기록해 둔 것과 비교)
  if (-not $procB -and $procGA) { $procA = $procGA; try { $procB = ProcGp; if (-not $procB.m.Count) { $procB = $null } } catch { $procB = $null } }
  if ($gui -and $script:pCancel) { try { $script:pCancel.Enabled = $false; $script:pCancel.Text = '정리 중'; $script:pBar.Style = [System.Windows.Forms.ProgressBarStyle]::Blocks } catch {} }
  try { [Console]::Beep(660, 200); [Console]::Beep(990, 300) } catch {}
  Say '측정 끝. 결과를 정리하는 중...' Yellow
  if ($gui) { SetProgress '측정 끝 - 결과를 정리하는 중...' 100 '' }
  # nvidia-smi 먼저 끔(측정 시간 뒤 기록이 더 쌓이지 않게)
  if ($nvProc) { try { if (-not $nvProc.HasExited) { $nvProc.Kill() } } catch {}; try { [void]$nvProc.WaitForExit(3000) } catch {} }
  $pcieNow = $null
  if ($smi) { try { $r = RunQuiet $smi '-i 0 --query-gpu=pcie.link.gen.current,pcie.link.width.current --format=csv,noheader,nounits' 8000; $pc = @(([string]$r.out) -split "`r?`n" | Where-Object { $_.Trim() }); if ($r.code -eq 0 -and $pc.Count) { $pcf = @(([string]$pc[0]).Split(',') | ForEach-Object { $_.Trim() }); if ($pcf.Count -ge 2) { $pcieNow = @{ gen = $pcf[0]; width = $pcf[1] } } } } catch {} }
  # PresentMon 마무리
  if ($pmProc) {
    if ($pmStdout) {
      # 측정 마지막 순간의 프레임까지 기록되면(최대 4초) 세션을 멈춤 → PresentMon 이 남은 기록을 쓰고 스스로 끝남
      $w = [System.Diagnostics.Stopwatch]::StartNew()
      while (-not $pmProc.HasExited -and $w.Elapsed.TotalSeconds -lt 4) {
        try { [void](LiveFps) } catch {}
        if ($null -ne $script:lvT -and ($script:lvT - $qpc0) / $qpcF -ge $Seconds) { break }
        Pump 100
      }
      if (-not $pmProc.HasExited) { PmStopSession }
    }
    # 결과 파일 방식(옛 PresentMon)은 -timed 로 스스로 끝남. 멈출 때까지는 최대 시간으로 켜 뒀으므로 마지막 프레임이 써질 2초만 기다리고 끔
    $w = [System.Diagnostics.Stopwatch]::StartNew(); $lim = $(if ($pmStdout) { 6 } elseif ($untilStop) { 2 } else { 15 })
    while (-not $pmProc.HasExited -and $w.Elapsed.TotalSeconds -lt $lim) { Pump 100 }
    if (-not $pmProc.HasExited) { try { $pmProc.Kill() } catch {}; try { [void]$pmProc.WaitForExit(3000) } catch {}; PmStopSession }
  }
  try { $pingGw.Dispose(); $pingEx.Dispose(); $pingGs.Dispose() } catch {}
  $script:measDone = $true
} catch {
  # 예기치 않은 오류(Ctrl+C 는 여기로 오지 않음): 기록해 두고 그때까지 잰 것으로 결과를 냄(측정 시간도 그때까지 - 정한 시간·최대 시간으로 두면
  #  결과의 측정 시간이 실제보다 길고 맨 앞 창 감시 구간이 그때까지 늘어남)
  $script:measErr = $_; Log ('측정 중 오류: {0}' -f ([string]$_.Exception.Message).Split("`n")[0].Trim())
  if ($tl -and $tl.Count -gt 0) { $Seconds = [int][math]::Min($tl.Count, $(if ($untilStop) { $untilMax } else { $Seconds })) }
} finally {
  # 어떻게 끝나든(취소·오류·Ctrl+C) 맨 앞 창 감시를 멈추고(같은 PowerShell 창에서 다시 실행할 때 지난 감시가 남지 않게) 측정 도구를 끄고
  #  PresentMon 세션을 정리. 기록을 쓰지 않을 거면 임시 파일도 지움(Ctrl+C 중에도 되게 .NET 으로)
  FgWStop
  if ($nvProc) { try { if (-not $nvProc.HasExited) { $nvProc.Kill() } } catch {} }
  if ($pmProc) { try { if (-not $pmProc.HasExited) { $pmProc.Kill(); [void]$pmProc.WaitForExit(2000); PmStopSession } } catch {} }
  if ($script:abort -or (-not $script:measDone -and -not $script:measErr)) { foreach ($tf in $tmpFiles) { try { [System.IO.File]::Delete($tf) } catch {} } }
  if (-not $script:abort -and -not $script:measDone -and -not $script:measErr) { LogEnd '측정 중에 끝남(Ctrl+C - 기록 버림)' }
}
# 측정 중 예기치 않은 오류로 끝났으면 알림. 잰 시간이 최소 시간보다 짧으면 결과를 내지 않음(멈출 때까지에서 일찍 끝낸 때와 같게)
if ($script:measErr) {
  $mN = $(if ($tl) { [int]$tl.Count } else { 0 })
  if ($mN -lt $minS) {
    $meMsg = $(if ($mN -gt 0) { '측정 중 오류가 나 {0}초에서 끝났어요. {1}초 이상 재야 결과가 나와요 - 다시 재 주세요(오류 내용은 진단 기록에).' -f $mN, $minS } else { '측정을 시작하다 오류가 나 결과를 내지 못했어요 - 다시 재 주세요(오류 내용은 진단 기록에).' })
    Say $meMsg Yellow
    foreach ($tf in $tmpFiles) { try { [System.IO.File]::Delete($tf) } catch {} }
    $script:abort = $true; $script:pfAllowClose = $true; try { if ($script:pf) { $script:pf.Close(); $script:pf.Dispose() } } catch {}
    LogEnd '측정 중 오류 - 측정 시간이 짧아 결과 없음'
    # 기본(GUI)은 콘솔이 숨겨져 있어 알림 창으로, bat 콘솔이면 읽을 수 있게 기다림(그냥 닫히면 왜 끝났는지 모름)
    if ($gui) { try { [void][System.Windows.Forms.MessageBox]::Show($meMsg, 'PC방 실전 게임 테스트') } catch {} } elseif ($env:PCB_BAT) { if ((ShowConsole) -or -not $env:PCB_HIDE) { try { [void](Read-Host '엔터를 누르면 닫혀요') } catch {} } }
    exit 0
  }
  Say ('측정 중 오류가 나 {0}에서 끝났어요 - 그때까지 잰 것으로 결과를 내요(오류 내용은 진단 기록에).' -f (DurTxt $Seconds)) Yellow
  # 정리 단계로([멈추기]가 '기록은 저장되지 않아요'를 묻고도 결과를 내지 않게 - 정상으로 끝난 때와 같게 단추를 막음)
  $script:stage = 'post'
  if ($gui -and $script:pCancel) { try { $script:pCancel.Enabled = $false; $script:pCancel.Text = '정리 중'; $script:pBar.Style = [System.Windows.Forms.ProgressBarStyle]::Blocks } catch {} }
  if ($gui) { SetProgress '측정 중 오류 - 그때까지 잰 것으로 결과를 정리하는 중...' 100 '' }
}

# 그래픽을 가장 많이 쓴 프로세스 = 게임(이름은 측정 중에 적어 둔 것 - 끝내기 전에 꺼진 게임도 찾음. 못 적었으면 지금 이름)
$gamePid = $null; $gameExe = $null
try {
  foreach ($kv in ($gpuByPid.GetEnumerator() | Sort-Object Value -Descending)) {
    $pn = $gpuPn[[int]$kv.Key]; if (-not $pn) { $pn = (Get-Process -Id $kv.Key -ErrorAction SilentlyContinue).ProcessName }
    if ($pn -and $pn -notmatch $skipRx) { $gamePid = [int]$kv.Key; $gameExe = $pn + '.exe'; break }
  }
} catch {}
# 멈출 때까지: [측정 끝내기]·Enter 를 누르러 게임에서 나온 마지막 몇 초(게임 창이 맨 앞에 없음)는 빼고 계산.
#  기준: 게임(그래픽을 가장 많이 쓴 프로세스) 창이 맨 앞이던 마지막 기록까지 - 그 앞부분의 절반 넘게 게임 창이 맨 앞이었을 때.
#  아니면(작업 관리자·오버레이처럼 잠깐 앞에 나왔던 프로그램이 게임으로 잡혔거나, 대기열에서 브라우저를 오래 띄워 둠) 게임 창과
#  측정 중 가장 오래 맨 앞에 있던 창 중 더 늦게까지 맨 앞이던 쪽까지(어느 쪽이 게임이든 게임을 한 시간은 지우지 않게).
#  남는 시간이 최소 시간보다 짧으면 빼지 않음.
#  $tCut: 그 마지막 기록의 시각(그 뒤에 시작한 짧은 멈춤은 끝내려고 게임에서 나간 때 - 멈춤 기록에서 Alt+Tab 으로 봄)
$trimS = 0; $tCut = $null
if ($untilStop -and $script:finishWhy -eq 'user') {
  try {
    $fgTop = @(@($tl | Where-Object { $_.fg -and $_.fg -ne $PID } | Group-Object { [int]$_.fg } | Sort-Object Count -Descending | Select-Object -First 1) | ForEach-Object { [int]$_.Name })
    $keep = 0
    foreach ($ref in @(@(@($gamePid) + $fgTop) | Where-Object { $_ } | Select-Object -Unique)) {
      $kr = $tl.Count; while ($kr -gt 0 -and $tl[$kr - 1].fg -ne $ref) { $kr-- }
      if ($ref -eq $gamePid -and $kr -gt 0 -and @($tl.GetRange(0, $kr) | Where-Object { $_.fg -eq $ref }).Count * 2 -ge $kr) { $keep = $kr; break }
      if ($kr -gt $keep) { $keep = $kr }
    }
    if ($keep -gt 0) {
      if ($keep -lt $tl.Count -and $keep -ge $minS) {
        $trimS = $tl.Count - $keep; $tl.RemoveRange($keep, $trimS); $Seconds = $keep; $pmPre += $trimS
        $dispRd = @($dispRd | Where-Object { $_.sec -lt $keep })
      }
      $tCut = [double]$tl[$keep - 1].t
    }
  } catch {}
}

# ---------- PresentMon 결과 해석 ----------
# PresentMon 통계 → 결과의 fps 값. 프레임 시간이 거의 일정(90% 이상이 중간값 ±3%)하면 FPS 제한에 걸려 있다는 뜻(capFps = 1000 / 중간값)
function FpsOf($st) {
  $n = $st.n; $tot = $st.tot
  $f = [ordered]@{ frames = $n; avg = R1 ($n * 1000.0 / $tot); low1 = R1 (1000.0 / ($st.s1 / $st.w1)); low01 = R1 (1000.0 / ($st.s01 / $st.w01)); p50ms = R1 $st.med; p99ms = R1 $st.p99; maxms = R1 $st.max; stutters = $st.stut; stutterPerMin = R1 ($st.stut / ($tot / 60000.0)); stutterTimePct = R1 ($st.stutMs * 100 / $tot); below60Pct = R1 ($st.lowMs * 100 / $tot); smoothPct = R1 ($st.smooth * 100 / [math]::Max(1, $n - 1)); roughPct = R1 ($st.rough * 100 / [math]::Max(1, $n - 1)); freezeN = $st.frz; freezeMaxMs = [int]$st.frzMax; pauseS = R1 ($st.gapMs / 1000) }
  if ($st.band -ge $n * 0.9 -and $st.med -gt 0) { $f.capFps = [int][math]::Round(1000.0 / $st.med) }
  return $f
}
$pmSw = [System.Diagnostics.Stopwatch]::StartNew()
# 옛 PresentMon(시각이 PresentMon 시작부터 초): 측정 시작이 그 시계로 몇 초인지(PresentMon 을 켠 순간 기준)
$pmRel0 = [double]::NaN; if ($null -ne $script:pmQ0) { $pmRel0 = ($qpc0 - $script:pmQ0) / $qpcF }
$fps = $null; $fpsTl = @(); $ftMaxTl = @(); $ftMaxAt = @(); $gpuBusyRatio = $null; $cpuBusyRatio = $null; $present = $null; $latency = $null; $pmApp = $null; $pmPid = $null; $pmCalc = $null; $byApp = $null; $pick = $null; $tsAbs = $false; $pmSt = $null; $dispR = $null
if ($pmProc) {
  if ($gui) { SetProgress '측정 끝 - FPS 기록 계산 중...' 100 '' }
  $len = 0; try { $len = (Get-Item -LiteralPath $pmCsv -ErrorAction Stop).Length } catch {}
  # PresentMon 이 남긴 오류 메시지 첫 줄(못 잰 이유에 덧붙임)
  $em = ''; try { $em = [string](@(Get-Content -LiteralPath $pmErr -ErrorAction Stop | Where-Object { $_ -and $_.Trim() })[0]) } catch {}
  if ($em) { $em = $em.Trim(); if ($em.Length -gt 120) { $em = $em.Substring(0, 120) } }
  if ($len -le 2) {
    $xc = $null; try { if ($pmProc.HasExited) { $xc = $pmProc.ExitCode } } catch {}
    if ($null -ne $xc -and $xc -ne 0) { $pmNote = ('PresentMon 이 바로 꺼짐(종료 코드 {0}) - 백신·보안 프로그램 차단이나 다른 측정 프로그램과의 충돌 확인' -f $xc) }
    else { $pmNote = 'PresentMon 결과가 없음(보안 프로그램 차단 또는 실행 실패)' }
    if ($em) { $pmNote += ' / ' + $em }
  }
  else {
    try {
      $byApp = $null; $tsAbs = $false
      if ($pmFast) { try { $byApp = [PcbPm]::Read($pmCsv, $qpc0, $qpcF, $Seconds); $tsAbs = [PcbPm]::TsAbs; $pmCalc = 'cs' } catch { $byApp = $null; $pmFast = $false } }
      if ($null -eq $byApp) { $rr = PmReadPs $pmCsv $qpc0 $qpcF $Seconds; $byApp = $rr.by; $tsAbs = $rr.tsAbs; $pmCalc = 'ps' }
      # 게임 = 측정 중 그래픽을 가장 많이 쓴 프로세스의 창, 못 찾으면 측정 시간 안 프레임이 가장 많은 창
      $keys = @($byApp.Keys); $pick = $null
      if ($gamePid) { $pick = @($keys | Where-Object { $_ -match ('^[^|]*\|' + $gamePid + '(\||$)') } | Sort-Object { $byApp[$_].nw }, { $byApp[$_].ft.Count } -Descending)[0] }
      # 그 프로세스의 창에 프레임이 거의 없으면(그래픽을 조금 쓴 작은 창 - 작업 관리자·오버레이·런처) 프레임이 가장 많은 창으로
      if ($pick -and ($byApp[$pick].ft.Count - $byApp[$pick].gapN) -lt 30) { $pick = $null }
      if (-not $pick) { $pick = @($keys | Where-Object { (($_ -split '\|')[0] -replace '\.exe$', '') -notmatch $skipRx } | Sort-Object { $byApp[$_].nw }, { $byApp[$_].ft.Count } -Descending)[0] }
      if ($pick -and ($byApp[$pick].ft.Count - $byApp[$pick].gapN) -ge 30) {
        $e = $byApp[$pick]
        $pmApp = ($pick -split '\|')[0]; try { $pmPid = [int](($pick -split '\|')[1]) } catch {}
        $st = $null
        if ($pmFast) { try { $st = [PcbPm]::StatsEx($e.ft.ToArray(), $e.ts.ToArray(), $tsAbs, $Seconds, $pmPre, $pmRel0, $null, $null, $null, $null, $e.gbv.ToArray(), $e.cbv.ToArray()) } catch { $st = $null } }
        if ($null -eq $st) { $st = PmStatsPs $e.ft.ToArray() $e.ts.ToArray() $tsAbs $Seconds $pmPre $pmRel0 $null $null $null $null $e.gbv.ToArray() $e.cbv.ToArray(); $pmCalc = 'ps' }
        $pmSt = $st
        if ($st.n -lt 30) { $pmNote = '측정하는 동안 게임 프레임이 거의 없음(게임 화면을 맨 앞에 두고 플레이했는지 확인)' }
        else {
          $n = $st.n; $tot = $st.tot; $fps = FpsOf $st
          $fpsTl = @($st.fpsTl); $ftMaxTl = @($st.ftMaxTl | ForEach-Object { R1 $_ }); $ftMaxAt = @($st.ftMaxAt)
          # 표시 방식·지연 같은 값은 측정 시간 안의 프레임으로(시각을 측정 시작과 맞출 수 없으면 전체 - 그래서 횟수가 아닌 비율로만 씀:
          #  표시 방식 비율은 표시 방식을 읽은 프레임 중에서, 화면에 나간 FPS 는 평균 FPS × 화면에 나간 비율).
          #  프레임 시간 중 그래픽·CPU 작업 비율은 FPS 를 계산한 프레임 그대로(작업 시간 평균 ÷ 프레임 시간 평균)
          $ag = $(if ($st.abs) { $e.w } else { $e.a })
          if ($st.cbN -gt 0) { $cpuBusyRatio = R1 (($st.cbS / $st.cbN) / ($tot / $n) * 100) }
          $pres = [ordered]@{}
          if ($ag.modes.Count) { $top = @($ag.modes.GetEnumerator() | Sort-Object Value -Descending)[0]; $mT = 0; foreach ($mv in $ag.modes.Values) { $mT += $mv }; $pres.mode = [string]$top.Key; $pres.modePct = R1 ($top.Value * 100 / [math]::Max(1, $mT)) }
          if ($ag.syncN -gt 0) { $pres.vsync = ($ag.sync / $ag.syncN) -ge 0.9 }
          if ($ag.tearN -gt 0) { $pres.tearing = ($ag.tear / $ag.tearN) -ge 0.5 }
          if ($ag.dispN -gt 0) { $dispR = ($ag.dispN - $ag.drop) / $ag.dispN; $pres.droppedPct = R1 ($ag.drop * 100 / $ag.dispN); $pres.displayedFps = R1 ($n * 1000.0 / $tot * $dispR) }
          if ($ag.aen -gt 0) { $pres.animErrMs = [math]::Round($ag.ae / $ag.aen, 2) }
          if ($pres.Count) { $present = $pres }
          if ($ag.lat.Count -ge 20) { $la = $ag.lat.ToArray(); [Array]::Sort($la); $latency = [ordered]@{ n = $la.Length; med = R1 $la[[int][math]::Floor(($la.Length - 1) / 2)]; p95 = R1 $la[[int][math]::Floor(($la.Length - 1) * 0.95)] } }
          if ($st.gbN -gt 0) { $gpuBusyRatio = R1 (($st.gbS / $st.gbN) / ($tot / $n) * 100) }
        }
      } else { $pmNote = '게임 프레임을 찾지 못함(게임이 실행 중이었는지 확인)' }
    } catch { $pmNote = 'PresentMon 결과를 읽지 못함' }
  }
}
# 프레임 시각 기준(진단 기록): QPC = 측정 시작과 같은 시계, PresentMon 시작 기준 = 옛 PresentMon(측정 시작이 그 시계로 몇 초인지로 맞춤), 없음 = 프레임 시간을 차례로 더함
$pmTb = $(if (-not $pmSt) { '' } elseif ($pmSt.abs) { ' · 시각 QPC(측정 시작 기준)' } elseif ($pmSt.useT) { ' · 시각 PresentMon 시작 기준(측정 시작 {0:0.00}초)' -f $pmSt.shift } else { ' · 시각 없음(프레임 시간을 차례로 더함)' })
if ($pmProc) { Log ('PresentMon 결과 파일 {0}KB → {1} ({2:0.0}초)' -f [int]($len / 1024), $(if ($fps) { '평균 {0}fps · 프레임 {1}개 · 계산 {2} · 게임 {3}{4}' -f $fps.avg, $fps.frames, $pmCalc, $pmApp, $pmTb } else { 'FPS 없음: ' + $pmNote }), $pmSw.Elapsed.TotalSeconds) }
# PresentMon 을 못 띄운 경우에도(Start-Process 가 결과 파일을 먼저 만들어 둠) 임시 파일 정리
Remove-Item -LiteralPath $pmCsv, $pmErr, $pmOut -Force -ErrorAction SilentlyContinue

# ---------- nvidia-smi 결과 ----------
$nvT = @(); $nvU = @(); $nvC = @(); $nvP = @(); $nvF = @(); $nvM = @(); $nvMc = @(); $nvPs = @(); $nvR = @(); $rsnN = 0; $rsnPcap = 0; $rsnTherm = 0; $rsnHw = 0
if (Test-Path $nvCsv) {
  $inv = [Globalization.CultureInfo]::InvariantCulture; $flt = [Globalization.NumberStyles]::Float
  # 측정 시간만큼만(측정이 끝난 뒤 더 쌓인 줄은 버림: 그래프 시간축을 CPU·FPS 그래프와 맞춤)
  foreach ($ln in @(Get-Content -LiteralPath $nvCsv | Select-Object -First $Seconds)) {
    $f = @($ln.Split(',') | ForEach-Object { $_.Trim() })
    if ($f.Count -ge 5) {
      # [N/A](지원 안 하는 값)여도 그 초는 빈 칸($null)으로 넣어 FPS 그래프와 시간축이 어긋나지 않게 (평균·최대는 빈 칸을 빼고 계산)
      $num = { param($s) $v = 0.0; if ([double]::TryParse($s, $flt, $inv, [ref]$v)) { $v } else { $null } }
      $nvT += ,(& $num $f[0]); $nvU += ,(& $num $f[1]); $nvC += ,(& $num $f[2]); $nvP += ,(& $num $f[3]); $nvF += ,(& $num $f[4])
      if ($f.Count -ge 8) {
        $nvM += ,(& $num $f[5]); $nvMc += ,(& $num $f[6])
        if ($f[7] -match '^P\d+$') { $nvPs += $f[7] }
      }
      # 클럭 제한 이유 비트: 0x4 전력 한도(SW Power Cap), 0x20·0x40 발열, 0x8·0x80 하드웨어 감속(전원부·파워 이상).
      #  줄마다도 남김($nvR - 게임 창이 맨 앞이던 때만으로 다시 셀 때, 못 읽은 줄은 $null)
      $bits = $null
      if ($f.Count -ge 9 -and $f[8] -match '0x([0-9a-fA-F]+)') {
        $bits = [Convert]::ToUInt64($matches[1], 16); $rsnN++
        if ($bits -band 0x4) { $rsnPcap++ }
        if ($bits -band 0x60) { $rsnTherm++ }
        if ($bits -band 0x88) { $rsnHw++ }
      }
      $nvR += ,$bits
    }
  }
}
Remove-Item -LiteralPath $nvCsv, $nvOut, $nvErr -Force -ErrorAction SilentlyContinue

# ---------- 측정 중 윈도우 이벤트 ----------
# 시스템·응용 프로그램 로그의 경고·오류 중 게임 멈춤·끊김과 관련된 것(EvKind)만, 원본·이벤트 번호별로 묶어 처음 시각(측정 시작부터 초)·횟수(서로 다른 초의 수)·첫 줄 내용.
# 프로그램 응답 없음·오류 종료는 프로그램별로 따로 묶음(exe: 프로그램 이름 - 두 프로그램이 멈춰도 둘 다 이름이 나오게).
# 측정이 끝나고 결과를 정리하는 동안 생긴 것은 뺌. 빼는 저장 장치(USB 메모리·카드 리더)의 오류도 뺌.
# 못 읽으면 $evList = $null (결과 코드에 ev 없음), 일부만 읽었으면 $evErr. $evN: 종류별 횟수(종류 안의 모든 원본을 합쳐 서로 다른 초의 수 - 12묶음에서 잘린 것도 셈).
# $evRaw: 멈춤 기록과 맞춰 보는 종류·시각
$evList = $null; $evRaw = New-Object System.Collections.ArrayList; $evErr = $false; $evN = [ordered]@{}
# 잰 게임의 프로그램 응답 없음·오류 묶음인지(프로그램 이름이 게임 실행 파일과 같음)
$evGm = @(@($pmApp, $gameExe) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() })
function EvGame($g) { return [bool]($g.k -eq 'app' -and $g.exe -and $evGm -contains ([string]$g.exe).ToLowerInvariant()) }
if (-not $evT0) { $evT0 = $stamp }
if ($gui) { SetProgress '측정 끝 - 윈도우 이벤트 기록 확인 중...' 100 '' }
$evSw = [System.Diagnostics.Stopwatch]::StartNew()
$evEnd = $tl.Count + $trimS + 5
$evRd = $null; try { $evRd = EvRead ($evT0.AddSeconds(-1)) ($evT0.AddSeconds($evEnd)) } catch { $evRd = $null }
if ($null -eq $evRd) { $evErr = $true }
else {
  if ($evRd.ok -lt 2) { $evErr = $true }
  $evGrp = [ordered]@{}; $evSec = @{}; $evKs = @{}
  foreach ($x in @($evRd.list)) {
    try {
      $elv = [int]$x.lv; if ($elv -lt 1 -or $elv -gt 3 -or $null -eq $x.tc) { continue }
      $et = ([datetime]$x.tc - $evT0).TotalSeconds; if ($et -lt -1 -or $et -gt $evEnd) { continue }
      $ek = EvKind ([string]$x.p) ([int]$x.id); if (-not $ek) { continue }
      if ($ek -eq 'disk' -and $x.dev -and $script:dkSkip.Count) {
        $di = $null; if ([string]$x.dev -match '\\Harddisk(\d+)\\') { $di = [int]$matches[1] } elseif ([string]$x.dev -match '^\d+$') { $di = [int]$x.dev }
        if ($null -ne $di -and $script:dkSkip.ContainsKey($di)) { continue }
      }
      $et = [int][math]::Max(0, [math]::Floor($et))
      [void]$evRaw.Add(@{ k = $ek; t = $et })
      $key = [string]$x.p + '|' + [int]$x.id; $exe = [string]$x.exe; if ($exe) { $key += '|' + $exe.ToLowerInvariant() }
      $m = ''; foreach ($ln in (([string]$x.msg) -split "`r?`n")) { if ($ln.Trim()) { $m = $ln.Trim(); break } }
      $m = $m -replace '[\x00-\x1f]', ' '; if ($m.Length -gt 120) { $m = $m.Substring(0, 117) + '...' }
      if (-not $evGrp.Contains($key)) {
        $src = [string]$x.p; if ($src.Length -gt 60) { $src = $src.Substring(0, 60) }
        $evGrp[$key] = [ordered]@{ k = $ek; src = $src; id = [int]$x.id; lv = $elv; t = $et; n = 0; msg = $m }; $evSec[$key] = @{}
        if ($exe) { $evGrp[$key].exe = $exe }
      }
      $eg = $evGrp[$key]; $evSec[$key][$et] = 1; $eg.n = $evSec[$key].Count
      if ($et -lt $eg.t) { $eg.t = $et }; if ($elv -lt $eg.lv) { $eg.lv = $elv }; if (-not $eg.msg -and $m) { $eg.msg = $m }
      if (-not $evKs.ContainsKey($ek)) { $evKs[$ek] = @{} }; $evKs[$ek][$et] = 1
    } catch {}
  }
  # 12묶음이 넘으면 종류마다 가장 심한(수준이 높은·이른) 것 하나씩 먼저(프로그램 응답 없음은 잰 게임 것부터), 그다음 프로그램 응답 없음을
  #  프로그램 3개까지(다른 종류가 많아도 게임·다른 프로그램 이름이 빠지지 않게), 남는 자리는 중요한 종류부터 - 시간순으로
  $kOrd = @('drv', 'iscsi', 'disk', 'whea', 'mem', 'app', 'nic', 'cpu')
  foreach ($kk in $kOrd) { if ($evKs.ContainsKey($kk)) { $evN[$kk] = $evKs[$kk].Count } }
  $gAll = @(@($evGrp.Values) | Sort-Object { [array]::IndexOf($kOrd, $_.k) }, { -not (EvGame $_) }, { $_.lv }, { $_.t })
  $gSel = New-Object System.Collections.ArrayList; $gHas = @{}
  foreach ($g in $gAll) { if (-not $gHas.ContainsKey($g.k) -and $gSel.Count -lt 12) { [void]$gSel.Add($g); $gHas[$g.k] = 1 } }
  $exS = @{}; foreach ($g in @($gSel | Where-Object { $_.k -eq 'app' })) { $exS[[string]$g.exe] = 1 }
  foreach ($g in @($gAll | Where-Object { $_.k -eq 'app' })) { if ($gSel.Count -ge 12 -or $exS.Count -ge 3) { break }; if (-not $exS.ContainsKey([string]$g.exe)) { [void]$gSel.Add($g); $exS[[string]$g.exe] = 1 } }
  foreach ($g in @($gAll | Sort-Object { [array]::IndexOf($kOrd, $_.k) }, { $_.t })) { if ($gSel.Count -ge 12) { break }; if (-not $gSel.Contains($g)) { [void]$gSel.Add($g) } }
  $evList = @(@($gSel) | Sort-Object { $_.t }, { [array]::IndexOf($kOrd, $_.k) })
}
Log ('윈도우 이벤트: {0} ({1:0.0}초)' -f $(if ($null -eq $evList) { '못 읽음' } else { '멈춤 관련 경고·오류 {0}묶음 · 읽은 기록 {1}개{2}' -f $evList.Count, @($evRd.list).Count, $(if ($evErr) { ' · 일부만 읽음' } else { '' }) }), $evSw.Elapsed.TotalSeconds)

# ---------- 요약 ----------
$cpuA = @($tl | ForEach-Object { $_.cpu }); $coreA = @($tl | ForEach-Object { $_.core }); $gpuA = @($tl | ForEach-Object { $_.gpu }); $memA = @($tl | ForEach-Object { $_.mem }); $dlatA = @($tl | ForEach-Object { $_.dlat })
$gpuUseNv = [bool]@($nvU | Where-Object { $null -ne $_ }).Count
if ($gpuUseNv) { $gpuUse = $nvU } else { $gpuUse = $gpuA }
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
  # UWP 게임은 창 주인이 ApplicationFrameHost 라서 게임으로 봄 - 게임 자신의 창이 한 번도 맨 앞에 없었을 때만
  #  (보통 게임이면 ApplicationFrameHost 창은 설정·계산기·스토어 같은 다른 앱 = Alt+Tab 으로 그쪽에 간 것)
  $uwp = @{}
  if (-not @($fgK | Where-Object { $gameIds -contains $_.fg }).Count) { foreach ($q in @($fgK | ForEach-Object { $_.fg } | Select-Object -Unique)) { try { if ((Get-Process -Id $q -ErrorAction Stop).ProcessName -eq 'ApplicationFrameHost') { $uwp[$q] = 1 } } catch {} } }
  if ($fgK.Count) { $awayS = @($fgK | Where-Object { $gameIds -notcontains $_.fg -and -not $uwp.ContainsKey($_.fg) }).Count }
}
# 게임을 못 찾았으면(그래픽 엔진 성능 카운터·PresentMon 둘 다 없는 PC) 측정 시간의 절반 넘게 맨 앞에 있던 창의 프로그램을 게임으로 봄
#  (게임 자신을 '함께 돈 프로그램'으로 잘못 알리지 않게. 이 프로그램 창과 브라우저·런처처럼 게임이 아닌 것은 빼고)
if (-not $gameIds.Count) {
  try {
    $fgTop = @($tl | Where-Object { $_.fg -and $_.fg -ne $PID } | Group-Object { [int]$_.fg } | Sort-Object Count -Descending)
    if ($fgTop.Count -and $fgTop[0].Count * 2 -ge $tl.Count) {
      $fgId = [int]$fgTop[0].Name; $fgPn = (Get-Process -Id $fgId -ErrorAction Stop).ProcessName
      if ($fgPn -and $fgPn -notmatch $skipRx) { $gameIds = @($fgId); $gameExe = $fgPn + '.exe' }
    }
  } catch {}
}
# 맨 앞 창 감시(0.05초마다)로 본 게임 창이 아닌 때(위 게임 프로세스·UWP 게임 창 주인 기준): 측정 시작 기준 초 [a, b], 그동안 맨 앞이던 프로그램(seg)
$fgW = $null; $fgIv = @()
try { FgWStop; $fgW = FgWRead; if ($fgW -and $gameIds.Count) { $fgIv = @(FgIvOf $fgW $qpc0 $qpcF $Seconds $gameIds $uwp $PID) } } catch { $fgIv = @() }
# 멈출 때까지 끝낸 때: 끝내려고 나온 마지막 몇 초는 위에서 잘랐지만, 마지막 게임 창 기록($tCut)과 측정 끝 사이(1초 안쪽)의 언제 나갔는지는 몰라
#  그 사이에 끝난 프레임도 뺌(테두리 없는 창 게임은 나간 뒤에도 백그라운드 FPS 제한으로 계속 그려 1% 최저·끊김을 나쁘게 만듦). 나오자마자 끝내서
#  잘라 낸 기록이 없어도(마지막 기록이 게임 창) 그 뒤 1초 안쪽은 끝내려고 나온 때라 뺌. 잘라야 했지만 남는 시간이 짧아 못 잘랐으면(측정 끝까지 2초 넘게 남음)
#  안 뺌. 끝내려고 나간 때의 멈춤(end)도 이쪽. 끝내려고 나온 마지막 몇 초를 뺀 것과 같은 일이라 fps.exS(게임 창을 내려 둔 때로 뺀 시간)에는 안 넣음.
#  사용률·온도는 1초 단위 평균이라 끝 1초가 섞여도 영향이 작아 그대로
$tailLo = $(if ($null -ne $tCut -and $tCut -lt $Seconds -and $Seconds - $tCut -le 2) { [double]$tCut } else { $null })
# 감시 구간 중 잠깐 앞에 온 것(br)·그중 다른 프로그램 창이 먼저 앞에 온 것(pop - 알림·팝업 창): 멈춤 판정·판정 문구에 씀(FgMark)
try { FgMark $fgIv $tailLo ([double]$Seconds) } catch {}
# 게임 창이 맨 앞에 없던 1초 기록 중 다른 프로그램 창이 잠깐 앞에 온(pop) 때 찍힌 것: 게임 창이 맨 앞에 없던 시간 판정(3초 이상 - '측정 중에는 게임만
#  하세요')에서 뺌(점검하는 사람이 게임에서 나간 게 아님 - 그건 알림 창 판정). 감시는 0.05초마다·기록 시각은 0.1초 단위라 0.1초 넉넉히, 둘 다 시간 순
$awayPopS = 0
try {
  $apIv = @($fgIv | Where-Object { $_.pop })
  if ($awayS -and $apIv.Count) {
    $apI = 0
    foreach ($apS in @($tl | Where-Object { $_.fg -and $gameIds -notcontains $_.fg -and -not $uwp.ContainsKey($_.fg) })) {
      $apT = [double]$apS.t
      while ($apI -lt $apIv.Count -and [double]$apIv[$apI].b + 0.1 -lt $apT) { $apI++ }
      if ($apI -lt $apIv.Count -and [double]$apIv[$apI].a - 0.1 -le $apT) { $awayPopS++ }
    }
  }
} catch { $awayPopS = 0 }
if ($fgW) {
  Log ('맨 앞 창 감시(0.05초마다): 바뀐 순간 {0}번 · 게임 창이 아닌 때 {1}번{2}{3}' -f @($fgW.q).Count, $fgIv.Count, $(if ($fgW.err) { ' · 감시 오류: ' + $fgW.err } else { '' }), $(if ($fgW.full) { ' · 기록이 가득 차 {0:0.0}초 뒤로는 1초마다 기록으로만' -f [math]::Max(0.0, ([double]$fgW.e - $qpc0) / $qpcF) } else { '' }))
  foreach ($iv in @($fgIv | Select-Object -First 40)) { Log ('  {0:0.00}~{1:0.00}초({2:0.00}초) {3}{4}' -f $iv.a, $iv.b, ($iv.b - $iv.a), (@($iv.seg | ForEach-Object { $_.n }) -join ' → '), $(if ($iv.pop) { ' · 잠깐 앞에 온 다른 프로그램: ' + $iv.k } elseif ($iv.pre) { ' · 측정 시작 때 앞에 있던 창(게임 창이 오기 전)' } else { '' })) }
  if ($fgIv.Count -gt 40) { Log ('  나머지 {0}번은 생략' -f ($fgIv.Count - 40)) }
} else { Log '맨 앞 창 감시: 못 함(1초마다 기록으로만 봄)' }
# 게임 중 화면 모드: 게임 창이 맨 앞일 때 읽은 값 중 가장 많이 나온 것(맨 앞 창을 모르면 전부 중에서, 같은 횟수면 낮은 주사율).
# 그 해상도에서 모니터가 지원하는 최고 주사율과 비교(못 찾으면 어느 해상도에서든 최고 - pc-check 와 같은 기준)
$hzMaxRes = $null; $hzMaxAny = $null; $hzTop = $null; $hzDesk = $null; $deskW = $null; $deskH = $null
try {
  $rdG = @($dispRd | Where-Object { $gameIds -contains $_.fg }); if (-not $rdG.Count) { $rdG = @($dispRd) }
  if ($rdG.Count) {
    $grp = @($rdG | Group-Object { '{0}x{1}@{2}' -f $_.w, $_.h, $_.hz } | Sort-Object @{ Expression = { $_.Count }; Descending = $true }, @{ Expression = { [int]$_.Group[0].hz }; Descending = $false })
    $dm = $grp[0].Group[0]
    $hz = [int]$dm.hz; $resW = [int]$dm.w; $resH = [int]$dm.h
    $mx = DispMax $resW $resH $dm.dev
    if ($mx) { if ($mx.res -gt 1) { $hzMaxRes = [int]$mx.res }; if ($mx.any -gt 1) { $hzMaxAny = [int]$mx.any } }
    $hzTop = $(if ($hzMaxRes) { $hzMaxRes } else { $hzMaxAny })
    # 같은 모니터의 바탕 화면 모드(저장된 설정, 못 읽으면 측정 전에 읽은 값): 창 모드 게임은 이 주사율을 따라감
    $dk = DispReg $dm.dev
    if (-not $dk -and $dispStart -and (-not $dm.dev -or -not $dispStart.dev -or $dispStart.dev -eq $dm.dev)) { $dk = $dispStart }
    if ($dk) { $hzDesk = [int]$dk.hz; $deskW = [int]$dk.w; $deskH = [int]$dk.h }
  }
} catch {}
# 측정 중 함께 돈 프로그램(이름별로 합침): CPU(측정 직전·직후 누적 CPU 시간 차이, 전체 CPU 대비 %),
# 그래픽카드 영상 인코더(녹화·방송, 평균 사용률 %), 게임 말고 화면을 계속 그린 프로그램(PresentMon, 초당 그린 횟수)
$bgMap = [ordered]@{}
$gameNames = @(@($gameExe, $pmApp) | Where-Object { $_ } | ForEach-Object { (([string]$_) -replace '\.exe$', '').Trim().ToLowerInvariant() })
function BgAdd($name, $k, $v) {
  $n = (([string]$name) -replace '\.exe$', '').Trim()
  # 이름 맞추기는 .des·.aes·.xem 확장자를 뗀 이름으로(보여 줄 때는 그대로)
  $nb = $n -replace '\.(des|aes|xem)$', ''
  if (-not $n -or $nb -match $bgSkipRx -or $gameNames -contains $nb.ToLowerInvariant()) { return }
  if (-not $bgMap.Contains($n)) {
    $o = [ordered]@{ name = $n }
    foreach ($rx in $bgLabels.Keys) { if ($nb -match $rx) { $o.label = $bgLabels[$rx]; break } }
    if ($nb -match $bgAcRx) { $o.ac = $true }
    $bgMap[$n] = $o
  }
  $o = $bgMap[$n]; if ($o.Contains($k)) { $o[$k] = $o[$k] + $v } else { $o[$k] = $v }
}
try {
  if ($gameIds.Count -and $procA -and $procB -and $procB.ts -gt $procA.ts) {
    $dts = $procB.ts - $procA.ts; $lp = [Environment]::ProcessorCount; if (-not $lp) { $lp = 1 }
    foreach ($id in @($procB.m.Keys)) {
      if ($gameIds -contains $id) { continue }
      # 측정 중에 새로 뜬 프로그램(직전 기록에 없거나 같은 번호를 다른 프로그램이 쓰던 경우)은 그 프로그램이 쓴 시간 전부
      $b = $procB.m[$id]; $a0 = 0.0
      if ($procA.m.ContainsKey($id) -and $procA.m[$id][1] -eq $b[1]) { $a0 = $procA.m[$id][0] }
      $d = ($b[0] - $a0) / $dts
      if ($d -gt 0) { BgAdd $b[1] 'cpu' ($d / $lp * 100) }
    }
  }
} catch {}
try {
  # 영상 인코더 사용량은 그래픽 엔진 카운터를 읽은 횟수로 나눔(측정이 밀려 빈 칸이 된 초는 빼고, 끝에서 뺀 마지막 몇 초($trimS)는 합쳐 있으므로 넣음)
  $nS = [math]::Max(1, $encN)
  foreach ($k in @($encByPid.Keys)) {
    if ($gameIds -contains [int]$k) { continue }
    $nm = $null
    if ($procB -and $procB.m.ContainsKey([int]$k)) { $nm = $procB.m[[int]$k][1] } else { try { $nm = (Get-Process -Id $k -ErrorAction Stop).ProcessName } catch {} }
    if ($nm) { BgAdd $nm 'enc' ($encByPid[$k] / $nS) }
  }
} catch {}
try {
  if ($byApp -and $pick) {
    foreach ($key in @($byApp.Keys)) {
      if ($key -eq $pick) { continue }
      $kp = $key -split '\|'; $kpid = 0; if ($kp.Count -ge 2) { [void][int]::TryParse($kp[1], [ref]$kpid) }
      if ($kpid -and $gameIds -contains $kpid) { continue }
      # 측정 시간 안의 프레임 수: 게임 창과 같은 시각 기준으로(옛 PresentMon 은 측정 앞뒤로도 켜져 있어 전체를 세면 부풀려짐). 시각이 없으면 전체
      $e2 = $byApp[$key]; $nF = $e2.ft.Count
      if ($pmSt -and $pmSt.abs) { $nF = $e2.nw }
      elseif ($pmSt -and $pmSt.useT) { $nF = 0; foreach ($t in $e2.ts) { $u = $t - $pmSt.shift; if ($u -ge 0 -and $u -lt $Seconds) { $nF++ } } }
      elseif ($tsAbs) { $nF = $e2.nw }
      if ($nF -gt 0) { BgAdd $kp[0] 'fps' ($nF / [double]$Seconds) }
    }
  }
} catch {}
# 프로그램별 CPU 를 어떻게 셌는지: perf(성능 카운터) / proc(프로세스 목록 - 보호된 프로그램이 빠질 수 있음) / none(못 셈) / nogame(게임을 못 찾아 안 셈)
$bgCpu = $(if (-not ($procA -and $procB -and $procB.ts -gt $procA.ts)) { 'none' } elseif (-not $gameIds.Count) { 'nogame' } elseif ($procB.gp) { 'proc' } else { 'perf' })
$bgList = @()
try {
  foreach ($o in @($bgMap.Values)) { foreach ($k in @('cpu', 'enc', 'fps')) { if ($o.Contains($k)) { $o[$k] = R1 $o[$k] } } }
  $bgList = @(@($bgMap.Values) | Where-Object { $_.cpu -ge 2 -or $_.enc -ge 2 -or $_.fps -ge 10 } | Sort-Object { -([double]$_.cpu + 2 * [double]$_.enc + [double]$_.fps / 3) } | Select-Object -First 8)
} catch { $bgList = @() }
function BgName($o) { if ($o.label) { return ('{0}({1})' -f $o.name, $o.label) }; return [string]$o.name }
# ---------- 멈춤 기록 ----------
# 게임 화면이 0.2초 넘게 멈춘 때(1초마다 가장 긴 프레임) 12개까지 시간순으로: 언제(측정 시작부터 초 - 가장 긴 프레임이 끝난 시각에서 그 길이만큼 거슬러 셈.
# 프레임 시각이 없으면 그 초의 가운데에서 끝났다고 봄)·얼마나·그때 PC 상태(멈춘 동안과 앞뒤 1초의 최고값: CPU·메모리·저장 장치 응답·그래픽 온도,
# 게이트웨이 핑은 손실이 있었으면 -1 - 게이트웨이가 측정 내내 핑에 답하지 않았으면(공유기·스위치의 핑 차단) 안 씀)와 짐작되는 원인 코드:
#  away 멈추기 직전(1.5초 안의 마지막 기록)이나 멈추고 처음 잰 기록에 다른 창이 맨 앞 = 창을 내려서 멈춘 것(Alt+Tab - 문제 아님.
#       돌아와서 첫 프레임이 나오기 전에 게임 창이 먼저 앞에 와도 Alt+Tab. 처음 잰 기록이 게임 창이면 멈춘 뒤에 다른 창으로 간 것 -
#       멈춤에 대한 반응이라 원인으로 안 봄. 멈출 때까지: 게임 창이 맨 앞이던 마지막 기록 뒤에 시작한 멈춤은 끝내려고 나간 때),
#  drv·iscsi·disk·whea·app·mem 같은 때(앞 2초~뒤 5초) 윈도우 이벤트, disk 저장 장치 응답 50ms 이상, mem 메모리 90% 이상, cpu CPU 95% 이상,
#  vram 그래픽 메모리 95% 이상, net 게이트웨이 핑 손실(게이트웨이가 핑에 답할 때만).
# 고르기: Alt+Tab 이 아닌 멈춤을 긴 순서로 9개 이상 먼저, 남는 자리에 Alt+Tab 멈춤을 긴 순서로(Alt+Tab 이 많아도 진짜 멈춤이 밀려나지 않게 - 그중
#  다른 프로그램 창이 잠깐 앞에 온 때를 먼저: 알릴 것이라).
# $frzN: 전체 횟수, $frzAwN: 그중 Alt+Tab, $frzBigAway: 1초 넘는 멈춤이 모두 Alt+Tab 인지(1초 넘는 멈춤이 없으면 $null),
# $frz1N·$frz1Ms: 1초 넘는 멈춤 중 Alt+Tab 이 아닌 것의 횟수·가장 긴 시간(판정 문구는 Alt+Tab 때를 빼고 셈),
# $frz1Pop: 1초 넘는 멈춤 중 다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창) 때의 횟수(Alt+Tab 때에 들어감 - 판정이 '문제 아니에요' 대신 그 판정을 가리킴)
$frzList = @(); $frzN = 0; $frzAwN = 0; $frzBigAway = $null; $frz1N = $null; $frz1Ms = $null; $frz1Pop = $null; $frzLog = @()
$gwDead = [bool]($ping.gw -and ($ping.gw.loss -ge 100 -or $null -eq $ping.gw.avg))
$frzWhyKo = @{ away = '게임 창이 뒤에 있었음(Alt+Tab)'; drv = '그래픽 드라이버 오류'; iscsi = '노하드 연결 오류'; disk = '저장 장치 느림·오류'; whea = '하드웨어 오류'; app = '프로그램 응답 없음'; mem = '메모리 부족'; cpu = 'CPU 꽉 참'; vram = 'VRAM 가득'; net = '게이트웨이 핑 손실' }
function FrzLen($ms) { if ($ms -ge 1000) { return ('{0}초' -f (R1 ($ms / 1000))) }; return ('{0}ms' -f [int]$ms) }
function FrzWin($v) { if ($null -eq $v) { return '없음' }; if ($v) { return '다른 창' }; return '게임 창' }
try {
  if ($fps -and $ftMaxTl.Count) {
    if (-not $uwp) { $uwp = @{} }
    $cand = New-Object System.Collections.ArrayList
    for ($b = 0; $b -lt $ftMaxTl.Count; $b++) {
      $ms = [double]$ftMaxTl[$b]; if ($ms -lt 200) { continue }
      $x1 = $b + 0.5; if ($b -lt $ftMaxAt.Count -and $ftMaxAt[$b] -gt 0) { $x1 = [double]$ftMaxAt[$b] }
      # [math]::Max(0, 소수)는 PowerShell 이 정수 쪽 함수를 골라 반올림하므로 0.0 으로
      $x0 = [math]::Max(0.0, $x1 - $ms / 1000)
      $t0 = [int][math]::Min($b, [math]::Floor($x0))
      # 1초마다의 기록은 밀리면 그 초보다 늦게 찍히므로(1.5초까지) 앞쪽을 넉넉히 봄
      $fPre = $null; $fIn1 = $null; $inN = 0; $inA = 0
      $kLo = [math]::Max(0, [int][math]::Floor($x0 - 1.5) - 2); $kHi = [math]::Min($tl.Count - 1, [int][math]::Ceiling($x1) + 1)
      for ($k = $kLo; $k -le $kHi; $k++) {
        $sm = $tl[$k]; if (-not $sm.fg) { continue }
        $smT = [double]$sm.t; $smA = $gameIds -notcontains $sm.fg -and -not $uwp.ContainsKey($sm.fg)
        if ($smT -le $x0) { if ($smT -ge $x0 - 1.5) { $fPre = $smA } }
        elseif ($smT -le $x1) { if ($null -eq $fIn1) { $fIn1 = $smA }; $inN++; if ($smA) { $inA++ } }
      }
      $aw = [bool]($gameIds.Count -and ($fPre -eq $true -or $fIn1 -eq $true))
      $awEnd = (-not $aw -and $null -ne $tCut -and $inN -eq 0 -and $x1 -gt $tCut)
      if ($awEnd) { $aw = $true }
      # 맨 앞 창 감시: 1초마다 기록이 못 본 짧은 다른 창(알림·팝업 창이 포커스를 뺏음)이 멈추기 직전(0.5초)·시작할 때(0.25초 안) 있었으면 그 창 때문에
      #  멈춘 것(전체 화면 게임은 맨 앞에서 밀리면 안 그림)으로 봄. 끝내려고 나간 때는 위 규칙대로. 그때 맨 앞이던 프로그램 이름은 남김
      $fh = $(if ($fgIv.Count) { FgHit $fgIv $x0 } else { $null })
      $awW = [bool](-not $aw -and $null -ne $fh)
      if ($awW) { $aw = $true }
      # pp: 다른 프로그램 창이 잠깐 앞에 온(FgMark 의 pop - 알림·팝업 창) 때의 멈춤(1초 기록이 봤든 못 봤든. 끝내려고 나간 때는 아님)
      $pp = [bool](-not $awEnd -and $null -ne $fh -and $fh.iv.pop)
      [void]$cand.Add(@{ b = $b; ms = $ms; t0 = $t0; aw = $aw; x0 = $x0; x1 = $x1; pre = $fPre; in1 = $fIn1; inN = $inN; inA = $inA; end = $awEnd; fw = $awW; pp = $pp; pk = $(if ($pp) { [string]$fh.iv.k } else { $null }); fg = $(if ($fh) { [string]$fh.n } else { $null }) })
    }
    $frzN = $cand.Count; $frzAwN = @($cand | Where-Object { $_.aw }).Count
    # 진단 기록: 멈춤마다 시각·길이와 Alt+Tab 으로 본 근거(멈추기 직전 1.5초 안의 마지막 기록·멈춘 동안 기록의 맨 앞 창과 그 첫 기록) - 60개까지
    foreach ($c in @($cand | Select-Object -First 60)) {
      $frzLog += ('  멈춤 {0} {1} ({2:0.00}~{3:0.00}초) · 직전 기록 {4} · 멈춘 동안 기록 {5}개(다른 창 {6}개{7}) → {8}{9}{10}' -f (Mmss $c.t0), (FrzLen $c.ms), $c.x0, $c.x1, (FrzWin $c.pre), $c.inN, $c.inA, $(if ($c.inN) { ', 첫 기록 ' + (FrzWin $c.in1) } else { '' }), $(if ($c.end) { 'Alt+Tab(끝내려고 나간 때)' } elseif ($c.fw) { 'Alt+Tab(맨 앞 창 감시 - 1초 기록은 못 봄)' } elseif ($c.aw) { 'Alt+Tab' } else { '게임 멈춤' }), $(if ($c.fg) { ' · 맨 앞: ' + $c.fg } else { '' }), $(if ($c.pp) { ' · 잠깐 앞에 온 다른 프로그램: ' + $c.pk } else { '' }))
    }
    if ($cand.Count -gt 60) { $frzLog += ('  멈춤 나머지 {0}개는 생략' -f ($cand.Count - 60)) }
    $big = @($cand | Where-Object { $_.ms -ge 1000 }); $bigOn = @($big | Where-Object { -not $_.aw })
    if ($big.Count) { $frzBigAway = -not $bigOn.Count; $frz1N = $bigOn.Count; $frz1Pop = @($big | Where-Object { $_.pp }).Count; if ($bigOn.Count) { $mx = 0.0; foreach ($c in $bigOn) { if ($c.ms -gt $mx) { $mx = $c.ms } }; $frz1Ms = [int][math]::Round($mx) } }
    $cA = @($cand | Where-Object { -not $_.aw } | Sort-Object { -$_.ms }, { $_.b }); $cY = @($cand | Where-Object { $_.aw } | Sort-Object { [int](-not $_.pp) }, { -$_.ms }, { $_.b })
    $kA = [math]::Min($cA.Count, [math]::Max(9, 12 - $cY.Count)); $kY = [math]::Min($cY.Count, 12 - $kA)
    $pickF = @(@($cA | Select-Object -First $kA) + @($cY | Select-Object -First $kY) | Sort-Object { $_.b })
    # 윈도우 이벤트를 종류별 초로(멈춤마다 앞뒤 몇 초만 찾아봄)
    $evAt = @{}; foreach ($er in $evRaw) { if (-not $evAt.ContainsKey($er.k)) { $evAt[$er.k] = @{} }; $evAt[$er.k][[int]$er.t] = 1 }
    $evWhy = @('drv', 'iscsi', 'disk', 'whea', 'app', 'mem')
    foreach ($c in $pickF) {
      $b = [int]$c.b; $ms = [double]$c.ms; $t0 = [int]$c.t0
      $lo = [math]::Max(0, $t0 - 1); $hi = [math]::Min($tl.Count - 1, $b + 1)
      $cpuW = $null; $memW = $null; $dkW = $null; $tmW = $null; $vrW = $null; $gwW = $null
      for ($k = $lo; $k -le $hi; $k++) {
        $sm = $tl[$k]
        if ($null -ne $sm.cpu -and ($null -eq $cpuW -or $sm.cpu -gt $cpuW)) { $cpuW = $sm.cpu }
        if ($null -ne $sm.mem -and ($null -eq $memW -or $sm.mem -gt $memW)) { $memW = $sm.mem }
        if ($null -ne $sm.dlat -and ($null -eq $dkW -or $sm.dlat -gt $dkW)) { $dkW = $sm.dlat }
        if (-not $gwDead -and $null -ne $sm.gw) { if ($sm.gw -lt 0) { $gwW = -1 } elseif ($gwW -ne -1 -and ($null -eq $gwW -or $sm.gw -gt $gwW)) { $gwW = $sm.gw } }
        if ($k -lt $nvT.Count -and $null -ne $nvT[$k] -and ($null -eq $tmW -or $nvT[$k] -gt $tmW)) { $tmW = $nvT[$k] }
        if ($k -lt $nvM.Count -and $null -ne $nvM[$k] -and ($null -eq $vrW -or $nvM[$k] -gt $vrW)) { $vrW = $nvM[$k] }
      }
      $why = New-Object System.Collections.ArrayList
      if ($c.aw) { [void]$why.Add('away') }
      foreach ($ek in $evWhy) { if ($evAt.ContainsKey($ek)) { for ($s2 = $t0 - 2; $s2 -le $b + 5; $s2++) { if ($evAt[$ek].ContainsKey($s2)) { [void]$why.Add($ek); break } } } }
      if ($dkW -ge 50 -and $why -notcontains 'disk') { [void]$why.Add('disk') }
      if ($memW -ge 90 -and $why -notcontains 'mem') { [void]$why.Add('mem') }
      if ($cpuW -ge 95) { [void]$why.Add('cpu') }
      if ($vrW -and $gpu.vramTotal -and $vrW -ge $gpu.vramTotal * 0.95) { [void]$why.Add('vram') }
      if ($gwW -eq -1) { [void]$why.Add('net') }
      $fz1 = [ordered]@{ t = $t0; ms = [int][math]::Round($ms); cpu = $cpuW; mem = $memW; dlat = $dkW; gw = $gwW; temp = (R1 $tmW); why = [object[]]$why.ToArray() }
      # fg: 그때 맨 앞이던 프로그램(맨 앞 창 감시로 본 것), pop: 다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창) 때의 멈춤이면 먼저 앞에 온 프로그램
      #  (웹 앱은 그 줄을 흐리게 하지 않음 - Alt+Tab 처럼 '문제 아님'이 아니라서)
      if ($c.fg) { $fz1.fg = [string]$c.fg }
      if ($c.pp -and $c.pk) { $fz1.pop = [string]$c.pk }
      $frzList += ,$fz1
    }
  }
} catch {}
Log ('게임 {0} · 프로세스 번호 {1} · 0.2초 넘게 멈춘 때 {2}번(그중 게임 창을 내려 둔 때 {3}번)' -f (LogV $(if ($pmApp) { $pmApp } else { $gameExe })), (@($gameIds | ForEach-Object { [string]$_ } | Select-Object -Unique) -join ','), $frzN, $frzAwN)
foreach ($l in $frzLog) { Log $l }

# ---------- 게임 창을 내려 둔 때를 뺀 FPS·사용률 ----------
# 게임 창을 내려 둔(Alt+Tab·다른 창) 동안의 프레임은 FPS·1% 최저·끊김 계산에서 뺌: 전체 화면 게임은 그동안 안 그려 긴 프레임 하나가 되고, 창 모드 게임은
#  FPS 를 낮춰(백그라운드 FPS 제한) 계속 그려서, 남겨 두면 평균·1% 최저가 낮게·끊긴 시간이 길게 나옴(성능 문제가 아님).
#  뺄 것: Alt+Tab 으로 본 멈춤의 프레임 + 다른 창이 맨 앞이던 1초마다의 기록이 이어진 구간(언제 바꿨는지는 그 사이 어딘가라 앞뒤 게임 창
#  기록까지 넓게)에 끝난 프레임. 게임 멈춤으로 본 프레임은 그 구간에 걸쳐도 남김. 남는 프레임이 30개·2초 아래면 전체 프레임 그대로.
#  멈출 때까지 끝낸 때는 끝 구간도 뺌($tailLo - 맨 앞 창 감시 쪽에서 정함).
#  멈춘 횟수·가장 긴 멈춤·시간별 그래프·표시 방식 비율은 전체 프레임으로(화면에 나간 FPS 는 새 평균 × 화면에 나간 비율).
#  프레임 시간 중 그래픽·CPU 작업 비율은 남긴 프레임만으로(작업 시간 평균 ÷ 프레임 시간 평균 - 내려 둔 동안의 프레임은 긴 프레임이라 비율을 낮추거나
#  백그라운드 FPS 제한의 대기가 CPU 작업으로 잡혀 CPU 쪽을 부풀림).
#  fps.exS: 이렇게 계산했다는 표시이자 뺀 시간(초, 5초 넘는 프레임(쉰 시간)을 뺀 것도 넣음, 0일 수 있음 - 웹 앱은 이 값이 있으면 실측 FPS 데이터에 넣는 기준을 넓힘).
#  쉰 시간(fps.pauseS - '5초 넘게 멈춘 …초는 FPS 계산에서 뺌')은 뺀 뒤 남은 것으로: 전체 화면 게임을 5초 넘게 내려 둔 때는 exS 에 들어가 두 번 세지 않게
# 다른 창 구간(앞뒤 게임 창 기록의 시각): FPS 를 못 쟀어도 사용률 계산에 씀
$awLo = New-Object System.Collections.Generic.List[double]; $awHi = New-Object System.Collections.Generic.List[double]
try {
  if ($gameIds.Count) {
    if (-not $uwp) { $uwp = @{} }
    $kn = @($tl | Where-Object { $_.fg })
    for ($i = 0; $i -lt $kn.Count; $i++) {
      if ($gameIds -contains $kn[$i].fg -or $uwp.ContainsKey($kn[$i].fg)) { continue }
      $j = $i; while ($j + 1 -lt $kn.Count -and $gameIds -notcontains $kn[$j + 1].fg -and -not $uwp.ContainsKey($kn[$j + 1].fg)) { $j++ }
      $awLo.Add($(if ($i -gt 0) { [double]$kn[$i - 1].t } else { 0.0 })); $awHi.Add($(if ($j + 1 -lt $kn.Count) { [double]$kn[$j + 1].t } else { [double]$Seconds })); $i = $j
    }
  }
} catch { $awLo.Clear(); $awHi.Clear() }
# 맨 앞 창 감시로만 찾은 다른 창(1초마다 기록이 못 본 짧은 것 - 알림·팝업 창이 포커스를 뺏은 때 등): 앞뒤로 조금 넓혀 FPS 계산에서 뺌(FwWin).
#  사용률·온도는 1초 단위 평균이라 그대로
$fwLo = New-Object System.Collections.Generic.List[double]; $fwHi = New-Object System.Collections.Generic.List[double]; $fwIv = @()
try {
  $fwIv = @(FwWin $fgIv @($awLo) @($awHi) $tailLo ([double]$Seconds))
  foreach ($f in $fwIv) { $fwLo.Add([double]$f.lo); $fwHi.Add([double]$f.hi); Log ('맨 앞 창 감시로만 찾은 다른 창 {0:0.00}~{1:0.00}초 {2} → 뺄 구간 {3:0.00}~{4:0.00}초' -f $f.iv.a, $f.iv.b, $f.iv.n, $f.lo, $f.hi) }
} catch { $fwLo.Clear(); $fwHi.Clear(); $fwIv = @() }
# 결과: fgSw 감시로 본 게임 창이 아닌 때 수(감시를 못 했거나 게임을 못 찾았으면 null), fgBrief 그중 다른 프로그램 창이 잠깐 먼저 앞에 온 것(FgMark 의 pop -
#  1초마다 기록이 봤든 못 봤든), fgApps 게임 창 대신 맨 앞에 온 프로그램(n 이름, c 횟수, s 초, b 잠깐 먼저 앞에 온 횟수 - 8개까지: b 가 있는 것을 먼저
#  고르고(판정·웹 앱 알림에 써서 빠지면 안 됨) 남는 자리는 오래 앞이던 것, 차례는 초 긴 것부터·같으면 이름 순)
#  pb: 1초 넘는 멈춤을 낸(그때 잠깐 앞에 온) 프로그램 - 웹 앱이 알림 창 판정 차례를 콘솔과 같게(멈춤 기록은 12개까지만 보내서 웹 앱이 다시 셀 수 없음)
$popBig = @(); try { if ($cand) { $popBig = @($cand | Where-Object { $_.pp -and $_.ms -ge 1000 -and $_.pk } | ForEach-Object { [string]$_.pk } | Select-Object -Unique) } } catch {}
$fgSw = $null; $fgBrief = $null; $fgApps = $null
if ($fgW -and $gameIds.Count) {
  $fgPop = @($fgIv | Where-Object { $_.pop })
  $fgSw = $fgIv.Count; $fgBrief = $fgPop.Count
  $agg = [ordered]@{}
  foreach ($iv in $fgIv) { foreach ($s in @($iv.seg)) { $d = [double]$s.b - [double]$s.a; if ($d -le 0) { continue }; $k = [string]$s.n; if (-not $agg.Contains($k)) { $agg[$k] = @{ c = 0; s = 0.0; b = 0 } }; $agg[$k].c += 1; $agg[$k].s += $d } }
  foreach ($iv in $fgPop) { $k = [string]$iv.k; if ($agg.Contains($k)) { $agg[$k].b += 1 } }
  if ($agg.Count) {
    $fgAll = @($agg.Keys | ForEach-Object { [pscustomobject]@{ n = [string]$_; c = $agg[$_].c; s = [double]$agg[$_].s; b = $agg[$_].b } })
    $fgApps = [object[]]@($fgAll | Sort-Object @{ Expression = { [int]($_.b -gt 0) }; Descending = $true }, @{ Expression = { $_.s }; Descending = $true }, @{ Expression = { $_.n } } | Select-Object -First 8 |
      Sort-Object @{ Expression = { $_.s }; Descending = $true }, @{ Expression = { $_.n } } | ForEach-Object { $o = [ordered]@{ n = $_.n; c = $_.c; s = (R1 $_.s); b = $_.b }; if ($_.b -gt 0 -and $popBig -contains [string]$_.n) { $o.pb = 1 }; $o })
  }
}
# 뺀 통계 계산: 빠른 계산(C#)이 되면 C#, 안 되면 PowerShell(어느 쪽으로 했는지도 돌려줌 - 진단 기록에 남김)
function ExStats($eG, $lo, $hi, $ex, $kp) {
  if ($pmCalc -eq 'cs') { try { return @{ s = [PcbPm]::StatsEx($eG.ft.ToArray(), $eG.ts.ToArray(), $tsAbs, $Seconds, $pmPre, $pmRel0, [double[]]@($lo), [double[]]@($hi), [double[]]@($ex), [double[]]@($kp), $eG.gbv.ToArray(), $eG.cbv.ToArray()); c = 'cs' } } catch {} }
  return @{ s = (PmStatsPs $eG.ft.ToArray() $eG.ts.ToArray() $tsAbs $Seconds $pmPre $pmRel0 @($lo) @($hi) @($ex) @($kp) $eG.gbv.ToArray() $eG.cbv.ToArray()); c = 'ps' }
}
try {
  if ($fps -and $pmSt -and $pmSt.useT -and $pick -and $byApp -and $gameIds.Count) {
    # Alt+Tab 으로 본 멈춤(끝내려고 나간 때의 멈춤은 따로)·게임 멈춤으로 본 멈춤의 프레임이 끝난 시각
    $exAt = @(); $exEnd = @(); $kpAt = @()
    if ($cand) {
      $exAt = @($cand | Where-Object { $_.aw -and -not $_.end } | ForEach-Object { [double]$_.x1 })
      $exEnd = @($cand | Where-Object { $_.end } | ForEach-Object { [double]$_.x1 })
      $kpAt = @($cand | Where-Object { -not $_.aw } | ForEach-Object { [double]$_.x1 })
    }
    $exMid = [bool]($awLo.Count -or $fwLo.Count -or $exAt.Count); $exTail = [bool]($null -ne $tailLo -or $exEnd.Count)
    if ($exMid -or $exTail) {
      $eG = $byApp[$pick]
      $tLo = @(); $tHi = @(); if ($null -ne $tailLo) { $tLo = @($tailLo); $tHi = @([double]$Seconds) }
      # 끝 구간만 뺀 통계(게임 창을 내려 둔 때로 뺀 시간을 셀 기준) → 다른 창 구간·Alt+Tab 멈춤까지 뺀 통계
      $stT = $pmSt; $cT = $pmCalc; $stG = $null; $cG = $null
      if ($exTail) { $r = ExStats $eG $tLo $tHi $exEnd $kpAt; $stT = $r.s; $cT = $r.c }
      if ($exMid) { $r = ExStats $eG (@($awLo) + @($fwLo) + $tLo) (@($awHi) + @($fwHi) + $tHi) ($exAt + $exEnd) $kpAt; $stG = $r.s; $cG = $r.c }
      $use = $null
      if ($exMid -and $stG.n -ge 30 -and $stG.tot -ge 2000) { $use = 'mid' }
      elseif ($exTail -and $stT.n -ge 30 -and $stT.tot -ge 2000) { $use = 'tail' }
      $was = '전체 프레임으로는 {0}fps · {1}fps · {2}%' -f (R1 ($pmSt.n * 1000.0 / $pmSt.tot)), (R1 (1000.0 / ($pmSt.s1 / $pmSt.w1))), (R1 ($pmSt.stutMs * 100 / $pmSt.tot))
      if ($use) {
        $stU = $(if ($use -eq 'mid') { $stG } else { $stT }); $cU = $(if ($use -eq 'mid') { $cG } else { $cT })
        $fG = FpsOf $stU
        foreach ($k in @('frames', 'avg', 'low1', 'low01', 'p50ms', 'p99ms', 'maxms', 'stutters', 'stutterPerMin', 'stutterTimePct', 'below60Pct', 'smoothPct', 'roughPct', 'pauseS')) { $fps[$k] = $fG[$k] }
        if ($fG.Contains('capFps')) { $fps.capFps = $fG.capFps } elseif ($fps.Contains('capFps')) { $fps.Remove('capFps') }
        if ($use -eq 'mid') { $fps.exS = R1 ([math]::Max(0.0, ($stT.tot + $stT.gapMs) - ($stG.tot + $stG.gapMs)) / 1000) }
        if ($present -and $null -ne $dispR -and $present.Contains('displayedFps')) { $present.displayedFps = R1 ($stU.n * 1000.0 / $stU.tot * $dispR) }
        if ($stU.gbN -gt 0) { $gpuBusyRatio = R1 (($stU.gbS / $stU.gbN) / ($stU.tot / $stU.n) * 100) }
        if ($stU.cbN -gt 0) { $cpuBusyRatio = R1 (($stU.cbS / $stU.cbN) / ($stU.tot / $stU.n) * 100) }
      }
      $res = $(if ($use) { ' → 평균 {0}fps · 1% 최저 {1}fps · 끊긴 시간 {2}% ({3}) · 계산 {4}' -f $fps.avg, $fps.low1, $fps.stutterTimePct, $was, $cU } else { '' })
      if ($exTail) { Log ('끝내려고 게임에서 나온 때 뺀 FPS: 마지막 게임 창 기록 {0}초 뒤 · 끝내려고 나간 때 멈춤 {1}개 · 뺀 프레임 {2}개({3}초){4}' -f $tCut, $exEnd.Count, ($pmSt.n - $stT.n), (R1 ([math]::Max(0.0, ($pmSt.tot + $pmSt.gapMs) - ($stT.tot + $stT.gapMs)) / 1000)), $(if ($use -eq 'tail') { $res } else { '' })) }
      if ($exMid) {
        if ($use -eq 'mid') { Log ('게임 창을 내려 둔 때 뺀 FPS: 다른 창 구간 {0}개{5} · Alt+Tab 멈춤 {1}개 · 뺀 프레임 {2}개({3}초){4}' -f ($awLo.Count + $fwLo.Count), $exAt.Count, ($stT.n - $stG.n), $fps.exS, $res, $(if ($fwLo.Count) { '(맨 앞 창 감시로만 찾은 짧은 것 {0}개)' -f $fwLo.Count } else { '' })) }
        else { Log ('게임 창을 내려 둔 때 뺀 FPS: 남는 게임 프레임이 너무 적어(프레임 {0}개) {1} · 계산 {2}' -f $stG.n, $(if ($use) { '끝내려고 나온 때만 빼고 계산' } else { '전체 프레임으로 계산' }), $cG) }
      }
    }
  }
} catch { Log ('게임 창을 내려 둔 때 뺀 FPS 계산 실패: ' + $_.Exception.Message) }
# CPU·그래픽 사용률, 그래픽 온도·전력·메모리 클럭 평균, 그래픽 클럭 처음·끝, 클럭 제한 시간도 게임 창이 맨 앞이던 때만으로(병목 판정도 이 값.
#  CPU 클럭 처음·끝도 아래에서 같은 기록으로 - 뺀 1초 기록 번호 $tlDrop):
#  1초마다 기록은 그 앞 1초쯤을 잰 값이라 다른 창 구간의 양 끝 기록(앞뒤 게임 창 기록)까지, nvidia-smi 줄은 측정 시작과 시각이 1초 안쪽으로
#  어긋날 수 있어 앞뒤 1초를 더 뺌. 최고값·그래프는 전체 그대로. 남는 기록이 5개 아래면 전체로.
#  usageExS: 이렇게 계산했다는 표시이자 뺀 1초마다 기록 수, usageExK: 그렇게 다시 낸 것(gu 그래픽 사용률, tmp·pw 그래픽 온도·전력 평균,
#  gclk 그래픽 클럭 처음·끝, rsn 클럭 제한 시간, 아래 cclk CPU 클럭 처음·끝 - 결과 창·웹 앱 안내가 다시 낸 것만 말하게)
$cpuAvgU = Avg $cpuA; $coreAvgU = Avg $coreA; $usageExS = $null; $tlDrop = @{}; $rsnU = $false; $usageExK = New-Object System.Collections.Generic.List[string]
try {
  if ($awLo.Count) {
    $tlK = New-Object System.Collections.ArrayList; $nvK = New-Object System.Collections.Generic.List[int]
    for ($ti = 0; $ti -lt $tl.Count; $ti++) { $sk = $tl[$ti]; $x = [double]$sk.t; $hit = $false; for ($w = 0; $w -lt $awLo.Count; $w++) { if ($x -ge $awLo[$w] -and $x -le $awHi[$w]) { $hit = $true; break } }; if ($hit) { $tlDrop[$ti] = $true } else { [void]$tlK.Add($sk) } }
    for ($rw = 0; $rw -lt $nvT.Count; $rw++) { $hit = $false; for ($w = 0; $w -lt $awLo.Count; $w++) { if ($rw -gt $awLo[$w] - 1 -and $rw -lt $awHi[$w] + 1) { $hit = $true; break } }; if (-not $hit) { $nvK.Add($rw) } }
    $tlKn = @($tlK | Where-Object { $null -ne $_.cpu -or $null -ne $_.core -or $null -ne $_.gpu }).Count
    if ($tlKn -ge 5 -and (-not $gpuUseNv -or $nvK.Count -ge 5)) {
      $was = 'CPU {0}% · 바쁜 코어 {1}% · 그래픽 {2}% · 전력 {3}W' -f (LogV $cpuAvgU), (LogV $coreAvgU), (LogV $gpu.utilAvg), (LogV $gpu.powerAvg)
      # 새 값을 모두 구한 뒤에 바꿈(중간에 실패하면 전체 값 그대로)
      $u = [ordered]@{}
      $u.utilAvg = $(if ($gpuUseNv) { Avg @($nvK | ForEach-Object { $nvU[$_] }) } else { Avg @($tlK | ForEach-Object { $_.gpu }) })
      if ($nvK.Count -ge 5) {
        if ($null -ne $gpu.tempAvg) { $u.tempAvg = Avg @($nvK | ForEach-Object { $nvT[$_] }) }
        if ($null -ne $gpu.powerAvg) { $u.powerAvg = Avg @($nvK | ForEach-Object { $nvP[$_] }) }
        if ($null -ne $gpu.vramUsedAvg -and $nvM.Count -eq $nvT.Count) { $v = Avg @($nvK | ForEach-Object { $nvM[$_] }); if ($null -ne $v) { $u.vramUsedAvg = [int]$v } }
        if ($null -ne $gpu.memClockAvg -and $nvMc.Count -eq $nvT.Count) { $v = Avg @($nvK | ForEach-Object { $nvMc[$_] }); if ($null -ne $v) { $u.memClockAvg = [int]$v } }
        if ($null -ne $gpu.clockStart) {
          $kC = @($nvK | ForEach-Object { $nvC[$_] })
          if ($kC.Count -ge 6) { $th = [math]::Max(1, [int][math]::Floor($kC.Count / 3)); $u.clockStart = Avg ($kC[0..($th - 1)]); $u.clockEnd = Avg ($kC[($kC.Count - $th)..($kC.Count - 1)]) }
        }
        if ($null -ne $gpu.powerCapPct -and $nvR.Count -eq $nvT.Count) {
          $kR = @($nvK | ForEach-Object { $nvR[$_] } | Where-Object { $null -ne $_ })
          if ($kR.Count) {
            $u.powerCapPct = R1 (@($kR | Where-Object { ($_ -band 0x4) -ne 0 }).Count * 100.0 / $kR.Count)
            $u.thermalPct = R1 (@($kR | Where-Object { ($_ -band 0x60) -ne 0 }).Count * 100.0 / $kR.Count)
            $u.hwSlowPct = R1 (@($kR | Where-Object { ($_ -band 0x88) -ne 0 }).Count * 100.0 / $kR.Count)
          }
        }
      }
      $cpuU = Avg @($tlK | ForEach-Object { $_.cpu }); $coreU = Avg @($tlK | ForEach-Object { $_.core })
      foreach ($k in @($u.Keys)) { if ($null -ne $u[$k]) { $gpu[$k] = $u[$k] } }
      $rsnU = $null -ne $u.powerCapPct
      # 그래픽 클럭 처음·끝을 다시 내지 못하면(남는 nvidia-smi 줄이 적음) 전체 값에는 다른 창 때 쉬던 클럭이 섞여 발열 판정을 잘못 낼 수 있어 뺌(CPU 클럭 처음·끝과 같게)
      if ($null -ne $u.utilAvg) { $usageExK.Add('gu') }
      if ($null -ne $u.tempAvg) { $usageExK.Add('tmp') }; if ($null -ne $u.powerAvg) { $usageExK.Add('pw') }
      if ($null -ne $u.clockStart) { $usageExK.Add('gclk') } elseif ($null -ne $gpu.clockStart) { $gpu.Remove('clockStart'); $gpu.Remove('clockEnd') }
      if ($rsnU) { $usageExK.Add('rsn') }
      if ($null -ne $cpuU) { $cpuAvgU = $cpuU }; if ($null -ne $coreU) { $coreAvgU = $coreU }
      $usageExS = $tl.Count - $tlK.Count
      Log ('게임 창을 내려 둔 때 뺀 사용률: 1초마다 기록 {0}개 중 {1}개 · nvidia-smi {2}줄 중 {3}줄 뺌 → CPU {4}% · 바쁜 코어 {5}% · 그래픽 {6}% · 전력 {7}W (전체로는 {8})' -f $tl.Count, $usageExS, $nvT.Count, ($nvT.Count - $nvK.Count), (LogV $cpuAvgU), (LogV $coreAvgU), (LogV $gpu.utilAvg), (LogV $gpu.powerAvg), $was)
    } else { Log ('게임 창을 내려 둔 때 뺀 사용률: 남는 기록이 너무 적어(1초마다 기록 {0}개 · nvidia-smi {1}줄) 전체로 계산' -f $tlKn, $nvK.Count) }
  }
} catch { $cpuAvgU = Avg $cpuA; $coreAvgU = Avg $coreA; $usageExS = $null; $tlDrop = @{}; $rsnU = $false; $usageExK.Clear(); Log ('게임 창을 내려 둔 때 뺀 사용률 계산 실패: ' + $_.Exception.Message) }
$verd = New-Object System.Collections.ArrayList
$bottle = '판단 어려움'
$gu = $gpu.utilAvg; $ca = $coreAvgU
# 게임 자체·드라이버 FPS 제한(서든 200 등)에 붙어 있는지 (웹 앱 판정과 같은 기준, 그래픽이 꽉 차지 않았을 때):
#  흔한 상한값·모니터 주사율·리플렉스/G-SYNC 자동 제한(주사율 - 주사율²/3600: 144Hz→138) ±2.5fps,
#  목록에 없는 값(117·141 등)이라도 프레임 시간이 거의 일정하면 그 값(둘 다 GPU Busy 90% 이상이면 그래픽 한계일 수 있어 뺌 - 그래픽 병목 기준과 같게,
#  85~90% 는 그래픽에 여유가 있어 제한으로 봄)
# 제한기의 대기 시간은 CPU 사용률·CPU Busy 로 잡혀 CPU 병목처럼 보이므로 제한을 CPU 보다 먼저 봄
$capAt = $null
if ($fps -and $fps.avg -and -not ($null -ne $gu -and $gu -ge 90) -and -not ($null -ne $gpuBusyRatio -and $gpuBusyRatio -ge 90)) {
  $capList = @(60, 75, 100, 120, 144, 165, 200, 240, 300, $hz); if ($hz -gt 60) { $capList += [int][math]::Round($hz - $hz * $hz / 3600) }
  foreach ($c in $capList) { if ($c -and [math]::Abs($fps.avg - $c) -lt 2.5) { $capAt = $c; break } }
  if (-not $capAt -and $fps.capFps -and -not ($null -ne $gpuBusyRatio -and $gpuBusyRatio -ge 90)) { $capAt = $fps.capFps }
}
if ($null -ne $gu) {
  if ($gu -ge 90) { $bottle = '그래픽' }
  elseif ($capAt) { $bottle = ('프레임 제한 {0}fps(게임·드라이버 FPS 제한 또는 수직 동기화)' -f $capAt) }
  elseif ($null -ne $ca -and $ca -ge 85) { $bottle = 'CPU' }
  elseif ($gu -lt 75) { $bottle = 'CPU 또는 게임 엔진' }
  else { $bottle = '여유 있음' }
}
if ($null -ne $gpuBusyRatio) { if ($gpuBusyRatio -ge 90) { $bottle = '그래픽' } elseif ($gpuBusyRatio -lt 70 -and $bottle -eq '그래픽') { $bottle = 'CPU 또는 게임 엔진' } }
if ($null -ne $gpuBusyRatio -and $null -ne $cpuBusyRatio -and $gpuBusyRatio -lt 75 -and $cpuBusyRatio -ge 85 -and -not $capAt) { $bottle = 'CPU' }
# 게임 화면이 모니터 최고 주사율보다 낮게 나옴 (웹 앱 판정과 같은 기준):
#  바탕 화면 주사율 자체가 낮음(창 모드 게임은 바탕 화면을 따라감) / 바탕 화면은 높은데 전체 화면 게임이 낮은 주사율로 바꿈 /
#  게임 해상도(늘려 쓰는 4:3 등)에서는 모니터가 높은 주사율을 못 냄 / 바탕 화면과 같은 해상도인데 낮음(케이블·단자 한계)
$hzTopWord = $(if ($hzMaxAny -and $hzTop -and $hzMaxAny -gt $hzTop) { '이 해상도 최고' } else { '모니터 최고' })
if ($hz -and $hzTop -ge 100 -and $hz -le $hzTop - 10) {
  if ($hzDesk -and $hzDesk -le $hz + 2) {
    [void]$verd.Add(('바탕 화면 주사율이 {0}Hz로 되어 있음({2} {1}Hz) - 디스플레이 설정 → 고급 디스플레이 → 새로 고침 빈도를 {1}Hz로(창 모드 게임은 바탕 화면 주사율을 따라감, 노하드는 서버 이미지에서)' -f $hzDesk, $hzTop, $hzTopWord))
  } else {
    [void]$verd.Add(('게임 화면이 {0}Hz로 나옴({1}{4} {2}Hz) - 게임 옵션의 화면 주사율(새로 고침 빈도)을 가장 높게, NVIDIA 제어판 → 3D 설정 관리 → 선호하는 재생 빈도: 사용 가능한 최고 빈도{3}' -f $hz, $(if ($hzDesk) { '바탕 화면 {0}Hz, ' -f $hzDesk } else { '' }), $hzTop, $(if ($hzDesk) { '' } else { '(바탕 화면 주사율도 낮으면 디스플레이 설정에서 {0}Hz로)' -f $hzTop }), $hzTopWord))
  }
} elseif ($hz -and $hzMaxAny -ge 100 -and $hzMaxRes -gt 1 -and $hzMaxRes -lt 100 -and $hz -le $hzMaxAny - 10) {
  if ($deskW -and $resW -eq $deskW -and $resH -eq $deskH) {
    [void]$verd.Add(('바탕 화면과 같은 해상도 {0}x{1}에서 {2}Hz까지만 나옴(다른 해상도는 {3}Hz까지) - 케이블·단자 한계일 수 있음: DP 케이블로 그래픽카드 DP 단자에 연결(HDMI는 2.0 이상)' -f $resW, $resH, $hzMaxRes, $hzMaxAny))
  } else {
    [void]$verd.Add(('게임 해상도 {0}x{1}에서는 모니터가 {2}Hz까지만 나옴(모니터 최고 {3}Hz) - NVIDIA 제어판 → 바탕 화면 크기 및 위치 조정 → 크기 조정 모드: 전체 화면, 크기 조정 수행: GPU, "게임 및 프로그램에서 설정한 크기 조정 모드 무시" 체크 후 게임에서 {3}Hz 선택' -f $resW, $resH, $hzMaxRes, $hzMaxAny))
  }
}
# 판정 문구의 주사율 이름: 측정 중 게임 화면 모드를 읽었으면 '게임 화면', 못 읽었으면(예전 방식) '모니터'
$hzWord = $(if ($hzTop) { '게임 화면' } else { '모니터' })
if ($fps) {
  if ($hz -and $fps.avg -lt $hz * 0.9 -and -not $capAt) { [void]$verd.Add(('평균 {0}fps로 {3} {1}Hz보다 낮음 (병목: {2})' -f $fps.avg, $hz, $bottle, $hzWord)) }
  # 60~165 에 묶이고 모니터가 더 빠르면 보통 게임 옵션의 FPS 제한·수직 동기화 설정 (200·240·300 은 게임 엔진 상한인 경우가 많아 알리지 않음)
  if ($capAt -and $hz -and $capAt -lt $hz * 0.9 -and $capAt -le 165) { [void]$verd.Add(('FPS가 {0}에 묶여 있음({2} {1}Hz) - 게임 옵션의 FPS 제한·수직 동기화, 그래픽 드라이버의 최대 프레임 속도 설정 확인' -f $capAt, $hz, $hzWord)) }
  if ($fps.stutterPerMin -ge 6) { [void]$verd.Add(('끊김(스터터) 분당 {0}회 - 저장 장치·백그라운드 프로그램·램 확인' -f $fps.stutterPerMin)) }
  if ($fps.low1 -lt $fps.avg * 0.5) { [void]$verd.Add(('1% 최저 {0}fps가 평균의 절반 미만 - 순간 프레임 급락' -f $fps.low1)) }
  if ($fps.stutterTimePct -ge 2 -and $fps.stutterPerMin -lt 6) { [void]$verd.Add(('끊긴 프레임이 전체 시간의 {0}% - 짧지만 큰 멈춤, 저장 장치·백그라운드 프로그램 확인' -f $fps.stutterTimePct)) }
  if ($fps.freezeN -ge 1) {
    # 1초 넘는 멈춤 중 Alt+Tab 이 아닌 것이 있으면 그것만 세고 가장 긴 시간도 그것으로(게임 창을 내려 둔 때는 몇 번 뺐는지 덧붙임).
    #  다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창) 때의 멈춤이 있으면 '게임 창이 뒤에 있던 때'로 묶고 '문제 아니에요' 대신 아래 다른 프로그램 창 판정을 가리킴
    $bkW = $(if ($frz1Pop) { '게임 창이 뒤에 있던' } else { '게임 창을 내려 둔' })
    if ($false -eq $frzBigAway -and $frz1N) { $fz = ('게임 화면이 1초 넘게 멈춘 적 {0}번(가장 길게 {1}초{2})' -f $frz1N, (R1 ($frz1Ms / 1000)), $(if ($fps.freezeN -gt $frz1N) { ', {1} 때 {0}번은 뺌' -f ($fps.freezeN - $frz1N), $bkW } else { '' })) }
    else { $fz = ('게임 화면이 1초 넘게 멈춘 적 {0}번(가장 길게 {1}초)' -f $fps.freezeN, (R1 ($fps.freezeMaxMs / 1000))) }
    if ($true -eq $frzBigAway) {
      if ($frz1Pop -and $frz1Pop -ge $fps.freezeN) { $fz += ' - 다른 프로그램 창이 잠깐 게임 창 앞에 온 때예요(아래 판정 참고)' }
      elseif ($frz1Pop) { $fz += (' - 모두 게임 창이 뒤에 있던 때예요(그중 {0}번은 다른 프로그램 창이 잠깐 게임 창 앞에 온 때 - 아래 판정 참고, 나머지는 게임 창을 내려 둔(Alt+Tab) 때라 문제 아니에요)' -f $frz1Pop) }
      else { $fz += ' - 모두 게임 창을 내려 둔(Alt+Tab) 때라 문제 아니에요' }
    }
    elseif ($null -eq $frzBigAway -and $null -ne $awayS -and $awayS - $awayPopS -ge 3) { $fz += ' - 게임을 내려 둔(Alt+Tab) 시간일 수 있어요' }
    else { $fz += ' - 저장 장치·램 부족·그래픽 드라이버 오류(이벤트 뷰어의 디스플레이 드라이버 기록) 확인' }
    [void]$verd.Add($fz)
  }
  if ($fps.roughPct -ge 10) { [void]$verd.Add(('프레임 시간이 고르지 않음(앞 프레임과 8ms 넘게 차이 {0}%) - 화면이 덜컥거려 보일 수 있음' -f $fps.roughPct)) }
}
if ($present) {
  if ($present.mode -match '^Composed: Copy') { [void]$verd.Add(('게임이 창 모드(복사 방식: {0})로 실행 중 - 게임 옵션을 전체 화면으로 바꾸면 FPS·입력 지연이 좋아져요' -f $present.mode)) }
  if ($present.vsync -and $fps -and $hz -and $fps.avg -lt $hz * 0.9) { [void]$verd.Add('수직 동기화(V-Sync) 켜짐 + FPS가 주사율보다 낮음 - 프레임이 반토막으로 떨어지거나 입력 지연이 커질 수 있어요. 게임·드라이버에서 끄세요') }
  if ($null -ne $present.droppedPct -and $present.droppedPct -ge 10 -and $fps -and $hz -and $fps.avg -lt $hz) { [void]$verd.Add(('화면에 못 나간 프레임 {0}% (FPS가 주사율보다 낮은데도) - 창 모드·수직 동기화·오버레이 프로그램 확인' -f $present.droppedPct)) }
}
$uW = $(if ($usageExK -contains 'pw') { '사용률·전력' } else { '사용률' })  # 게임 창이 맨 앞이던 때만으로 다시 낸 것(전력은 nvidia-smi 전력 값이 있고 줄이 남을 때만)
# 게임 창이 맨 앞에 없던 시간: 다른 프로그램 창이 잠깐 앞에 온 때 찍힌 기록($awayPopS - 아래 알림 창 판정)은 빼고 3초 이상이면(문구의 초는 전체)
if ($null -ne $awayS -and $awayS - $awayPopS -ge 3) { [void]$verd.Add(('측정 중 {0}초 동안 게임 창이 맨 앞에 없었어요(Alt+Tab·다른 창) - {1}. 측정 중에는 게임만 하세요' -f $awayS, $(if ($fps -and $null -ne $fps.exS -and $null -ne $usageExS) { 'FPS·1% 최저·끊김·' + $uW + '은 그 시간을 빼고 계산했어요(그래프에는 그대로 나와요)' } elseif ($fps -and $null -ne $fps.exS) { 'FPS·1% 최저·끊김은 그 시간을 빼고 계산했지만 사용률·온도에는 섞였을 수 있어요' } elseif ($null -ne $usageExS) { $(if ($fps) { $uW + '은 그 시간을 빼고 계산했지만 FPS는 낮게 기록됐을 수 있어요' } else { $uW + '은 그 시간을 빼고 계산했어요' }) } else { '그동안 FPS·사용률이 낮게 기록됐을 수 있어요' }))) }
# 다른 프로그램 창이 잠깐 게임 창 앞에 온 때(FgMark 의 pop - 알림·팝업 창이 포커스를 뺏은 때, 1초마다 기록이 봤든 못 봤든): 먼저 앞에 온 프로그램별 횟수
#  (1초 넘는 멈춤을 낸 프로그램 먼저, 그다음 많은 것부터, 같으면 오래 앞이던 것·이름 순으로 3개까지). 이 점검 프로그램 창·윈도우 셸은 안 셈.
#  안티치트는 이름에 표시하고, 안티치트·PC방 관리 프로그램(이름으로 다 알 수 없음)은 빼지 말고 알림 설정만 보라고 덧붙임(함께 돈 프로그램 판정과 같게)
$fgPopA = @(@($fgApps) | Where-Object { $null -ne $_ -and $_.b -gt 0 } | Sort-Object @{ Expression = { [int]($popBig -contains [string]$_.n) }; Descending = $true }, @{ Expression = { [int]$_.b }; Descending = $true }, @{ Expression = { [double]$_.s }; Descending = $true }, @{ Expression = { [string]$_.n } })
if ($fgPopA.Count) {
  $fwNm = @($fgPopA | Select-Object -First 3 | ForEach-Object { '{0}{1} {2}번' -f $_.n, $(if (([string]$_.n -replace '\.(des|aes|xem)$', '') -match $bgAcRx) { '(안티치트)' } else { '' }), $_.b }) -join ', '
  [void]$verd.Add(('측정 중 다른 프로그램 창이 잠깐 게임 창 앞에 왔어요({0}) - 알림·팝업 창이 게임 창을 가리면 끊기거나 전체 화면이 풀려요{1}. 직접 바꾼 게 아니면 그 프로그램의 알림을 끄거나 시작 프로그램에서 빼세요(안티치트·PC방 관리 프로그램은 빼지 말고 알림 설정만 확인)' -f $fwNm, $(if ($fps -and $null -ne $fps.exS) { '(FPS·1% 최저·끊김은 그 때를 빼고 계산했어요)' } else { '' })))
}
if ($latency -and $latency.med -ge 50) { [void]$verd.Add(('입력 지연(마우스·키보드→화면) 중간 {0}ms - 게임 옵션의 저지연 모드(엔비디아 리플렉스 등)·전체 화면·수직 동기화 끄기 확인' -f $latency.med)) }
if ($gpu.tempMax -ge 85) { [void]$verd.Add(('그래픽카드 최고 {0}°C - 먼지 청소·팬 확인' -f $gpu.tempMax)) }
if ($gpu.clockStart -and $gpu.clockEnd -and $gpu.clockEnd -lt $gpu.clockStart * 0.9 -and $gpu.tempMax -ge 80) { [void]$verd.Add(('그래픽 클럭이 {0}→{1}MHz로 떨어짐 - 발열로 성능 저하(스로틀링) 의심' -f $gpu.clockStart, $gpu.clockEnd)) }
# CPU 클럭: 처음(4~18초)과 마지막 1/3 비교. 28초쯤부터 크게 떨어지면 PL1(장기 전력) 제한이나 발열 의심.
#  사용률을 게임 창이 맨 앞이던 때만으로 계산했으면 클럭도 그 기록만으로(다른 창을 보던 동안은 CPU 가 쉬어 클럭이 낮아 떨어진 것처럼 보임 - 그래프는 전체).
#  drop: 뺄 1초 기록 번호. 클럭을 잰 기록이 30개 아래거나 처음·끝 칸 중 하나가 비면 아무것도 안 돌려줌, 아니면 처음·끝 두 값
function ClkEnds($clkA, $drop) {
  $v = @($clkA)
  if ($drop -and $drop.Count) { $cl = New-Object System.Collections.ArrayList; for ($ci = 0; $ci -lt $v.Count; $ci++) { if (-not $drop.ContainsKey($ci)) { [void]$cl.Add($v[$ci]) } }; $v = @($cl) }
  if (@($v | Where-Object { $_ -gt 0 }).Count -lt 30) { return }
  $a = Avg ($v[4..17] | Where-Object { $_ -gt 0 }); $b = Avg ($v[([int]($v.Count * 2 / 3))..($v.Count - 1)] | Where-Object { $_ -gt 0 })
  if ($null -eq $a -or $null -eq $b) { return }
  return @($a, $b)
}
$clkA = @($tl | ForEach-Object { $_.clk }); $clkStart = $null; $clkEnd = $null
$ce = @(ClkEnds $clkA $(if ($null -ne $usageExS) { $tlDrop } else { $null }))
if ($ce.Count -eq 2) {
  $clkStart = $ce[0]; $clkEnd = $ce[1]; if ($null -ne $usageExS) { $usageExK.Add('cclk') }
  if ($clkEnd -lt $clkStart * 0.85 -and $coreAvgU -ge 50) { [void]$verd.Add(('게임 중 CPU 클럭이 {0}→{1}MHz로 떨어짐 - 전원 제한(PL1: K 없는 인텔은 65W로 묶이는 경우 많음)이나 CPU 발열 확인' -f $clkStart, $clkEnd)) }
}
# nvidia-smi 판정: 발열·하드웨어 감속·VRAM 부족·PCIe 레인 부족
if ($gpu.thermalPct -ge 10) { [void]$verd.Add(('그래픽카드가 발열로 클럭을 낮춘 시간 {0}% - 먼지 청소·팬·서멀 확인' -f $gpu.thermalPct)) }
if ($gpu.hwSlowPct -ge 5) { [void]$verd.Add(('그래픽카드 하드웨어 감속 {0}% - 보조 전원 케이블·파워 용량·전원부 확인' -f $gpu.hwSlowPct)) }
if ($gpu.vramUsedMax -and $gpu.vramTotal -and $gpu.vramUsedMax -ge $gpu.vramTotal * 0.95) { [void]$verd.Add(('그래픽 메모리(VRAM) 거의 가득 참 ({0}/{1}MB) - 텍스처 옵션 낮추기' -f $gpu.vramUsedMax, $gpu.vramTotal)) }
if ($gpu.pcieWidth -and $gpu.pcieWidthMax -and $gpu.pcieWidth -lt $gpu.pcieWidthMax) { [void]$verd.Add(('그래픽카드 PCIe 연결 x{0} (최대 x{1}) - 슬롯을 끝까지 꽂았는지·라이저 케이블·메인보드 첫 번째 슬롯 확인' -f $gpu.pcieWidth, $gpu.pcieWidthMax)) }
if ((Mx $memA) -ge 90) { [void]$verd.Add(('메모리 사용 최고 {0}% - 램 부족으로 끊김 가능' -f (Mx $memA))) }
# 함께 돈 프로그램: 끄라고 하기보다 확인하라고(안티치트·PC방 관리 프로그램은 필요)
$bgC = @($bgList | Where-Object { $_.cpu -ge 10 -and -not $_.ac })
if ($bgC.Count) { [void]$verd.Add(('측정 중 다른 프로그램이 CPU를 많이 씀: {0} - 게임과 상관없는 프로그램이면 끄거나 시작 프로그램에서 빼세요(안티치트·PC방 관리 프로그램은 그대로)' -f (($bgC | Select-Object -First 3 | ForEach-Object { '{0} {1}%' -f (BgName $_), $_.cpu }) -join ', '))) }
$bgE = @($bgList | Where-Object { $_.enc -ge 3 })
if ($bgE.Count) { [void]$verd.Add(('그래픽카드 영상 인코더(녹화·방송)를 쓰는 프로그램: {0} - NVIDIA 앱의 인스턴트 리플레이·녹화, 디스코드·OBS 방송을 끄세요' -f (($bgE | Select-Object -First 3 | ForEach-Object { '{0} {1}%' -f (BgName $_), $_.enc }) -join ', '))) }
$bgF = @($bgList | Where-Object { $_.fps -ge 20 })
if ($bgF.Count) { [void]$verd.Add(('게임 말고 화면을 계속 그린 프로그램: {0} - 영상·광고·움직이는 배경화면이면 끄세요' -f (($bgF | Select-Object -First 3 | ForEach-Object { '{0} 약 {1}fps' -f (BgName $_), [math]::Round($_.fps) }) -join ', '))) }
# 응답이 하나도 없으면(100% 손실) 핑 차단이거나 연결 끊김 → 불안정과 구분
# 120번 넘게 재므로 한 번 손실(1% 미만)은 공유기 특성일 수 있어 제외 (웹 판정과 같음)
if ($ping.gw -and $ping.gw.loss -ge 100) { [void]$verd.Add('게임 중 게이트웨이 핑 응답 없음 - 공유기·스위치가 핑을 막았거나 연결 문제(게임이 정상이면 핑 차단)') }
elseif ($ping.gw -and ($ping.gw.loss -ge 2 -or ($ping.gw.avg -gt 5))) { [void]$verd.Add(('게임 중 게이트웨이 핑 이상(평균 {0}ms, 손실 {1}%) - 매장 안 네트워크 문제' -f $ping.gw.avg, $ping.gw.loss)) }
if ($ping.ext -and $ping.ext.loss -ge 100) { [void]$verd.Add('게임 중 외부(KT DNS) 핑 응답 없음 - 방화벽의 핑 차단 또는 인터넷 끊김(게임이 정상이면 핑 차단)') }
elseif ($ping.ext -and ($ping.ext.loss -ge 2 -or $ping.ext.spikes -ge 3)) { $sp = ''; if ($null -ne $ping.ext.spikes) { $sp = (', 튐 {0}회' -f $ping.ext.spikes) }; [void]$verd.Add(('게임 중 외부 핑 불안정(손실 {0}%{1})' -f $ping.ext.loss, $sp)) }
# 측정 중 윈도우 이벤트(종류별로 한 줄)
if ($null -ne $evList -and $evN.Count) {
  # 프로그램 이름: 오류 종료(… 이름: X.exe,)·응답 없음(영문 The program X.exe version, 한글 X.exe 프로그램 버전) 모양부터, 아니면 .exe 로 끝나는 낱말
  $evApps = @($evList | Where-Object { $_.k -eq 'app' } | ForEach-Object { if ($_.exe) { $_.exe } elseif ($_.msg -match '(?:name|이름):\s*([^,]+?\.exe)' -or $_.msg -match 'program\s+(.+?\.exe)\s+version' -or $_.msg -match '^(.+?\.exe)\s+프로그램' -or $_.msg -match '([^\s\\/:,"()]+\.exe)') { $matches[1].Trim() } } | Select-Object -Unique)
  # 잰 게임 이름을 맨 앞에(3개까지)
  $evApps = @(@(@($evApps | Where-Object { $evGm -contains ([string]$_).ToLowerInvariant() }) + @($evApps | Where-Object { $evGm -notcontains ([string]$_).ToLowerInvariant() })) | Select-Object -First 3)
  $evTxt = [ordered]@{
    drv = '측정 중 그래픽 드라이버 오류·응답 중지 {0}번(윈도우 이벤트) - 화면 멈춤·검은 화면의 원인: 그래픽 드라이버를 지우고(DDU) 다시 설치, 그래픽 오버클럭 끄기, 보조 전원 케이블·파워 확인'
    iscsi = '측정 중 노하드(iSCSI) 연결 오류 {0}번(윈도우 이벤트) - 게임이 멈춘 원인일 수 있어요: 노하드 서버 부하·디스크, 랜 케이블·스위치 포트 확인'
    disk = '측정 중 저장 장치 오류 {0}번(윈도우 이벤트) - SSD·HDD 상태(CrystalDiskInfo)·케이블 확인, 노하드면 서버 디스크 확인'
    whea = '측정 중 하드웨어 오류 보고(WHEA) {0}번 - 오버클럭·XMP를 끄고 다시 재 보기, 그래픽카드·램 다시 꽂기, 바이오스 업데이트'
    mem = '측정 중 윈도우가 메모리 부족을 알림 {0}번 - 램 증설, 가상 메모리(페이지 파일) 자동 관리 확인'
    app = '측정 중 프로그램 응답 없음·오류 종료 {0}번{1} - 게임이면 게임 파일 검사(복구)·그래픽 드라이버 확인'
    nic = '측정 중 랜카드 연결 끊김·재설정 {0}번 - 랜 케이블·스위치 포트, 랜카드 절전 기능(에너지 효율 이더넷) 끄기'
    cpu = '측정 중 바이오스(펌웨어)가 CPU 속도를 제한함 {0}번 - CPU 쿨러·서멀, 바이오스 전원 설정 확인'
  }
  foreach ($kk in @($evTxt.Keys)) { if ($evN.Contains($kk)) { [void]$verd.Add(($evTxt[$kk] -f $evN[$kk], $(if ($kk -eq 'app' -and $evApps.Count) { ': ' + ($evApps -join ', ') } else { '' }))) } }
}
# 멈춤 기록과 겹친 저장 장치 응답·CPU(게임 창을 내려 둔 때는 빼고. 메모리·VRAM 은 위 판정에 이미 나옴)
$frzOn = @($frzList | Where-Object { @($_.why) -notcontains 'away' })
$fd = @($frzOn | Where-Object { $_.dlat -ge 50 })
if ($fd.Count) { [void]$verd.Add(('게임 화면이 0.2초 넘게 멈춘 때 {0}번이 저장 장치 응답이 느려진 때(최고 {1}ms)와 겹침 - 노하드는 서버 디스크·네트워크 부하, SSD·HDD는 상태 확인' -f $fd.Count, (Mx @($fd | ForEach-Object { $_.dlat })))) }
$fc = @($frzOn | Where-Object { $_.cpu -ge 95 })
if ($fc.Count) { [void]$verd.Add(('게임 화면이 0.2초 넘게 멈춘 때 {0}번이 CPU 사용률 95% 넘은 때와 겹침 - 함께 돈 프로그램(백신 검사·업데이트)·CPU 성능 확인' -f $fc.Count)) }
if (-not $verd.Count) { [void]$verd.Add('측정 중 눈에 띄는 문제가 없어요') }

# 긴 측정(멈출 때까지·10분 넘게)은 결과 코드·웹 앱 저장 공간을 아끼려고 시간별 그래프를 최대 600칸으로 줄임($tlStep 초씩 묶음).
# 평균·최저 같은 숫자 결과는 줄이기 전 값으로 계산함. 묶을 때: FPS·사용률·온도 등은 평균, 가장 긴 프레임은 최대, 핑은 최대(손실이 있었으면 손실)
$tlMax = 600; if ($env:PCB_TL_MAX -match '^\d{1,4}$' -and [int]$env:PCB_TL_MAX -ge 5) { $tlMax = [int]$env:PCB_TL_MAX }
$tlStep = [int][math]::Max(1, [math]::Ceiling($Seconds / [double]$tlMax))
function TlDown($a, $how) {
  $a = @($a)
  if ($tlStep -le 1 -or $a.Count -le 1) { return ,$a }
  $o = New-Object System.Collections.ArrayList
  for ($i = 0; $i -lt $a.Count; $i += $tlStep) {
    $n = 0; $sm = 0.0; $mx = $null; $lost = $false; $e = [math]::Min($a.Count, $i + $tlStep)
    for ($k = $i; $k -lt $e; $k++) {
      $v = $a[$k]; if ($null -eq $v) { continue }
      if ($how -eq 'ping' -and $v -lt 0) { $lost = $true; continue }
      $n++; $sm += $v; if ($null -eq $mx -or $v -gt $mx) { $mx = $v }
    }
    if ($lost) { [void]$o.Add(-1) } elseif (-not $n) { [void]$o.Add($null) } elseif ($how -eq 'avg') { [void]$o.Add([math]::Round($sm / $n, 1)) } else { [void]$o.Add($mx) }
  }
  return ,$o.ToArray()
}
$result = [ordered]@{
  v = 1; kind = 'game'; seat = $seatVal; computer = $computer; time = $stamp.ToString('yyyy-MM-dd HH:mm'); durationS = $Seconds
  app = $(if ($pmApp) { $pmApp } else { $gameExe }); admin = $isAdmin; pmUsed = [bool]$pmProc; pmNote = $pmNote; awayS = $awayS; fgSw = $fgSw; fgBrief = $fgBrief; fgApps = $fgApps; pmMode = $(if ($pmProc) { if ($pmStdout) { 'live' } else { 'file' } } else { $null }); pmCalc = $pmCalc
  cpuName = $cpuName; gpuName = $gpuName; ramGB = $ramGB; hz = $hz; resW = $resW; resH = $resH; hzMax = $hzTop; hzMaxAny = $hzMaxAny; hzDesk = $hzDesk; deskW = $deskW; deskH = $deskH
  bg = [object[]]$bgList; bgCpu = $bgCpu
  fps = $fps; gpuBusyPct = $gpuBusyRatio; cpuBusyPct = $cpuBusyRatio; present = $present; latency = $latency; bottleneck = $bottle
  cpu = [ordered]@{ avg = $cpuAvgU; max = (Mx $cpuA); coreAvg = $coreAvgU; coreMax = (Mx $coreA); clockStart = $clkStart; clockEnd = $clkEnd }
  gpu = $gpu; mem = [ordered]@{ avg = (Avg $memA); max = (Mx $memA) }; ping = $ping
  tl = [ordered]@{ vram = [object[]](TlDown $nvM 'avg'); power = [object[]](TlDown $nvP 'avg'); clk = [object[]](TlDown $clkA 'avg'); fps = [object[]](TlDown $fpsTl 'avg'); ftMax = [object[]](TlDown $ftMaxTl 'max'); cpu = [object[]](TlDown $cpuA 'avg'); core = [object[]](TlDown $coreA 'avg'); gpu = [object[]](TlDown $gpuUse 'avg'); temp = [object[]](TlDown $nvT 'avg'); mem = [object[]](TlDown $memA 'avg'); gw = [object[]](TlDown @($tl | ForEach-Object { $_.gw }) 'ping'); ext = [object[]](TlDown @($tl | ForEach-Object { $_.ext }) 'ping') }
  verdicts = [object[]]$verd
}
# tlStep: 시간별 그래프 한 칸이 몇 초인지(1초면 생략), until: 멈출 때까지 측정, trimS: 끝내려고 게임에서 나온 마지막 몇 초를 뺀 것
if ($tlStep -gt 1) { $result.tlStep = $tlStep }
if ($untilStop) { $result.until = $true; if ($trimS) { $result.trimS = $trimS } }
# usageExS: CPU·그래픽 사용률·온도·전력 평균을 게임 창이 맨 앞이던 때만으로 계산했을 때 뺀 1초마다 기록 수, usageExK: 그렇게 다시 낸 것(사용률 계산 참고)
if ($null -ne $usageExS) { $result.usageExS = $usageExS; $result.usageExK = [object[]]$usageExK }
# awayPopS: 게임 창이 맨 앞에 없던 1초 기록 중 다른 프로그램 창이 잠깐 앞에 온 때 찍힌 것(있을 때만 - 웹 앱도 그만큼 빼고 '측정 중 다른 창'을 봄)
if ($awayPopS) { $result.awayPopS = $awayPopS }
# disk: 저장 장치 응답(ms, 가장 느린 디스크) 평균·최고, tl.disk: 1초마다(묶으면 그 구간 최고). frz: 멈춤 기록(FPS 를 쟀을 때만, 없으면 빈 목록),
# frzN: 0.2초 넘게 멈춘 횟수 전체, frzAwN: 그중 게임 창을 내려서 멈춘 것, frz1N·frz1Ms: 1초 넘게 멈춘 것 중 Alt+Tab 이 아닌 것의 횟수·가장 긴 ms(1초 넘는 멈춤이 있을 때),
# frz1Pop: 1초 넘게 멈춘 것 중 다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창 - Alt+Tab 때에 들어감) 때의 횟수(있을 때만).
# ev: 측정 중 윈도우 이벤트(못 읽었으면 없음), evN: 종류별 횟수, evErr: 이벤트 로그를 못 읽었거나 일부만 읽음
if (@($dlatA | Where-Object { $null -ne $_ }).Count) { $result.disk = [ordered]@{ latAvg = (Avg $dlatA); latMax = (Mx $dlatA) } }
$result.tl.disk = [object[]](TlDown $dlatA 'max')
if ($fps) { $result.frz = [object[]]$frzList; $result.frzN = $frzN; if ($frzAwN) { $result.frzAwN = $frzAwN }; if ($null -ne $frz1N) { $result.frz1N = $frz1N; if ($frz1Ms) { $result.frz1Ms = $frz1Ms }; if ($frz1Pop) { $result.frz1Pop = $frz1Pop } } }
if ($null -ne $evList) { $result.ev = [object[]]$evList; if ($evN.Count) { $result.evN = $evN } }
if ($evErr) { $result.evErr = $true }
if ($script:measErr) { $result.mErr = $true }  # 측정 중 오류로 일찍 끝남(웹 앱이 측정 시간 옆에 표시)

$script:capture = $true
Say ''
Say '==============================================' Cyan
Say ('  게임: {0}' -f $(if ($result.app) { $result.app } else { '못 찾음(그래픽 사용량·FPS 측정 도구로 게임을 찾지 못함)' }))
# 측정 시간: 멈출 때까지·측정 중 오류로 일찍 끝난 때(결과 창에도 보이게 요약 안에)
if ($untilStop -or $script:measErr) {
  $dW = @(); if ($untilStop) { $dW += '멈출 때까지' }
  if ($script:measErr) { $dW += '측정 중 오류로 일찍 끝남 - 그때까지 잰 것으로 냈어요' } elseif ($script:finishWhy -eq 'cap') { $dW += '최대 시간이 지나 끝남' } elseif ($script:finishWhy -eq 'disk') { $dW += '임시 폴더 공간을 아끼려고 끝남' }
  if ($script:measErr) { Say ('  측정 시간: {0} ({1})' -f (DurTxt $Seconds), ($dW -join ', ')) Yellow } else { Say ('  측정 시간: {0} ({1})' -f (DurTxt $Seconds), ($dW -join ', ')) }
}
if ($fps) {
  Say ('  평균 {0}fps · 1% 최저 {1}fps · 0.1% 최저 {2}fps' -f $fps.avg, $fps.low1, $fps.low01) Green
  Say ('  프레임 시간 중간 {0}ms · 상위 1% {1}ms · 최대 {2}ms · 끊김 {3}회 (끊긴 시간 {4}%)' -f $fps.p50ms, $fps.p99ms, $fps.maxms, $fps.stutters, $fps.stutterTimePct)
  Say ('  프레임 고르기: 부드러움(앞 프레임과 2ms 미만 차이) {0}% · 덜컥거림(8ms 이상) {1}% · 60fps 아래로 떨어진 시간 {2}%' -f $fps.smoothPct, $fps.roughPct, $fps.below60Pct)
  if ($fps.exS -gt 0) { Say ('  {1} 때를 앞뒤로 넉넉히 잡아 {0}초는 FPS·1% 최저·끊김 계산에서 뺐어요(멈춘 횟수·그래프는 그대로)' -f $fps.exS, $(if ($fgBrief) { '게임 창이 뒤에 있던(Alt+Tab·다른 프로그램 창)' } else { '게임 창을 내려 둔(Alt+Tab)' })) }
  if ($fps.freezeN) { $px = ''; if ($fps.pauseS -gt 0) { $px = (' (5초 넘게 멈춘 {0}초는 FPS 계산에서 뺌)' -f $fps.pauseS) }; Say ('  화면 멈춤(1초 이상) {0}번 · 가장 길게 {1}초{2}' -f $fps.freezeN, (R1 ($fps.freezeMaxMs / 1000)), $px) Yellow }
  if ($present) {
    $vs = '알 수 없음'; if ($null -ne $present.vsync) { $vs = $(if ($present.vsync) { '켜짐' } else { '꺼짐' }) }
    $dp = ''; if ($null -ne $present.droppedPct) { $dp = (' · 화면에 못 나간 프레임 {0}% (화면 표시 {1}fps)' -f $present.droppedPct, $present.displayedFps) }
    Say ('  표시 방식: {0} · 수직 동기화 {1}{2}' -f $present.mode, $vs, $dp)
  }
  if ($latency) { Say ('  입력 지연(마우스·키보드→화면): 중간 {0}ms · 상위 5% {1}ms' -f $latency.med, $latency.p95) }
  if ($null -ne $gpuBusyRatio -or $null -ne $cpuBusyRatio) { Say ('  프레임 시간 중 그래픽 작업 {0}% · CPU 작업 {1}% (90% 넘는 쪽이 병목)' -f $gpuBusyRatio, $cpuBusyRatio) }
} else { if ($pmNote) { Say ('  FPS: 측정 안 됨 - {0}' -f $pmNote) Yellow } else { Say '  FPS: 측정 안 됨' Yellow } }
if ($frzList.Count) {
  # 멈춤 기록: 긴 것 5개를 시간순으로(전체는 웹 앱 실전 테스트 탭에)
  Say ('  멈춤 기록 - 0.2초 넘게 멈춘 때 {0}번{1}{2}:' -f $frzN, $(if ($frzAwN) { ' ({1} 때 {0}번 포함)' -f $frzAwN, $(if ($fgBrief) { '게임 창이 뒤에 있던' } else { '게임 창을 내려 둔' }) } else { '' }), $(if ($frzN -gt 5) { $(if ($frzAwN) { ' - 긴 것 5개(Alt+Tab 때는 뒤로)' } else { ' (긴 것 5개)' }) } else { '' }))
  foreach ($z in @($frzList | Sort-Object { [int]((@($_.why) -contains 'away') -and -not $_.pop) }, { -$_.ms } | Select-Object -First 5 | Sort-Object { $_.t })) {
    $st2 = @(); if ($null -ne $z.cpu) { $st2 += ('CPU {0}%' -f $z.cpu) }; if ($null -ne $z.mem) { $st2 += ('메모리 {0}%' -f $z.mem) }; if ($null -ne $z.dlat) { $st2 += ('저장 장치 {0}ms' -f $z.dlat) }; if ($z.gw -eq -1) { $st2 += '핑 손실' }
    $wt = @(@($z.why) | ForEach-Object { if ($_ -eq 'away' -and $z.pop) { '다른 프로그램 창이 잠깐 앞에 옴(맨 앞: {0})' -f $(if ($z.fg) { $z.fg } else { $z.pop }) } elseif ($_ -eq 'away' -and $z.fg) { '게임 창이 뒤에 있었음(맨 앞: {0})' -f $z.fg } else { $frzWhyKo[[string]$_] } } | Where-Object { $_ })
    Say ('    {0} {1} 멈춤 - {2}{3}' -f (Mmss $z.t), (FrzLen $z.ms), $(if ($wt.Count) { $wt -join ', ' } else { '겹친 원인 못 찾음' }), $(if ($st2.Count) { ' (' + ($st2 -join ' · ') + ')' } else { '' }))
  }
}
if ($awayS) { Say ('  게임 창이 맨 앞에 없던 시간: {0}초 / {1}초' -f $awayS, $Seconds) }
if ($fgApps) {
  # 윈도우 셸은 쉬운 이름을, 안티치트는 표시를 붙임. 모두 몇 번은 게임 창이 뒤로 간 횟수(한 번에 여러 프로그램이 차례로 앞에 올 수 있어 합과 다름)
  $fgShKo = @{ explorer = '바탕 화면·작업 표시줄'; StartMenuExperienceHost = '시작 메뉴'; SearchHost = '윈도우 검색'; SearchApp = '윈도우 검색'; SearchUI = '윈도우 검색'; ShellExperienceHost = '윈도우 알림 센터'; TextInputHost = '입력기·터치 키보드'; LockApp = '잠금 화면' }
  Say ('  게임 창 대신 맨 앞에 온 프로그램(0.05초마다 확인 · 게임 창이 아닌 때 모두 {1}번): {0}' -f (@($fgApps | Select-Object -First 4 | ForEach-Object { $fn = [string]$_.n; '{0} {1}번 {2}초' -f $(if ($fgShKo.ContainsKey($fn)) { '{0}({1})' -f $fn, $fgShKo[$fn] } elseif (($fn -replace '\.(des|aes|xem)$', '') -match $bgAcRx) { $fn + '(안티치트)' } else { $fn }), $_.c, $_.s }) -join ' · '), $fgSw)
}
if ($trimS) { Say ('  끝내려고 게임에서 나온 마지막 {0}초는 빼고 계산했어요' -f $trimS) }
if ($clkStart) { Say ('  CPU 실제 클럭: 처음 {0}MHz → 끝 {1}MHz' -f $clkStart, $clkEnd) }
Say ('  CPU 평균 {0}% (가장 바쁜 코어 평균 {1}%) · 그래픽 평균 {2}% · 메모리 최고 {3}%{4}' -f $result.cpu.avg, $result.cpu.coreAvg, $gpu.utilAvg, $result.mem.max, $(if ($null -ne $usageExS) { ' (평균은 게임 창이 맨 앞이던 때만)' } else { '' }))
if ($result.disk) { Say ('  저장 장치 응답(읽기·쓰기 한 번, 가장 느린 디스크): 평균 {0}ms · 최고 {1}ms' -f $result.disk.latAvg, $result.disk.latMax) }
if ($gpu.tempMax) { Say ('  그래픽 온도 평균 {0}°C · 최고 {1}°C' -f $gpu.tempAvg, $gpu.tempMax) }
if ($gpu.powerAvg) { $pl = ''; if ($gpu.powerLimit) { $pl = (' / 한도 {0}W' -f $gpu.powerLimit) }; Say ('  그래픽 전력 평균 {0}W · 최고 {1}W{2}' -f $gpu.powerAvg, $gpu.powerMax, $pl) }
if ($gpu.vramUsedMax) { $vt = ''; if ($gpu.vramTotal) { $vt = (' / {0}MB' -f $gpu.vramTotal) }; Say ('  그래픽 메모리(VRAM) 최대 {0}MB{1}' -f $gpu.vramUsedMax, $vt) }
if ($null -ne $gpu.powerCapPct) { Say ('  클럭 제한: 전력 한도 {0}% · 발열 {1}% · 하드웨어 감속 {2}% ({3})' -f $gpu.powerCapPct, $gpu.thermalPct, $gpu.hwSlowPct, $(if ($rsnU) { '게임 창이 맨 앞이던 때 중' } else { '측정 시간 중' })) }
if ($gpu.pcieWidth) { Say ('  PCIe: Gen{0} x{1} (최대 Gen{2} x{3}) · 드라이버 {4}' -f $gpu.pcieGen, $gpu.pcieWidth, $gpu.pcieGenMax, $gpu.pcieWidthMax, $gpu.driver) }
function PingLine($label, $o) {
  if (-not $o) { return }
  if ($null -eq $o.avg) { Say ('  {0} 핑: 응답 없음 (손실 {1}%)' -f $label, $o.loss) Yellow }
  else { Say ('  {0} 핑 평균 {1}ms · 최대 {2}ms · 손실 {3}%' -f $label, $o.avg, $o.max, $o.loss) }
}
PingLine '게이트웨이' $ping.gw
PingLine '외부(KT DNS)' $ping.ext
if ($gameSrv) { PingLine ('게임 서버({0})' -f $gameSrv) $ping.gs }
if ($hzTop) {
  # 늘려 쓰는 해상도처럼 그 해상도의 최고와 모니터 최고가 다르면 둘 다, 바탕 화면 주사율이 게임과 다르면 함께
  $hzInfo = $(if ($hzMaxAny -and $hzMaxRes -and $hzMaxAny -gt $hzMaxRes) { '이 해상도 최고 {0}Hz · 모니터 최고 {1}Hz' -f $hzMaxRes, $hzMaxAny } else { '모니터 최고 {0}Hz' -f $hzTop })
  if ($hzDesk -and $hzDesk -ne $hz) { $hzInfo += (' · 바탕 화면 {0}Hz' -f $hzDesk) }
  Say ('  게임 화면: {0}x{1} {2}Hz ({3})' -f $resW, $resH, $hz, $hzInfo)
}
if ($bgList.Count) { Say ('  측정 중 함께 돈 프로그램: {0}' -f (($bgList | Select-Object -First 5 | ForEach-Object { $o = $_; $p = @(); if ($null -ne $o.cpu) { $p += ('CPU {0}%' -f $o.cpu) }; if ($null -ne $o.enc) { $p += ('영상 인코더 {0}%' -f $o.enc) }; if ($null -ne $o.fps) { $p += ('화면 {0}fps' -f [math]::Round($o.fps)) }; '{0} {1}' -f (BgName $o), ($p -join '·') }) -join ', ')) }
if ($bgCpu -eq 'none') { Say '  프로그램별 CPU 사용량: 못 읽음(성능 카운터·프로세스 목록 모두 안 됨)' Yellow }
elseif ($bgCpu -eq 'nogame') { Say '  프로그램별 CPU 사용량: 게임 프로그램을 못 찾아 세지 않았어요(게임 자신을 다른 프로그램으로 잘못 알리지 않게)' }
elseif ($bgCpu -eq 'proc') { Say '  (프로그램별 CPU는 성능 카운터를 못 읽어 프로세스 목록으로 셌어요 - 백신처럼 보호된 프로그램은 빠질 수 있어요)' }
$evKo = [ordered]@{ drv = '그래픽 드라이버'; iscsi = '노하드 연결'; disk = '저장 장치'; whea = '하드웨어(WHEA)'; mem = '메모리 부족'; app = '프로그램 응답 없음·오류'; nic = '랜카드'; cpu = 'CPU 속도 제한' }
$evPart = $(if ($evErr) { ' (일부만 읽음 - 이벤트 로그 서비스가 늦게 답함)' } else { '' })
if ($null -eq $evList) { Say '  측정 중 윈도우 이벤트: 못 읽음(이벤트 로그 서비스가 꺼져 있거나 응답 없음)' }
elseif (-not $evList.Count) { Say ('  측정 중 윈도우 이벤트(게임 멈춤 관련 경고·오류): 없음{0}' -f $evPart) }
else { Say ('  측정 중 윈도우 이벤트(게임 멈춤 관련 경고·오류): {0}{1}' -f ((@($evKo.Keys) | Where-Object { $evN.Contains($_) } | ForEach-Object { '{0} {1}번' -f $evKo[$_], $evN[$_] }) -join ' · '), $evPart) Yellow }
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
if ($script:logW) {
  Say ('  1초마다의 기록(진단 파일): {0} - Win+R 에 붙여넣으면 열려요' -f $script:logPath)
  if ($script:logCp -and $script:logCp.st.ok) { Say ('  진단 기록 사본(공유 폴더): {0}' -f $script:logShare) }
  else { Say '  (노하드·복원 프로그램 PC 는 다시 켜면 이 기록이 지워져요 - 공유 폴더(-Share)를 정하면 거기에도 남아요)' }
}
if ($Share) {
  # 연결 안 되는 공유 폴더에서 오래 멈추지 않도록 별도 작업으로 10초까지만 기다림
  $job = Start-Job -ScriptBlock { param($sh, $fn, $cd) try { if (-not (Test-Path $sh)) { New-Item -ItemType Directory -Path $sh -Force | Out-Null }; $cd | Out-File -FilePath (Join-Path $sh $fn) -Encoding ascii -ErrorAction Stop; 'OK' } catch { 'ERR' } } -ArgumentList $Share, $fname, $code
  # 기다리는 동안에도 창이 멈추지 않게(Wait-Job 은 창 메시지를 처리하지 못함)
  if ($gui) { SetProgress '공유 폴더에 저장하는 중...' 100 '' }
  $w = [System.Diagnostics.Stopwatch]::StartNew()
  while (([string]$job.State) -in @('NotStarted', 'Running') -and $w.Elapsed.TotalSeconds -lt 10) { Pump 100 }
  $res = $null; if (([string]$job.State) -eq 'Completed') { $res = Receive-Job $job }
  Remove-Job $job -Force -ErrorAction SilentlyContinue
  if ($res -eq 'OK') { Say ('  공유 폴더에도 저장: {0}' -f (Join-Path $Share $fname)) Green } else { Say '  공유 폴더 저장 실패(권한·경로·연결 확인)' Red }
}
if ($copied) { Say '  결과 코드를 클립보드에 복사했어요. 웹 앱 [실전 테스트] 탭에 붙여넣으세요.' Green }
Say '==============================================' Cyan
Say ''
$script:capture = $false
LogEnd '결과 정리 끝(결과 창·콘솔에 표시)'
if ($gui) {
  $script:pfAllowClose = $true
  try { if ($script:pf -and -not $script:pf.IsDisposed) { $script:pf.Close(); $script:pf.Dispose() } } catch {}
  try { ShowResult $result $script:capLines $code $desk } catch { $gui = $false; [void](ShowConsole); Say ('결과 창을 열지 못했어요: {0}' -f $_.Exception.Message) Yellow }
}
# bat 으로 콘솔 모드 실행이면 결과를 읽을 수 있게 기다림(bat 은 더 이상 pause 하지 않음). 콘솔을 보여 줄 수 없으면 기다리지 않음
#  결과를 정리하는 동안 눌러 둔 키(측정을 끝내려고 Enter 를 두 번 누름 등)는 버림 - 버리지 않으면 요약이 나오자마자 창이 닫힘
if (-not $gui -and $env:PCB_BAT) { if ((ShowConsole) -or -not $env:PCB_HIDE) { try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}; try { [void](Read-Host '엔터를 누르면 닫혀요') } catch {} } }
exit 0
