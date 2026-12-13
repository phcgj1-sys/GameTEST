# C# 검사: 두 점검 프로그램 안의 C# 코드(Add-Type)가 윈도우 PowerShell 5.1 에서도 컴파일되는지 봐요(실행하지 않음).
# 윈도우 PowerShell 5.1 의 Add-Type 은 .NET Framework 4.x 에 들어 있는 C# 5 컴파일러를 써요.
#  - 문자열 보간($"..."), ?. , nameof, out var, => 멤버 같은 C# 6 이후 문법은 컴파일 오류 → 그 기능이 통째로 꺼짐
#  - -IgnoreWarnings 가 없으면 컴파일러 경고도 오류로 처리됨
#  - 기본 참조는 mscorlib·System.dll 뿐(System.Core 가 없어 LINQ·HashSet 안 됨)
# pwsh 7 에 들어 있는 C# 컴파일러(Roslyn)를 C# 5 로 맞춰 컴파일해요.
# .NET Framework 4.5 참조 어셈블리 폴더(NuGet 패키지 Microsoft.NETFramework.ReferenceAssemblies.net45 의 build/.NETFramework/v4.5)가
# 있으면(-NetFx, PCB_NETFX 환경 변수, 또는 NuGet 캐시) 5.1 과 같은 참조로 컴파일해 .NET Framework 에 없는 API 도 잡아요.
# 사용: pwsh -NoProfile -File tests/cs5-check.ps1 [-NetFx <폴더>]   (오류가 있으면 종료 코드 1)
param([string]$NetFx = $env:PCB_NETFX)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (-not $NetFx) {
  $nc = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.nuget/packages/microsoft.netframework.referenceassemblies.net45'
  if (Test-Path $nc) { $NetFx = @(Get-ChildItem $nc -Directory | Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName 'build/.NETFramework/v4.5' } | Where-Object { Test-Path (Join-Path $_ 'mscorlib.dll') })[0] }
}
if ($NetFx -and -not (Test-Path (Join-Path $NetFx 'mscorlib.dll'))) { Write-Output ('.NET Framework 참조 폴더에 mscorlib.dll 이 없음: {0}' -f $NetFx); exit 1 }

# 명령 인자 값: 문자열이면 그대로, 변수면 같은 파일에서 그 변수에 넣은 문자열(여러 번이면 모두)
function ArgValues($ast, $e) {
  if ($e -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $e.Value }
  if ($e -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) { return $e.Value }
  if ($e -is [System.Management.Automation.Language.ArrayLiteralAst]) { foreach ($x in $e.Elements) { ArgValues $ast $x }; return }
  if ($e -is [System.Management.Automation.Language.VariableExpressionAst]) {
    $n = $e.VariablePath.UserPath
    $as = $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.AssignmentStatementAst] -and $a.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and $a.Left.VariablePath.UserPath -eq $n }, $true)
    foreach ($a in $as) { $x = $a.Right; if ($x -is [System.Management.Automation.Language.CommandExpressionAst]) { $x = $x.Expression }; if ($x -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $x -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) { $x.Value } }
  }
}

