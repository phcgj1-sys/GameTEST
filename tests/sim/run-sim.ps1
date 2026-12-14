# 실전 게임 테스트 모의 실행(리눅스·맥 pwsh 7 전용): 윈도우에만 있는 명령(CIM·네트워크·Start-Process·관리자 확인)을
# 가짜로 바꾸고 game-test.ps1 전체를 콘솔 모드로 끝까지 실행해 결과 코드(JSON)를 꺼내요.
# 가짜 PresentMon(fakepm.py)·nvidia-smi(fake-nvidia-smi.py)·clip(fake-clip.sh)이 실제 시간에 맞춰 기록해요.
# 사용: pwsh -NoProfile -File tests/sim/run-sim.ps1 -Scenario basic -Seconds 20 [-Out 결과.json]
# 시나리오: basic copyvsync pause hitch longfreeze capped away awaybg legacy pm19 pm20 lowhz hzaway desk60 stretch qhdlink bgload procfail nogame untilstop untilquick gameexit untilerr errshort freezelog frzmany focus noadmin nopm pmfail pmexit nonv dup (check-sim.ps1 참고)
# basic: 지난 실행의 진단 기록이 있는 상태(-prev 로 밀려나야 함)·공유 폴더(-Share) 사용(결과 파일·진단 기록 사본)
# untilstop: 멈출 때까지 측정(-UntilStop) - 28초째에 Enter, 그 전 4초는 끝내려고 이 창으로 나와 있음(나가기 직전 0.3초 멈춤 = 끝내려고 나간 때),
#  시간별 그래프는 10칸 이하로 묶음(PCB_TL_MAX). CPU 는 1초마다 40·50·60% 를 돌아가며(3초씩 묶은 칸의 평균은 50%)
# untilquick: 멈출 때까지 측정 - 게임 창이 맨 앞인 채로 28번째 기록 뒤 곧바로 Enter(끝에 다른 창 기록이 없어 잘라 낼 것이 없음). 가짜 PresentMon 은
#  그 기록 0.15초 뒤부터 멈춤 없이 백그라운드 20fps(끝내려고 나간 때) → 잘라 낸 기록이 없어도 마지막 게임 창 기록 뒤의 프레임은 빼야 함
# gameexit: 멈출 때까지 측정 중 게임이 먼저 꺼짐 - 21번째 기록 뒤에 게임 프로세스가 끝나고 런처(꺼지지 않는 프로세스, 그래픽 30%·4fps)가 맨 앞,
#  26번째 초에 Enter. 꺼진 게임을 측정 중 적어 둔 이름으로 찾고(런처를 게임으로 잡지 않음) 런처를 보던 마지막 5초는 빼야 함.
#  런처 창은 1초마다 기록 사이(21·22번째 기록의 가운데)에 먼저 맨 앞에 옴(맨 앞 창 감시만 그 순간을 봄) - 끝 구간이라 알림 창이 아님
# untilerr: 멈출 때까지 측정 중 측정 반복 안에서 예기치 않은 오류(22번째 1초 기록에서 가짜 FgPid 가 throw) - 그때까지 잰 21초로 결과를 내야 함
# errshort: 정한 시간 측정 중 10번째 1초 기록에서 같은 오류 - 9초뿐이라 결과 없이 알림만(종료 코드 0, 임시 파일 정리)
#  (측정 시간을 최대 60분으로 두면 결과의 측정 시간·맨 앞 창 감시 구간이 그때까지 늘어남)
# legacy·pm19·pm20: 옛 PresentMon 1.3(결과 파일·PresentMon 시작부터 초 시각)·1.9(표준 출력 UTF-8·QPCTime)·2.0(열 이름이 다름·화면에 못 나간
#  프레임은 DisplayedTime 0) - 셋 다 측정 시작부터 6.4초에 1.5초 멈춤
# awaybg: 테두리 없는 창 게임 - 2.6~8.6초에 다른 창이 맨 앞, 게임은 그동안 멈추지 않고 20fps(백그라운드 FPS 제한)로 계속 그림(그 프레임은 FPS 계산에서 빠져야 함)
# away: 2.6~5.6초·13.6~15.6초에 게임 창을 내려 둠(Alt+Tab) - 앞의 것 동안 게임이 화면을 안 그려 2.6초부터 4.9초 멈춤(돌아오고 1.9초 뒤 첫 프레임)
# freezelog: 멈춤 기록 - 측정 시작부터 4초에 1.5초(그때 그래픽 드라이버 오류 이벤트·저장 장치 응답 900ms), 11초에 0.6초(노하드·디스크 오류 이벤트),
#  17초에 0.25초(게임 창이 뒤에 있음·CPU 97%·메모리 93%·프로그램 응답 없음 이벤트) 멈춤. 윈도우 이벤트에는 관련 없는 것(DCOM·정보 수준·측정 전·측정 뒤)·
#  빼는 저장 장치(USB)의 디스크 오류·같은 초에 몰린 것(WHEA 3개·CPU 속도 제한 8개 → 1번)·내용 글을 처음에 못 만든 것도 섞음
# frzmany(30초): 멈춤이 많음 - 0.2~0.3초 끊김 15번, 게임 창을 내려 둔 동안(6~12번째 초) 멈춤 4번(5.9초부터 4초 1번 포함 - 3초 진짜 멈춤보다 김), 15.2초부터 3초 멈춤(멈추고 1.7초 뒤에
#  다른 창으로 감 - 멈춤에 대한 반응이라 Alt+Tab 이 아님, 그동안 D: 디스크가 끝난 것 없이 멈춤), 윈도우 이벤트 15묶음(랜카드 12가지·그래픽 드라이버·CPU 속도 제한·
#  프로그램 응답 없음 - 응용 프로그램 로그는 읽는 도중 이벤트 로그 서비스가 응답 없음 → 15초 뒤 일부만 읽음)
# focus: 알림 창 셋 - 4.6~5.8초 KakaoTalk 은 1초마다 기록도 봄(5초 기록), 나머지 둘은 맨 앞 창 감시만 봄(10.3~10.7초 KakaoTalk, 15.3초 Discord →
#  15.4초 알림 창을 닫고 바탕 화면(explorer) → 15.6초 게임). 그때 전체 화면 게임처럼 안 그려 4.6초부터 1.2초·10.3초부터 0.5초·15.3초부터 1.5초 멈춤
#  (가짜 PresentMon). 1초 기록이 본 알림 창 때는 게임 창이 맨 앞에 없던 시간 판정에서 빠져야 함(awayPopS)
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
# 검사(check-sim)가 시간 초과로 이 실행을 강제로 끝내도 작업 폴더를 지울 수 있게 경로를 남김. 오류로 끝나도 맨 끝 finally 에서 정리
if ($Out) { [IO.File]::WriteAllText($Out + '.work', $work) }
$game = $null; $holder = $null; $global:gtsimProcs = $null; $global:gtsimHelper = $null
try {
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
# 맨 앞 창 감시(0.05초마다 보는 C# 스레드)도 아래 가짜로
Patch 'function FgWStart {' 'function FgWStart_real {'
Patch 'function FgWStop {' 'function FgWStop_real {'
Patch 'function FgWRead {' 'function FgWRead_real {'
Patch 'function NetGet(' 'function NetGet_real('
# 멈출 때까지(콘솔)의 키 확인·임시 폴더 공간 확인도 가짜로(모의 실행은 입력 창이 없고, 이 PC 디스크와 상관없게)
Patch 'function StopKey {' 'function StopKey_real {'
Patch 'function TmpLow {' 'function TmpLow_real {'
# 윈도우 이벤트 로그 읽기(EventLogReader)는 리눅스에 없으므로 따로 도는 실행 공간 안의 읽기 한 줄만 가짜 읽기(SimEvReader)로 바꿈
#  → 진짜 EvRead·$evScript(시간 범위·오래된 것부터·내용 글 3번까지·디스크 이름·15초까지만 기다림)가 그대로 돎.
#  가짜 이벤트는 GTSIM_EV 파일(JSON: 측정 시작부터 초)에서, procfail 은 열기부터 실패(이벤트 로그 서비스가 꺼진 PC)
$simEv = @'
  function SimEvReader($ln, $f, $t) {
    if ($env:GTSIM_SCEN -eq 'procfail') { throw 'sim: EventLog access is not supported' }
    $q = New-Object System.Collections.Queue
    if ($env:GTSIM_EV -and (Test-Path -LiteralPath $env:GTSIM_EV)) {
      $t0 = $f.AddSeconds(1)
      foreach ($x in @(@(Get-Content -Raw -LiteralPath $env:GTSIM_EV | ConvertFrom-Json) | Where-Object { $_.log -eq $ln } | Sort-Object { [double]$_.t })) {
        # 진짜 쿼리처럼 시간 범위 안의 것만(수준은 거르지 않음 - 프로그램이 직접 거르는지 봄)
        $tc = $t0.AddSeconds([double]$x.t); if ($tc -lt $f -or $tc -gt $t) { continue }
        $e = [pscustomobject]@{ ProviderName = [string]$x.p; Id = [int]$x.id; Level = [byte]$x.lv; TimeCreated = $tc; Properties = @([pscustomobject]@{ Value = [string]$x.dev }); msg = $x.msg; fail = [bool]$x.fail; blk = [bool]$x.blk }
        $e | Add-Member -MemberType ScriptMethod -Name FormatDescription -Value { if ($this.fail) { throw 'sim: no message resource' }; return $this.msg }
        $e | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
        $q.Enqueue($e)
      }
    }
    $rd = [pscustomobject]@{ q = $q }
    # blk: 이 이벤트에서 이벤트 로그 서비스가 응답하지 않음(프로그램이 15초 뒤 기다리기를 그만둬야 함)
    $rd | Add-Member -MemberType ScriptMethod -Name ReadEvent -Value { param($ts) if (-not $this.q.Count) { return $null }; $e = $this.q.Dequeue(); if ($e.blk) { Start-Sleep -Seconds 60 }; return $e }
    $rd | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
    return $rd
  }
'@
Patch '  param($f, $t, $kindSrc, $res, $dkSkip)' ("  param(`$f, `$t, `$kindSrc, `$res, `$dkSkip)`r`n" + $simEv)
Patch 'try { $rd = New-Object System.Diagnostics.Eventing.Reader.EventLogReader((New-Object System.Diagnostics.Eventing.Reader.EventLogQuery($ln, [System.Diagnostics.Eventing.Reader.PathType]::LogName, $xp))) } catch { continue }' 'try { $rd = SimEvReader $ln $f $t } catch { continue }'
# 시나리오를 동시에 돌리므로 '한 번에 하나만' 잠금 이름을 실행마다 다르게(같은 시나리오를 동시에 돌려도 서로 막지 않게)
$mtx = 'pcbang_game_test_' + (Split-Path $work -Leaf)
Patch "'Local\pcbang_game_test'" ("'Local\" + $mtx + "'")
$copy = Join-Path $work 'game-test.ps1'
[IO.File]::WriteAllText($copy, $src, (New-Object System.Text.UTF8Encoding($true)))

$env:TEMP = Join-Path $work 'temp'; $env:TMPDIR = $env:TEMP; $env:HOME = Join-Path $work 'home'; $env:CLIP_OUT = Join-Path $work 'clip.txt'
$env:PATH = $bin + ':' + $env:PATH; Remove-Item Env:PCB_BAT, Env:PCB_HIDE, Env:PCB_MAYHIDE, Env:GTSIM_FAST -ErrorAction SilentlyContinue
# basic·dup: 지난 실행의 진단 기록이 남아 있는 상태(basic 은 -prev 로 밀려나야 하고, dup 은 측정 중인 다른 실행의 기록이라 건드리면 안 됨)
$logMark = "[00:00:00.000] sim: 지난 실행의 진단 기록`r`n"
if ($base -in @('basic', 'dup')) { [IO.File]::WriteAllText((Join-Path $env:TEMP 'pcbang-game-test-log.txt'), $logMark, (New-Object System.Text.UTF8Encoding($true))) }
# 게임 프로세스 대신 잠자는 프로세스(그래픽 사용률·게임 서버 연결·맨 앞 창의 주인으로 씀)
$game = [Diagnostics.Process]::Start('sleep', '600')
$env:GTSIM_SCEN = $base; $env:GTSIM_PID = [string]$game.Id
# gameexit: 게임 런처(꺼지지 않는 프로세스 - 그래픽 30%·가짜 PresentMon 에서 4fps). 게임은 맨 앞 창 22번째 조회 때 끔
if ($base -eq 'gameexit') { $global:gtsimHelper = [Diagnostics.Process]::Start('sleep', '600'); $env:GTSIM_HPID = [string]$global:gtsimHelper.Id } else { Remove-Item Env:GTSIM_HPID -ErrorAction SilentlyContinue }
$global:gtsimGame = $game; $global:gtsimDead = $false
$global:gtsimPid = $game.Id; $global:gtsimScenario = $base; $global:gtsimFg = 0; $global:gtsimProcs = New-Object System.Collections.ArrayList
$global:gtsimCalls = New-Object System.Collections.ArrayList; $global:gtsimMeasure = $false
# freezelog·frzmany·away·awaybg·legacy·pm19·pm20: 측정 시작 순간(첫 맨 앞 창 조회 때의 Stopwatch 값)을 이 파일에 남겨 가짜 PresentMon 이 멈춤을 측정 시작 기준으로 냄.
#  untilstop: 게임 창이 맨 앞인 마지막 조회(24번째) 때의 Stopwatch 값을 GTSIM_TEND 파일에 남겨 가짜 PresentMon 이 그 바로 뒤에 멈춤(끝내려고 나간 때),
#  untilquick: 마지막 조회(28번째) 때 - 가짜 PresentMon 이 그 바로 뒤부터 백그라운드 20fps
$global:gtsimM0 = $null
if ($base -in @('basic', 'pause', 'hitch', 'longfreeze', 'freezelog', 'frzmany', 'away', 'awaybg', 'focus', 'legacy', 'pm19', 'pm20')) { $env:GTSIM_T0 = Join-Path $work 't0.txt' } else { Remove-Item Env:GTSIM_T0 -ErrorAction SilentlyContinue }
if ($base -in @('untilstop', 'untilquick')) { $env:GTSIM_TEND = Join-Path $work 'tend.txt' } else { Remove-Item Env:GTSIM_TEND -ErrorAction SilentlyContinue }
# 측정 시작부터 몇 초 지났는지(측정 전이면 -1): 측정이 밀려도 가짜 값이 가짜 PresentMon 의 멈춤과 같은 시각에 맞게
function SimEl { if ($null -eq $global:gtsimM0) { return -1 }; return ([Diagnostics.Stopwatch]::GetTimestamp() - $global:gtsimM0) / [double][Diagnostics.Stopwatch]::Frequency }
# 저장 장치 성능 카운터의 누적 값(디스크마다 [시간 합, 횟수]). D: 는 처음 값이 32비트가 넘치기 직전
$global:gtsimDk = @{ '0 C:' = @([double]0, [double]0); '1 D:' = @(([double]4294967296 - 15000000), ([double]4294967296 - 500)); '2 E:' = @([double]0, [double]0) }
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
  $global:gtsimFg++; $global:gtsimQPrev = $global:gtsimQNow; $global:gtsimQNow = [Diagnostics.Stopwatch]::GetTimestamp()
  if ($global:gtsimFg -eq 1) { $global:gtsimM0 = [Diagnostics.Stopwatch]::GetTimestamp(); if ($env:GTSIM_T0) { [IO.File]::WriteAllText($env:GTSIM_T0, [string]$global:gtsimM0) } }
  if ($env:GTSIM_TEND -and $global:gtsimFg -eq $(if ($global:gtsimScenario -eq 'untilquick') { 28 } else { 24 })) { [IO.File]::WriteAllText($env:GTSIM_TEND, [string][Diagnostics.Stopwatch]::GetTimestamp()) }
  # untilerr: 22번째 조회(21초 기록 뒤)에서 측정 반복 안의 예기치 않은 오류 - 'sim: ' 으로 시작해 숨은 오류 검사에서는 빠짐
  if ($global:gtsimScenario -eq 'untilerr' -and $global:gtsimFg -eq 22) { throw 'sim: 측정 반복 안에서 예기치 않은 오류' }
  if ($global:gtsimScenario -eq 'errshort' -and $global:gtsimFg -eq 10) { throw 'sim: 측정 반복 안에서 예기치 않은 오류' }
  # hzaway: 3~16번째 초에 다른 창(이 pwsh)이 맨 앞 - 그동안 화면은 바탕 화면 모드
  $hi = @{ hzaway = 16 }[$global:gtsimScenario]
  $aw = [bool]($hi -and $global:gtsimFg -ge 3 -and $global:gtsimFg -le $hi)
  # away: 2.6~5.6초에 게임 창을 내려 둠(Alt+Tab). 게임은 내려 둔 동안 화면을 안 그려 2.6초부터 4.9초 멈춤(가짜 PresentMon) - 돌아오고 1.9초 뒤(7.5초)에
  #  첫 프레임 → 멈춘 동안 기록의 처음 것들(3~5초)은 다른 창, 뒤의 것(6·7초)은 게임 창: 처음 기록으로 Alt+Tab 이라고 봐야 함(멈춘 동안 내내 다른 창일 때만
  #  Alt+Tab 으로 보면 돌아와서 첫 프레임을 기다린 때 때문에 게임 멈춤으로 잘못 봄). 13.6~15.6초에도 내려 둠(멈춤 없음 - 게임 창이 뒤에 있던 시간 5초 안팎)
  if ($global:gtsimScenario -eq 'away') { $el = SimEl; if (($el -ge 2.6 -and $el -lt 5.6) -or ($el -ge 13.6 -and $el -lt 15.6)) { $aw = $true } }
  # awaybg: 테두리 없는 창 게임 - 2.6~8.6초에 다른 창이 맨 앞이고 게임은 그동안 멈추지 않고 20fps 로 계속 그림(가짜 PresentMon): 그 프레임은 FPS 계산에서 빠져야 함
  if ($global:gtsimScenario -eq 'awaybg') { $el = SimEl; if ($el -ge 2.6 -and $el -lt 8.6) { $aw = $true } }
  # untilstop: 25번째 초부터는 끝내려고(Enter 를 누르러) 이 창이 맨 앞
  if ($global:gtsimScenario -eq 'untilstop' -and $global:gtsimFg -ge 25) { $aw = $true }
  # freezelog: 15.2~17.3초에 다른 창이 맨 앞(17초의 0.25초 멈춤은 게임 창을 내려 둔 때 - 멈추기 직전 1.5초와 멈춘 동안이 모두 다른 창이라
  # 1초마다의 기록이 밀려도(동시 실행이 많을 때) 판정이 같음. 보통 16·17번째 기록이 다른 창)
  if ($global:gtsimScenario -eq 'freezelog') { $el = SimEl; if ($el -ge 15.2 -and $el -lt 17.3) { $aw = $true } }
  # frzmany: 6~12번째 초는 게임 창을 내려 둠(그동안의 멈춤 4번은 Alt+Tab - 5.9초에 시작한 4초 멈춤은 직전 기록(5초)이 게임 창이어도 멈추고 처음 잰
  #  기록(6초)이 다른 창이라 Alt+Tab), 18번째 기록(17초)은 15.2초에 시작한 3초 멈춤에 놀라 다른 창으로 감(16.9~17.9초 - 멈추고 처음 잰 기록(16초)은
  #  게임 창이라 Alt+Tab 아님. 기록은 정해진 초보다 늦게만 찍히므로 앞뒤 기록이 0.9초까지 밀려도 같음). Alt+Tab 아닌 멈춤은 멈추기 직전 1.5초·멈춘 동안에
  #  다른 창 기록이 없게 둬서 기록이 밀려도 판정이 같음
  if ($global:gtsimScenario -eq 'frzmany') { $el = SimEl; if (($el -ge 5.7 -and $el -lt 12.5) -or ($el -ge 16.9 -and $el -lt 17.9)) { $aw = $true } }
  # gameexit: 22번째 조회부터 게임이 꺼져 있고 런처 창이 맨 앞(게임 창 기록은 1~21번째)
  if ($global:gtsimScenario -eq 'gameexit' -and $global:gtsimFg -ge 22) {
    if (-not $global:gtsimDead) {
      $global:gtsimDead = $true; try { $global:gtsimGame.Kill() } catch {}
      # 런처 창은 1초마다 기록 사이(앞 기록과 이 기록의 가운데)에 먼저 맨 앞에 옴 - 맨 앞 창 감시만 그 순간을 봄(1초 기록이 밀려도 늘 그 사이)
      if ($null -ne $global:gtsimQPrev) { [void]$global:gtsimFgT.Add([pscustomobject]@{ q = [long](($global:gtsimQPrev + $global:gtsimQNow) / 2); p = [int]$global:gtsimHelper.Id; n = 'Launcher' }); $global:gtsimFgLast = $global:gtsimHelper.Id }
    }
    [PcbDispGt]::Away = $true; return (SimFgRec $global:gtsimHelper.Id 'Launcher')
  }
  # focus: 4.6~5.8초 KakaoTalk 알림 창은 1초마다 기록도 봄(5초 기록 - 4·6초 기록과는 0.6·0.2초 떨어져 그 하나만)
  if ($global:gtsimScenario -eq 'focus') { $el = SimEl; if ($el -ge 4.6 -and $el -lt 5.8) { [PcbDispGt]::Away = $true; return (SimFgRec 4243 'KakaoTalk') } }
  [PcbDispGt]::Away = $aw
  if ($aw) { return (SimFgRec $PID 'pwsh') }
  return (SimFgRec $global:gtsimPid 'TslGame')
}
# 맨 앞 창 감시(진짜는 0.05초마다 보는 C# 스레드)도 가짜로: 시간으로 정한 시나리오(away·awaybg·freezelog·frzmany·focus)는 위 FgPid 와 같은
#  일정표의 경계 시각(첫 FgPid 조회 기준 - 가짜 PresentMon 의 멈춤과 같은 시계), 조회 횟수로 정한 시나리오(hzaway·untilstop·gameexit)는 가짜 FgPid 가
#  답을 바꾼 때(SimFgRec). focus: 4.6~5.8초 KakaoTalk(1초마다 기록 FgPid 도 봄), 감시만 10.3~10.7초 KakaoTalk(알림 창이 포커스를 뺏음),
#  15.3초 Discord → 15.4초 explorer(알림 창을 닫고 바탕 화면을 거침) → 15.6초 게임을 봄. e: 감시가 끝난 시각(가짜 FgWStop 을 처음 부른 때)
$global:gtsimFgT = New-Object System.Collections.ArrayList; $global:gtsimFgLast = $null; $global:gtsimW0 = $null; $global:gtsimWEnd = $null
function SimFgRec($r, $nm) { if ($r -ne $global:gtsimFgLast) { [void]$global:gtsimFgT.Add([pscustomobject]@{ q = [Diagnostics.Stopwatch]::GetTimestamp(); p = [int]$r; n = [string]$nm }); $global:gtsimFgLast = $r }; return $r }
function FgWStart { $global:gtsimW0 = [Diagnostics.Stopwatch]::GetTimestamp(); $global:gtsimWEnd = $null }
function FgWStop { if ($null -ne $global:gtsimW0 -and $null -eq $global:gtsimWEnd) { $global:gtsimWEnd = [Diagnostics.Stopwatch]::GetTimestamp() } }
function FgWRead {
  if ($null -eq $global:gtsimW0) { return $null }
  FgWStop
  $F = [double][Diagnostics.Stopwatch]::Frequency; $gp = [int]$global:gtsimPid
  $ev = New-Object System.Collections.ArrayList
  [void]$ev.Add([pscustomobject]@{ q = [long]$global:gtsimW0; p = $gp; n = 'TslGame' })
  # 일정표: @(초, 프로세스 번호, 이름) - 다른 창 구간은 이 pwsh(점검 프로그램 창), focus 는 알림 창 프로그램들
  $win = @{ away = @(@(2.6, 5.6), @(13.6, 15.6)); awaybg = @(, @(2.6, 8.6)); freezelog = @(, @(15.2, 17.3)); frzmany = @(@(5.7, 12.5), @(16.9, 17.9)) }[$global:gtsimScenario]
  $evT = $null
  if ($global:gtsimScenario -eq 'focus') { $evT = @(@(4.6, 4243, 'KakaoTalk'), @(5.8, $gp, 'TslGame'), @(10.3, 4243, 'KakaoTalk'), @(10.7, $gp, 'TslGame'), @(15.3, 4244, 'Discord'), @(15.4, 4245, 'explorer'), @(15.6, $gp, 'TslGame')) }
  elseif ($win) { $evT = @(foreach ($w in $win) { , @($w[0], $PID, 'pwsh'); , @($w[1], $gp, 'TslGame') }) }
  if ($evT) {
    if ($null -ne $global:gtsimM0) { foreach ($x in $evT) { [void]$ev.Add([pscustomobject]@{ q = [long]($global:gtsimM0 + [double]$x[0] * $F); p = [int]$x[1]; n = [string]$x[2] }) } }
  } else { foreach ($e in $global:gtsimFgT) { if ($e.q -ge $global:gtsimW0) { [void]$ev.Add($e) } } }
  $ev = @($ev | Where-Object { $_.q -le $global:gtsimWEnd } | Sort-Object q)
  return @{ q = [long[]]@($ev | ForEach-Object { $_.q }); p = [int[]]@($ev | ForEach-Object { $_.p }); n = [string[]]@($ev | ForEach-Object { $_.n }); err = $null; e = [long]$global:gtsimWEnd }
}
function NetGet { param($url, $file, $timeoutS) throw 'sim: no network' }
# untilstop·untilquick: 28번째 초가 끝날 때 Enter, gameexit: 26번째 초(그 전에는 아무 키도 안 누름)
function StopKey { return (($global:gtsimScenario -in @('untilstop', 'untilquick') -and $global:gtsimFg -ge 28) -or ($global:gtsimScenario -eq 'gameexit' -and $global:gtsimFg -ge 26)) }
function TmpLow { return $false }
# 윈도우 이벤트(시스템·응용 프로그램 로그의 경고·오류): 가짜 읽기(SimEvReader)가 GTSIM_EV 파일에서 읽음.
#  log 로그 이름, p 원본, id 번호, lv 수준(1 위험 2 오류 3 경고 4 정보), t 측정 시작부터 초, msg 내용(null 이면 글 없음),
#  fail 내용 글 만들기 실패(다음 것에서 다시 해 봐야 함), dev 디스크 이벤트의 장치 이름, blk 이 이벤트를 읽다가 이벤트 로그 서비스가 응답 없음
function SimE($log, $p, $id, $lv, $t, $msg, [switch]$fail, $dev = $null, [switch]$blk) { [ordered]@{ log = $log; p = $p; id = $id; lv = $lv; t = $t; msg = $msg; fail = [bool]$fail; dev = $dev; blk = [bool]$blk } }
$simEvList = $null
if ($base -eq 'freezelog') {
  $isc = 'Target did not respond in time for a SCSI request. The CDB is given in the dump data.'
  $simEvList = @(
    (SimE System Display 4101 3 4.6 'Display driver nvlddmkm stopped responding and has successfully recovered.'),
    (SimE System nvlddmkm 153 2 4.4 $null),
    # 노하드 연결 오류: 11초에 2개(처음 것은 내용 글을 못 만듦 → 다음 것의 글), 14초에 1개 → 서로 다른 초 2번
    (SimE System iScsiPrt 9 2 11.2 $isc -fail), (SimE System iScsiPrt 9 2 11.6 $isc), (SimE System iScsiPrt 9 2 14.3 $isc),
    (SimE System disk 153 3 11.4 'The IO operation at logical block address 0x1d0 for Disk 1 (PDO name: \Device\00000035) was retried.' -dev '\Device\Harddisk1\DR1'),
    # 빼는 저장 장치(USB 메모리, 디스크 2)의 오류는 셈에서 빠져야 함(안 빠지면 저장 장치 2번·9초)
    (SimE System disk 153 3 9.2 'The IO operation at logical block address 0x10 for Disk 2 (PDO name: \Device\00000041) was retried.' -dev '\Device\Harddisk2\DR2'),
    # 같은 초에 몰린 것은 1번(WHEA 3개·CPU 속도 제한 8개)
    (SimE System Microsoft-Windows-WHEA-Logger 17 3 0.0 "A corrected hardware error has occurred.`r`n`r`nComponent: PCI Express Root Port"),
    (SimE System Microsoft-Windows-WHEA-Logger 17 3 0.1 $null),
    (SimE System Microsoft-Windows-WHEA-Logger 17 3 0.2 $null)
  ) + @(0..7 | ForEach-Object { SimE System Microsoft-Windows-Kernel-Processor-Power 37 3 (1.0 + $_ / 10) ('The speed of processor {0} in group 0 is being limited by system firmware.' -f $_) }) + @(
    # 프로그램 응답 없음은 프로그램(첫 값 - 실행 파일 이름)별로 묶음: 0.6초 광고 프로그램·18초 게임 → 두 묶음·두 이름
    #  (같은 원본·번호라도 앞 프로그램이 내용 글 읽기를 써 버리지 않아 게임 것의 글도 읽음)
    (SimE Application 'Application Hang' 1002 2 0.6 'The program AdHelper.exe version 3.2.0.0 stopped interacting with Windows and was closed.' -dev 'AdHelper.exe'),
    (SimE Application 'Application Hang' 1002 2 18.0 'The program TslGame.exe version 1.0.0.1 stopped interacting with Windows and was closed.' -dev 'TslGame.exe'),
    # 관련 없는 것·정보 수준·측정 전·측정 뒤(끝 5초 뒤보다 늦음)는 빠져야 함
    (SimE System Microsoft-Windows-DistributedCOM 10016 3 6.0 'The application-specific permission settings do not grant Local Activation permission'),
    (SimE System disk 51 4 7.0 'An error was detected on device during a paging operation.' -dev '\Device\Harddisk1\DR1'),
    (SimE System Display 4101 3 -30.0 'Display driver stopped responding before the test.'),
    (SimE System Display 4101 3 26.5 'Display driver stopped responding after the test.')
  )
}
if ($base -eq 'frzmany') {
  # 랜카드 12가지(원본·번호): 6가지는 2초에 한꺼번에(연결 끊김·재설정), 나머지는 3·4·5·13·20·21초 → 서로 다른 초 7번. 21초의 것만 오류(수준 2)
  $nicL = @(@('e1iexpress', 27, 2.1), @('e1iexpress', 32, 2.2), @('Microsoft-Windows-NDIS', 10317, 2.3), @('e1iexpress', 33, 2.4), @('rt640x64', 1, 2.5), @('Netwtw10', 5002, 2.6),
    @('rt640x64', 2, 3.2), @('rt640x64', 3, 4.2), @('e1iexpress', 30, 5.2), @('Netwtw10', 6062, 13.2), @('e1iexpress', 31, 20.2), @('ixgbn', 23, 21.2))
  $simEvList = @($nicL | ForEach-Object { SimE System $_[0] $_[1] $(if ($_[1] -eq 23) { 2 } else { 3 }) $_[2] ('Network link event {0} {1}' -f $_[0], $_[1]) }) + @(
    (SimE System Display 4101 3 18.3 'Display driver amdkmdag stopped responding and has successfully recovered.'),
    (SimE System Microsoft-Windows-Kernel-Processor-Power 37 3 25.0 'The speed of processor 5 in group 0 is being limited by system firmware.'),
    # 첫 값(프로그램 이름)이 없는 이벤트: 내용 글에서 이름을 찾음
    (SimE Application 'Application Hang' 1002 2 18.6 'The program TslGame.exe version 1.0.0.1 stopped interacting with Windows and was closed.'),
    # 응용 프로그램 로그는 이 이벤트를 읽다가 응답이 없음 → 15초 뒤 그때까지 읽은 것만(일부만 읽음)
    (SimE Application 'Application Error' 1000 2 19.5 'Faulting application name: TslGame.exe' -blk)
  )
}
if ($simEvList) { $evf = Join-Path $work 'ev.json'; [IO.File]::WriteAllText($evf, (ConvertTo-Json -InputObject @($simEvList) -Depth 4)); $env:GTSIM_EV = $evf } else { Remove-Item Env:GTSIM_EV -ErrorAction SilentlyContinue }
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
    'Win32_PerfFormattedData_PerfOS_Processor' {
      # freezelog: 15.5~18.5초 CPU 97%. untilstop: 1초마다 40·50·60%(묶은 칸의 평균 검사), 나머지 45%.
      #  away·awaybg: 게임 창을 내려 둔 동안(FgPid 가 다른 창이라고 한 기록)은 CPU 20%·가장 바쁜 코어 35%(평균은 게임 창이 맨 앞이던 때만으로 내야 함)
      $awC = $global:gtsimScenario -in @('away', 'awaybg') -and [PcbDispGt]::Away
      $cpuV = $(if ($global:gtsimScenario -eq 'freezelog' -and (SimEl) -ge 15.5 -and (SimEl) -lt 18.5) { 97 } elseif ($global:gtsimScenario -eq 'untilstop') { 40 + 10 * (($global:gtsimFg - 1) % 3) } elseif ($awC) { 20 } else { 45 })
      @([pscustomobject]@{ Name = '_Total'; PercentProcessorTime = $cpuV }) + @(0..7 | ForEach-Object { [pscustomobject]@{ Name = [string]$_; PercentProcessorTime = $(if ($awC) { $(if ($_ -eq 3) { 35 } else { 18 }) } elseif ($_ -eq 3) { 92 } else { 40 }) } })
    }
    'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' {
      # nogame: 그래픽 엔진 성능 카운터가 없는 윈도우(1709 이전 이미지 등)
      if ($global:gtsimScenario -eq 'nogame') { throw 'sim: Invalid class' }
      # gameexit: 게임이 꺼진 뒤에는 게임 줄이 없음. 런처는 처음부터 30%
      if (-not $global:gtsimDead) { [pscustomobject]@{ Name = ('pid_{0}_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D' -f $global:gtsimPid); UtilizationPercentage = $(if ($global:gtsimScenario -eq 'capped') { 45 } elseif ($global:gtsimScenario -in @('lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink')) { 40 } elseif ($global:gtsimScenario -in @('away', 'awaybg') -and [PcbDispGt]::Away) { 12 } else { 96 }) } }
      if ($global:gtsimScenario -eq 'gameexit') { [pscustomobject]@{ Name = ('pid_{0}_luid_0x00000000_0x0000D1A2_phys_0_eng_0_engtype_3D' -f $global:gtsimHelper.Id); UtilizationPercentage = 30 } }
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
    'Win32_OperatingSystem' { [pscustomobject]@{ FreePhysicalMemory = $(if ($global:gtsimScenario -eq 'freezelog' -and (SimEl) -ge 15.5 -and (SimEl) -lt 18.5) { 1100000 } else { 7000000 }); TotalVisibleMemorySize = 16000000 } }
    # 저장 장치 응답(성능 카운터 원시 값, 디스크마다, 32비트라 넘침): 조회마다 디스크마다 200번 읽기·쓰기.
    #  0 C: 한 번에 0.3ms, 1 D: 3ms(freezelog 는 3~5번째 초에 900ms, frzmany 는 15.5~18.5초에 끝난 것 없이 2개가 기다림 = 멈춤),
    #  2 E: 빼는 저장 장치(USB 메모리) 2000ms - 빠져야 함. _Total 은 모두 합친 값(쓰면 E: 때문에 670ms 쯤 - 쓰면 안 됨)
    'Win32_PerfRawData_PerfDisk_PhysicalDisk' {
      if ($global:gtsimScenario -eq 'procfail') { throw 'sim: Invalid class' }
      $el = SimEl; $ts = [uint64]([Diagnostics.Stopwatch]::GetTimestamp() / ([double][Diagnostics.Stopwatch]::Frequency / 10000000))
      $sc = 0.0; $sb = 0.0
      foreach ($nm in @('0 C:', '1 D:', '2 E:')) {
        $lat = @{ '0 C:' = 0.0003; '1 D:' = 0.003; '2 E:' = 2.0 }[$nm]; $q = 0
        if ($nm -eq '1 D:' -and $global:gtsimScenario -eq 'freezelog' -and $el -ge 2.5 -and $el -lt 5.9) { $lat = 0.9 }
        $d = $global:gtsimDk[$nm]
        if ($nm -eq '1 D:' -and $global:gtsimScenario -eq 'frzmany' -and $el -ge 15.5 -and $el -lt 18.5) { $q = 2 } else { $d[1] += 200; $d[0] += 200 * $lat * 10000000 }
        $sc += $d[0]; $sb += $d[1]
        [pscustomobject]@{ Name = $nm; AvgDisksecPerTransfer = [uint32]($d[0] % 4294967296); AvgDisksecPerTransfer_Base = [uint32]($d[1] % 4294967296); Frequency_PerfTime = [uint64]10000000; Timestamp_PerfTime = $ts; CurrentDiskQueueLength = [uint32]$q }
      }
      [pscustomobject]@{ Name = '_Total'; AvgDisksecPerTransfer = [uint32]($sc % 4294967296); AvgDisksecPerTransfer_Base = [uint32]($sb % 4294967296); Frequency_PerfTime = [uint64]10000000; Timestamp_PerfTime = $ts; CurrentDiskQueueLength = [uint32]0 }
    }
    # 디스크 종류: 2번은 USB 메모리(빼는 저장 장치 - 응답 시간·이벤트에서 빠져야 함)
    'Win32_DiskDrive' {
      [pscustomobject]@{ Index = 0; InterfaceType = 'SCSI'; MediaType = 'Fixed hard disk media'; Model = 'Samsung SSD 980 500GB' }
      [pscustomobject]@{ Index = 1; InterfaceType = 'SCSI'; MediaType = 'Fixed hard disk media'; Model = 'MSFT Virtual HD SCSI Disk Device' }
      [pscustomobject]@{ Index = 2; InterfaceType = 'USB'; MediaType = 'Removable Media'; Model = 'Generic Flash Disk USB Device' }
    }
    'Win32_VideoController' { [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 4060'; CurrentRefreshRate = 144; CurrentHorizontalResolution = 1920; CurrentVerticalResolution = 1080 } }
    'Win32_Processor' { [pscustomobject]@{ Name = '12th Gen Intel(R) Core(TM) i5-12400F   ' } }
    'Win32_PhysicalMemory' { [pscustomobject]@{ Capacity = 8GB }; [pscustomobject]@{ Capacity = 8GB } }
    default { $null }
  }
}
# 클립보드: 보통은 Set-Clipboard, nonv 에서는 실패시켜 clip.exe 대체 경로를 탐
function Set-Clipboard { [CmdletBinding()] param([Parameter(ValueFromPipeline = $true)]$Value) if ($global:gtsimScenario -eq 'nonv') { throw 'sim: clipboard busy' }; [IO.File]::WriteAllText($env:CLIP_OUT, [string]$Value) }
# 게이트웨이: 보통은 핑에 답하는 주소. freezelog 는 핑에 답하지 않는 게이트웨이(공유기·스위치의 핑 차단 - 문서용 주소라 이 모의 환경에서 바로 실패)
#  → 매초 손실이어도 멈춤 원인(게이트웨이 핑 손실)·그때 상태로 보지 않아야 함
function Get-NetRoute { [CmdletBinding()] param($DestinationPrefix, $PolicyStore) [pscustomobject]@{ NextHop = $(if ($global:gtsimScenario -eq 'freezelog') { '198.51.100.1' } else { '127.0.0.1' }); RouteMetric = 0; ifIndex = 1 } }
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
  $hs = ('$m = New-Object System.Threading.Mutex($false, ''Local\{0}''); [void]$m.WaitOne(0); [IO.File]::WriteAllText(''{1}'', ''1''); Start-Sleep -Seconds 120' -f $mtx, $flag)
  $holder = [Diagnostics.Process]::Start((Get-Process -Id $PID).Path, @('-NoProfile', '-Command', $hs))
  $w = [Diagnostics.Stopwatch]::StartNew(); while (-not (Test-Path $flag) -and $w.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 100 }
}

$sw = [Diagnostics.Stopwatch]::StartNew()
$ErrorActionPreference = 'Continue'
$con = Join-Path $work 'console.txt'
$Error.Clear()
if ($base -eq 'untilstop') { $env:PCB_TL_MAX = '10'; & $copy -NoGui -UntilStop -Delay $Delay -Seat 7 *> $con }
elseif ($base -in @('gameexit', 'untilquick', 'untilerr')) { Remove-Item Env:PCB_TL_MAX -ErrorAction SilentlyContinue; & $copy -NoGui -UntilStop -Delay $Delay -Seat 7 *> $con }
elseif ($base -eq 'basic') { Remove-Item Env:PCB_TL_MAX -ErrorAction SilentlyContinue; & $copy -NoGui -Seconds $Seconds -Delay $Delay -Seat 7 -Share (Join-Path $work 'share') *> $con }
else { Remove-Item Env:PCB_TL_MAX -ErrorAction SilentlyContinue; & $copy -NoGui -Seconds $Seconds -Delay $Delay -Seat 7 *> $con }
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
foreach ($p in @($game, $holder, $global:gtsimHelper)) { try { if ($p -and -not $p.HasExited) { $p.Kill() } } catch {} }
$res = Get-ChildItem (Join-Path $work 'home/Desktop') -Filter 'game-seat-7-*.txt' | Select-Object -First 1
$o = $null; $codeLen = 0; $txt = ''
if ($res) { $txt = [IO.File]::ReadAllText($res.FullName).Trim(); $codeLen = $txt.Length; $o = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($txt.Substring(9))) | ConvertFrom-Json }
$clip = ''; if (Test-Path $env:CLIP_OUT) { $clip = ([IO.File]::ReadAllText($env:CLIP_OUT)).Trim() }
# 임시 폴더에 남은 측정 파일(정리돼야 함)
$tmpLeft = @(Get-ChildItem $env:TEMP -Filter 'pcbang_*' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
# 진단 기록(%TEMP%\pcbang-game-test-log.txt): 실행 중에도 열어 볼 수 있게 쓰므로 읽기도 공유로
$diagLog = ''; $dlp = Join-Path $env:TEMP 'pcbang-game-test-log.txt'
if (Test-Path $dlp) { try { $fs = [IO.File]::Open($dlp, 'Open', 'Read', 'ReadWrite, Delete'); try { $diagLog = (New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)).ReadToEnd() } finally { $fs.Dispose() } } catch { $diagLog = '(못 읽음) ' + $_.Exception.Message } }
# 지난 실행 기록(-prev)·공유 폴더에 남은 파일(이름·내용)
$prevLog = $null; $plp = Join-Path $env:TEMP 'pcbang-game-test-log-prev.txt'; if (Test-Path $plp) { $prevLog = [IO.File]::ReadAllText($plp) }
$share = @(); $shd = Join-Path $work 'share'
if (Test-Path $shd) { $share = @(Get-ChildItem $shd -File | Sort-Object Name | ForEach-Object { [pscustomobject]@{ name = $_.Name; text = [IO.File]::ReadAllText($_.FullName) } }) }
$outObj = [pscustomobject]@{ scenario = $Scenario; exit = $exitCode; secs = [math]::Round($sw.Elapsed.TotalSeconds, 1); work = $work; resultFile = [bool]$res; code = $txt; codeLen = $codeLen; clipSame = ($clip -and $res -and $clip -eq $txt); console = ([IO.File]::ReadAllText($con)); log = $diagLog; logMark = $logMark; prevLog = $prevLog; share = $share; gamePid = $game.Id; calls = @($global:gtsimCalls); procsLeft = $left; tmpLeft = $tmpLeft; errors = $errs; json = $o }
$js = $outObj | ConvertTo-Json -Depth 10
if ($Out) { [IO.File]::WriteAllText($Out, $js) } else { $js }
} finally {
  # 오류로 끝나도 이 실행이 띄운 프로세스는 끄고 작업 폴더(가짜 프로그램·임시 폴더·바탕 화면 결과 파일)는 지움. GTSIM_KEEP=1 이면 남김(실패 원인 볼 때)
  foreach ($p in @(@($global:gtsimProcs) + @($game, $holder, $global:gtsimHelper))) { try { if ($p -and -not $p.HasExited) { $p.Kill() } } catch {} }
  if (-not $env:GTSIM_KEEP) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}
