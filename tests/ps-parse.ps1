# PowerShell 문법 검사: pwsh(리눅스·윈도우 어디서나)로 두 점검 프로그램을 파싱만 해 봐요(실행하지 않음).
# 사용: pwsh -NoProfile -File tests/ps-parse.ps1   (오류가 있으면 종료 코드 1)
$bad = 0
foreach ($f in @('pc-check.ps1', 'game-test.ps1')) {
  $p = Join-Path (Split-Path $PSScriptRoot -Parent) $f
  $tk = $null; $er = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$tk, [ref]$er)
  foreach ($e in $er) { Write-Output ('{0}:{1}:{2} {3}' -f $f, $e.Extent.StartLineNumber, $e.Extent.StartColumnNumber, $e.Message); $bad++ }
}
if ($bad) { exit 1 }
Write-Output 'PowerShell 문법 오류 없음'
