[CmdletBinding()]
param(
    [Parameter()]
    [string] $FlutterExecutable,

    [Parameter()]
    [string[]] $FlutterArgs = @()
)

. (Join-Path $PSScriptRoot 'common.ps1')

$toolRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$appDirectory = Join-Path $toolRoot 'app'

try {
    if ($env:OS -ne 'Windows_NT') {
        throw '此脚本仅支持 Windows。'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $appDirectory 'pubspec.yaml') -PathType Leaf)) {
        throw "Flutter app 目录不完整：$appDirectory"
    }

    $flutter = Resolve-FlutterExecutable -RequestedExecutable $FlutterExecutable
    Write-Host "工作目录：$appDirectory"
    Invoke-FlutterCommand -Executable $flutter -Arguments @('pub', 'get') -WorkingDirectory $appDirectory

    $runArguments = @('run', '-d', 'windows') + $FlutterArgs
    Invoke-FlutterCommand -Executable $flutter -Arguments $runArguments -WorkingDirectory $appDirectory
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
