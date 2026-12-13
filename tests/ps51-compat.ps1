# 윈도우 PowerShell 5.1 호환 검사: 모의 실행은 pwsh 7 에서 돌아서, 7 에만 있는 문법(?:, ??)·명령 옵션(ConvertFrom-Json -AsHashtable 등)·
# .NET 형식이 섞여도 통과해요. PSScriptAnalyzer 의 호환성 규칙으로 윈도우 10 PowerShell 5.1(.NET Framework 4.8) 기준을 봐요.
# PSScriptAnalyzer 가 설치돼 있거나(Install-Module PSScriptAnalyzer) PCB_PSSA 에 PSScriptAnalyzer.psd1 경로를 주면 돌고, 없으면 skip.
# 사용: pwsh -NoProfile -File tests/ps51-compat.ps1   (문제가 있으면 종료 코드 1)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
try {
  if ($env:PCB_PSSA) { Import-Module $env:PCB_PSSA }
  elseif (Get-Module -ListAvailable PSScriptAnalyzer) { Import-Module PSScriptAnalyzer }
  else { Write-Output 'skip 윈도우 PowerShell 5.1 호환 검사 (PSScriptAnalyzer 없음)'; exit 0 }
} catch { Write-Output ('skip 윈도우 PowerShell 5.1 호환 검사 (PSScriptAnalyzer 를 못 불러옴: {0})' -f $_.Exception.Message); exit 0 }
$prof = 'win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework'
$settings = @{
  IncludeRules = @('PSUseCompatibleSyntax', 'PSUseCompatibleCommands', 'PSUseCompatibleTypes')
  Rules = @{
    PSUseCompatibleSyntax = @{ Enable = $true; TargetVersions = @('5.1') }
    PSUseCompatibleCommands = @{ Enable = $true; TargetProfiles = @($prof) }
    PSUseCompatibleTypes = @{ Enable = $true; TargetProfiles = @($prof) }
  }
}
$bad = 0
foreach ($f in 'game-test.ps1', 'pc-check.ps1') {
  foreach ($d in @(Invoke-ScriptAnalyzer -Path (Join-Path $root $f) -Settings $settings)) {
    # 창 화면(WinForms·Drawing) 형식은 프로그램이 Add-Type -AssemblyName 으로 먼저 불러옴
    if ($d.RuleName -eq 'PSUseCompatibleTypes' -and $d.Message -match "'System\.(Windows\.Forms|Drawing)\.") { continue }
    Write-Output ('{0}:{1} [{2}] {3}' -f $f, $d.Line, $d.RuleName, $d.Message); $bad++
  }
}
if ($bad) { exit 1 }
Write-Output '윈도우 PowerShell 5.1 호환: 문법·명령 옵션·.NET 형식 문제 없음 (PSScriptAnalyzer)'
