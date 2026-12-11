Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-FlutterExecutable {
    param(
        [Parameter()]
        [string] $RequestedExecutable
    )

    if (-not [string]::IsNullOrWhiteSpace($RequestedExecutable)) {
        if (Test-Path -LiteralPath $RequestedExecutable -PathType Leaf) {
            return [System.IO.Path]::GetFullPath($RequestedExecutable)
        }

        $command = Get-Command -Name $RequestedExecutable -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
    }
    else {
        $command = Get-Command -Name 'flutter' -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
    }

    if ($null -eq $command) {
        $name = if ([string]::IsNullOrWhiteSpace($RequestedExecutable)) { 'flutter' } else { $RequestedExecutable }
        throw "找不到 Flutter 可执行文件 '$name'。请将 Flutter 加入 PATH，或传入 -FlutterExecutable。"
    }

    if (-not [string]::IsNullOrWhiteSpace($command.Path)) {
        return $command.Path
    }

    return $command.Source
}

function Invoke-FlutterCommand {
    param(
        [Parameter(Mandatory)]
        [string] $Executable,

        [Parameter(Mandatory)]
        [string[]] $Arguments,

        [Parameter(Mandatory)]
        [string] $WorkingDirectory
    )

    Push-Location -LiteralPath $WorkingDirectory
    try {
        & $Executable @Arguments
        $exitCode = $LASTEXITCODE
        if ($exitCode -ne 0) {
            $argumentText = $Arguments -join ' '
            throw "Flutter 命令 'flutter $argumentText' 失败，退出码：$exitCode。"
        }
    }
    finally {
        Pop-Location
    }
}