# 참조: .NET Framework 4.5(mscorlib·System) 또는 pwsh 런타임(그때는 C# 5 문법 오류만 봄)
if ($NetFx) { $refs = @('mscorlib.dll', 'System.dll') | ForEach-Object { [Microsoft.CodeAnalysis.MetadataReference]::CreateFromFile((Join-Path $NetFx $_)) } }
else {
  $refs = @(([string][AppContext]::GetData('TRUSTED_PLATFORM_ASSEMBLIES')) -split [IO.Path]::PathSeparator | Where-Object { $_ -match '[\\/](System\.[^\\/]*|mscorlib|netstandard)\.dll$' } | ForEach-Object { [Microsoft.CodeAnalysis.MetadataReference]::CreateFromFile($_) })
}
$po = [Microsoft.CodeAnalysis.CSharp.CSharpParseOptions]::new([Microsoft.CodeAnalysis.CSharp.LanguageVersion]::CSharp5)
$bad = 0; $done = New-Object System.Collections.ArrayList
# 형식 이름 → 정의한 곳(파일·C# 코드): 두 프로그램이 같은 이름을 다르게 정의하면 한 PowerShell 창에서 차례로 돌릴 때 나중 것이 깨짐
# (Add-Type 형식은 그 창이 끝날 때까지 남고, 이미 있으면 다시 만들지 않음)
$types = @{}
foreach ($f in @('game-test.ps1', 'pc-check.ps1')) {
  $tk = $null; $er = $null
  $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $f), [ref]$tk, [ref]$er)
  $cmds = $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] -and $a.GetCommandName() -eq 'Add-Type' }, $true)
  foreach ($c in $cmds) {
    # 인자 모으기(-이름 값 / -이름:값)
    $p = @{}; $els = @($c.CommandElements)
    for ($i = 1; $i -lt $els.Count; $i++) {
      $e = $els[$i]
      if ($e -is [System.Management.Automation.Language.CommandParameterAst]) {
        $pn = $e.ParameterName
        if ($e.Argument) { $p[$pn] = $e.Argument }
        elseif ($i + 1 -lt $els.Count -and $els[$i + 1] -isnot [System.Management.Automation.Language.CommandParameterAst]) { $p[$pn] = $els[$i + 1]; $i++ }
        else { $p[$pn] = $true }
      }
    }
    $line = $c.Extent.StartLineNumber
    if ($p.ContainsKey('AssemblyName')) { continue }
    $ign = $p.ContainsKey('IgnoreWarnings')
    $srcs = @()
    if ($p.ContainsKey('TypeDefinition')) { $srcs = @(ArgValues $ast $p['TypeDefinition']) }
    elseif ($p.ContainsKey('MemberDefinition')) {
      # 5.1 의 -MemberDefinition: using System·System.Runtime.InteropServices(+ -UsingNamespace) 아래 namespace {Namespace} { public class {Name} { ... } }
      $ns = @(ArgValues $ast $p['Namespace'])[0]; $nm = @(ArgValues $ast $p['Name'])[0]
      $us = @(if ($p.ContainsKey('UsingNamespace')) { ArgValues $ast $p['UsingNamespace'] })
      $srcs = @(ArgValues $ast $p['MemberDefinition']) | ForEach-Object {
        $u = (@('System', 'System.Runtime.InteropServices') + $us | ForEach-Object { 'using {0};' -f $_ }) -join "`n"
        "{0}`nnamespace {1} {{`npublic class {2} {{`n{3}`n}}`n}}" -f $u, $ns, $nm, $_
      }
    }
    if (-not $srcs.Count) { Write-Output ('{0}:{1} Add-Type 의 C# 코드를 찾지 못함' -f $f, $line); $bad++; continue }
    foreach ($src in $srcs) {
      $tree = [Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText($src, $po)
      $co = [Microsoft.CodeAnalysis.CSharp.CSharpCompilationOptions]::new([Microsoft.CodeAnalysis.OutputKind]::DynamicallyLinkedLibrary)
      $comp = [Microsoft.CodeAnalysis.CSharp.CSharpCompilation]::Create(('pcb_cs5_{0}_{1}' -f ($f -replace '\W', ''), $line), [Microsoft.CodeAnalysis.SyntaxTree[]]@($tree), [Microsoft.CodeAnalysis.MetadataReference[]]$refs, $co)
      $ds = @($comp.GetDiagnostics() | Where-Object {
          $_.Severity -eq [Microsoft.CodeAnalysis.DiagnosticSeverity]::Error -or ($NetFx -and -not $ign -and $_.Severity -eq [Microsoft.CodeAnalysis.DiagnosticSeverity]::Warning -and $_.WarningLevel -le 4)
        } | Where-Object { $NetFx -or $_.GetMessage() -match 'C# 5' -or $_.Id -match '^CS10\d\d$' })
      $tn = @($tree.GetRoot().DescendantNodes() | Where-Object { $_ -is [Microsoft.CodeAnalysis.CSharp.Syntax.ClassDeclarationSyntax] } | ForEach-Object { $_.Identifier.Text }) -join ','
      foreach ($td in @($tree.GetRoot().DescendantNodes() | Where-Object { $_ -is [Microsoft.CodeAnalysis.CSharp.Syntax.BaseTypeDeclarationSyntax] -and ($_.Parent -is [Microsoft.CodeAnalysis.CSharp.Syntax.NamespaceDeclarationSyntax] -or $_.Parent -is [Microsoft.CodeAnalysis.CSharp.Syntax.CompilationUnitSyntax]) })) {
        $full = $td.Identifier.Text; $up = $td.Parent
        while ($up -is [Microsoft.CodeAnalysis.CSharp.Syntax.NamespaceDeclarationSyntax]) { $full = $up.Name.ToString() + '.' + $full; $up = $up.Parent }
        if (-not $types.ContainsKey($full)) { $types[$full] = New-Object System.Collections.ArrayList }
        [void]$types[$full].Add(@{ f = $f; line = $line; src = $src })
      }
      foreach ($d in $ds) {
        $ls = $d.Location.GetLineSpan().StartLinePosition
        Write-Output ('{0}:{1} ({2}) C# {3}줄: {4} {5}{6}' -f $f, $line, $tn, ($ls.Line + 1), $d.Id, $d.GetMessage(), $(if ($d.Severity -eq [Microsoft.CodeAnalysis.DiagnosticSeverity]::Warning) { ' (경고 — -IgnoreWarnings 가 없어 5.1 에서는 오류)' } else { '' }))
        $bad++
      }
      [void]$done.Add(('{0}:{1}' -f $f, $tn))
    }
  }
}
foreach ($k in @($types.Keys | Sort-Object)) {
  $defs = @($types[$k]); $srcN = @($defs | ForEach-Object { $_.src } | Select-Object -Unique).Count
  if ($srcN -gt 1) { Write-Output ('C# 형식 {0} 을 여러 곳에서 다르게 정의함({1}) - 한 PowerShell 창에서 차례로 실행하면 나중 것이 앞의 형식을 그대로 써서 깨짐, 이름을 다르게' -f $k, (($defs | ForEach-Object { '{0}:{1}' -f $_.f, $_.line }) -join ', ')); $bad++ }
}
if ($bad) { exit 1 }
Write-Output ('C# 코드 {0}개 모두 C# 5{1} 로 컴파일됨 ({2})' -f $done.Count, $(if ($NetFx) { '·.NET Framework 4.5(mscorlib·System)' } else { ' 문법' }), ($done -join ' '))
