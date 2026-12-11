[CmdletBinding()]
param(
    [Parameter()]
    [string] $OutputDirectory,

    [Parameter()]
    [switch] $SkipPubGet,

    [Parameter()]
    [switch] $Clean,

    [Parameter()]
    [string] $FlutterExecutable,

    [Parameter()]
    [string] $StagingDirectory,

    [Parameter()]
    [switch] $Offline
)

. (Join-Path $PSScriptRoot 'common.ps1')

$toolRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$appDirectory = Join-Path $toolRoot 'app'

function Get-AppVersion {
    param([Parameter(Mandatory)][string] $PubspecPath)

    $versionLine = Get-Content -LiteralPath $PubspecPath |
        Where-Object { $_ -match '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+[^\s]+)?\s*$' } |
        Select-Object -First 1
    if ($null -eq $versionLine -or $versionLine -notmatch '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)') {
        throw "无法从 pubspec.yaml 读取应用版本：$PubspecPath"
    }

    return $Matches[1]
}

function Get-ArchiveSha256 {
    param([Parameter(Mandatory)][string] $Path)

    # 使用基础.NET API，Windows PowerShell与pwsh均不依赖模块自动加载。
    $stream = [System.IO.File]::OpenRead($Path)
    $algorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        return [System.BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $algorithm.Dispose()
        $stream.Dispose()
    }
}

function Copy-BuildInput {
    param([string] $Source, [string] $Destination)

    $item = Get-Item -LiteralPath $Source -Force
    if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw "暂存构建输入包含链接：$Source"
    }
    if ($item.PSIsContainer) {
        [void] [System.IO.Directory]::CreateDirectory($Destination)
        foreach ($child in Get-ChildItem -LiteralPath $Source -Force) {
            Copy-BuildInput -Source $child.FullName -Destination (Join-Path $Destination $child.Name)
        }
        return
    }
    [void] [System.IO.Directory]::CreateDirectory((Split-Path -Parent $Destination))
    [System.IO.File]::Copy($item.FullName, $Destination, $false)
}

function Initialize-BuildStage {
    param([string] $SourceRoot, [string] $StageRoot)

    $inputs = @(
        'app/.metadata', 'app/lib', 'app/pubspec.yaml', 'app/pubspec.lock',
        'app/windows/CMakeLists.txt', 'app/windows/flutter/CMakeLists.txt', 'app/windows/runner'
    )
    foreach ($name in @('prototype-domain', 'prototype-catalog', 'prototype-application', 'prototype-infrastructure')) {
        $inputs += @("packages/$name/lib", "packages/$name/pubspec.yaml", "packages/$name/pubspec.lock")
    }
    New-Item -ItemType Directory -Path $StageRoot | Out-Null
    foreach ($relative in $inputs) {
        Copy-BuildInput -Source (Join-Path $SourceRoot $relative) -Destination (Join-Path $StageRoot $relative)
    }
}

