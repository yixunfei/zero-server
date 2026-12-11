[CmdletBinding()]
param(
    [string] $DartExecutable = 'dart',
    [string] $FlutterExecutable = 'flutter',
    [string] $EvidenceDirectory,
    [ValidateRange(1, 64)]
    [int] $TestConcurrency,
    [switch] $SkipFlutter,
    [switch] $Offline
)

$ErrorActionPreference = 'Stop'
$toolRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($EvidenceDirectory)) {
    $EvidenceDirectory = Join-Path $toolRoot ('../../.tmp-evidence/prototype-builder/' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
}
$evidenceRoot = [IO.Path]::GetFullPath($EvidenceDirectory)
New-Item -ItemType Directory -Force -Path $evidenceRoot | Out-Null
$results = [System.Collections.Generic.List[object]]::new()
$completed = $false
$testArguments = @('test', '--reporter', 'expanded')
if ($TestConcurrency -gt 0) {
    # 仅调节套件并行度；保留每项测试原时限、断言与覆盖范围。
    $testArguments += @('--concurrency', [string] $TestConcurrency)
}
$restoreArguments = @('pub', 'get', '--enforce-lockfile')
$flutterAnalyzeArguments = @('analyze')
$flutterTestArguments = $testArguments
if ($Offline) {
    $restoreArguments += '--offline'
    $flutterAnalyzeArguments += '--no-pub'
    $flutterTestArguments += '--no-pub'
}

# 每条命令保留独立日志与退出码；失败即停止，不以最后一条成功掩盖早期错误。
function Invoke-VerificationStep {
    param([string] $Name, [string] $Executable, [string[]] $CommandArguments, [string] $Directory)
    $logFile = Join-Path $evidenceRoot ($Name + '.log')
    Push-Location -LiteralPath $Directory
    try {
        try {
            # Windows PowerShell 将原生命令 stderr 包装为非终止 ErrorRecord；
            # Flutter 的镜像提示也走 stderr。保留输出，以真实退出码判定成败。
            $nativePreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $global:LASTEXITCODE = $null
                & $Executable @CommandArguments *> $logFile
                $stepExit = $global:LASTEXITCODE
            }
            finally { $ErrorActionPreference = $nativePreference }
            if ($null -eq $stepExit) { throw "Command did not return an exit code: $Name" }
        }
        catch {
            $results.Add([pscustomobject]@{ step = $Name; exitCode = $null; log = $logFile; error = $_.Exception.Message })
            $_.Exception.Message | Set-Content -LiteralPath $logFile -Encoding utf8
            throw
        }
        $results.Add([pscustomobject]@{ step = $Name; exitCode = $stepExit; log = $logFile })
        Write-Host "$Name exit=$stepExit"
        if ($stepExit -ne 0) {
            Get-Content -LiteralPath $logFile -Tail 15 | Write-Host
            throw "验证失败：$Name；日志：$logFile"
        }
    }
    finally { Pop-Location }
}

try {
    foreach ($packageName in @('prototype-domain', 'prototype-catalog', 'prototype-application', 'prototype-infrastructure')) {
        $packageDirectory = Join-Path $toolRoot "packages/$packageName"
        Invoke-VerificationStep "$packageName-restore" $DartExecutable $restoreArguments $packageDirectory
        Invoke-VerificationStep "$packageName-analyze" $DartExecutable @('analyze') $packageDirectory
        Invoke-VerificationStep "$packageName-test" $DartExecutable $testArguments $packageDirectory
    }
    if (-not $SkipFlutter) {
        $appDirectory = Join-Path $toolRoot 'app'
        Invoke-VerificationStep 'flutter-restore' $FlutterExecutable $restoreArguments $appDirectory
        Invoke-VerificationStep 'flutter-analyze' $FlutterExecutable $flutterAnalyzeArguments $appDirectory
        Invoke-VerificationStep 'flutter-test' $FlutterExecutable $flutterTestArguments $appDirectory
    }
    $completed = $true
}
finally {
    [pscustomobject]@{ completed = $completed; flutterSkipped = [bool] $SkipFlutter; offline = [bool] $Offline; testConcurrency = $TestConcurrency; steps = @($results.ToArray()) } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $evidenceRoot 'summary.json') -Encoding utf8
}
Write-Host "验证通过；证据：$evidenceRoot"