try {
    if ($env:OS -ne 'Windows_NT') {
        throw '此脚本仅支持 Windows。'
    }
    if ($Clean -and $SkipPubGet) {
        throw '-Clean 会清理 Dart/Flutter 依赖状态，不能与 -SkipPubGet 同时使用。'
    }
    $stagePath = $null
    $buildAppDirectory = $appDirectory
    if (-not [string]::IsNullOrWhiteSpace($StagingDirectory)) {
        if ($SkipPubGet) {
            throw '暂存目录需要恢复锁定依赖，不能与 -SkipPubGet 同时使用。'
        }
        if ($StagingDirectory -notmatch '^[A-Za-z]:[\\/]' -or $StagingDirectory -match '[^\x20-\x7e]') {
            throw '暂存目录须为本地磁盘上的 ASCII 绝对路径，可以包含空格。'
        }
        $stagePath = [System.IO.Path]::GetFullPath($StagingDirectory)
        $toolPrefix = $toolRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
        if ($stagePath.StartsWith($toolPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw '暂存目录须位于工具源码目录之外。'
        }
        if ((Test-Path -LiteralPath $stagePath) -or
            -not (Test-Path -LiteralPath (Split-Path -Parent $stagePath) -PathType Container)) {
            throw '暂存目录须为已有父目录下的新目录。'
        }
        $buildAppDirectory = Join-Path $stagePath 'app'
    }

    $pubspecPath = Join-Path $appDirectory 'pubspec.yaml'
    if (-not (Test-Path -LiteralPath $pubspecPath -PathType Leaf)) {
        throw "Flutter app 目录不完整：$appDirectory"
    }

    if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
        $outputPath = Join-Path $toolRoot 'dist'
    }
    elseif ([System.IO.Path]::IsPathRooted($OutputDirectory)) {
        $outputPath = $OutputDirectory
    }
    else {
        $outputPath = Join-Path $toolRoot $OutputDirectory
    }
    $outputPath = [System.IO.Path]::GetFullPath($outputPath)

    $releaseDirectory = [System.IO.Path]::GetFullPath((Join-Path $buildAppDirectory 'build\windows\x64\runner\Release'))
    $releasePrefix = $releaseDirectory.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    if ($outputPath.Equals($releaseDirectory, [System.StringComparison]::OrdinalIgnoreCase) -or
        $outputPath.StartsWith($releasePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw '输出目录不能位于 Flutter Release 源目录内部。'
    }

    $version = Get-AppVersion -PubspecPath $pubspecPath
    $archiveName = "prototype-builder-windows-$version.zip"
    $archivePath = Join-Path $outputPath $archiveName
    $temporaryArchivePath = "$archivePath.tmp"
    $checksumPath = "$archivePath.sha256"
    foreach ($existing in @($archivePath, $temporaryArchivePath, $checksumPath)) {
        if (Test-Path -LiteralPath $existing) {
            throw "交付文件或恢复文件已存在，拒绝覆盖；请使用新输出目录：$existing"
        }
    }

    $flutter = Resolve-FlutterExecutable -RequestedExecutable $FlutterExecutable
    if ($null -ne $stagePath) {
        Initialize-BuildStage -SourceRoot $toolRoot -StageRoot $stagePath
        Write-Host "Windows 构建暂存目录：$stagePath"
    }
    if ($Clean) {
        Invoke-FlutterCommand -Executable $flutter -Arguments @('clean') -WorkingDirectory $buildAppDirectory
    }
    if (-not $SkipPubGet) {
        $pubArguments = @('pub', 'get', '--enforce-lockfile')
        if ($Offline) {
            $pubArguments += '--offline'
        }
        Invoke-FlutterCommand -Executable $flutter -Arguments $pubArguments -WorkingDirectory $buildAppDirectory
    }
    Invoke-FlutterCommand -Executable $flutter -Arguments @('build', 'windows', '--release', '--no-pub') -WorkingDirectory $buildAppDirectory

    if (-not (Test-Path -LiteralPath $releaseDirectory -PathType Container)) {
        throw "没有找到 Windows Release 输出目录：$releaseDirectory"
    }

    $requiredFiles = @('app.exe', 'flutter_windows.dll')
    foreach ($fileName in $requiredFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $releaseDirectory $fileName) -PathType Leaf)) {
            throw "Release 目录缺少必要运行文件：$fileName"
        }
    }
    $dataDirectory = Join-Path $releaseDirectory 'data'
    if (-not (Test-Path -LiteralPath $dataDirectory -PathType Container) -or
        $null -eq (Get-ChildItem -LiteralPath $dataDirectory -Force | Select-Object -First 1)) {
        throw 'Release 目录缺少非空 data/ 资源目录。'
    }

    New-Item -ItemType Directory -Force -Path $outputPath | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    # 创建或移动失败时保留现场；不删除可能属于之前运行的恢复材料。
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $releaseDirectory,
        $temporaryArchivePath,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $false
    )
    [System.IO.File]::Move($temporaryArchivePath, $archivePath)

    $checksum = Get-ArchiveSha256 -Path $archivePath
    $checksumStream = [System.IO.File]::Open($checksumPath, [System.IO.FileMode]::CreateNew)
    try {
        $checksumBytes = [System.Text.Encoding]::ASCII.GetBytes("$checksum  $archiveName$([Environment]::NewLine)")
        $checksumStream.Write($checksumBytes, 0, $checksumBytes.Length)
    }
    finally { $checksumStream.Dispose() }

    Write-Host "Windows Release ZIP：$archivePath"
    Write-Host "SHA-256：$checksumPath"
    Write-Host '包含：app.exe、flutter_windows.dll、插件 DLL 和完整 data/ 目录。'
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
