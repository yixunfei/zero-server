[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')]
    [string]$Mode = 'Debug',
    [switch]$NoBuild,
    [switch]$Wait,
    [switch]$NoServiceAutoStart,
    [string]$ServiceJar,
    [string]$RepositoryRoot
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$configuration = $Mode.ToLowerInvariant()
$bundlePath = Join-Path $projectRoot "build\windows\x64\runner\$Mode"
$executablePath = Join-Path $bundlePath 'zero_wizard.exe'

if (-not $NoBuild) {
    $flutter = Get-Command flutter -ErrorAction SilentlyContinue
    if ($null -eq $flutter) { throw 'Flutter was not found on PATH. Install Flutter and reopen PowerShell before running this script.' }
    Push-Location $projectRoot
    try {
        & $flutter.Source build windows "--$configuration"
        if ($LASTEXITCODE -ne 0) { throw "Flutter Windows $Mode build failed with exit code $LASTEXITCODE." }
    }
    finally { Pop-Location }
}

$requiredFiles = @(
    $executablePath,
    (Join-Path $bundlePath 'flutter_windows.dll'),
    (Join-Path $bundlePath 'data\icudtl.dat'),
    (Join-Path $bundlePath 'data\flutter_assets\AssetManifest.bin')
)
$missingFiles = @($requiredFiles | Where-Object { -not (Test-Path -Path $_ -PathType Leaf) })
if ($missingFiles.Count -gt 0) { throw "The $Mode Windows bundle is incomplete. Missing: $($missingFiles -join ', ')" }

$oldJar = $env:ZERO_WIZARD_JAR
$oldRoot = $env:ZERO_WIZARD_ROOT
$oldDisable = $env:ZERO_WIZARD_DISABLE_SERVICE_AUTOSTART
try {
    if ($ServiceJar) { $env:ZERO_WIZARD_JAR = (Resolve-Path $ServiceJar).Path }
    if ($RepositoryRoot) { $env:ZERO_WIZARD_ROOT = (Resolve-Path $RepositoryRoot).Path }
    if ($NoServiceAutoStart) { $env:ZERO_WIZARD_DISABLE_SERVICE_AUTOSTART = '1' }
    Write-Host "Starting zeroServer Wizard ($Mode); the client will probe and, when possible, start the local Java service."
    $clientProcess = Start-Process -FilePath $executablePath -WorkingDirectory $bundlePath -PassThru
    if ($Wait) {
        $clientProcess.WaitForExit()
        exit $clientProcess.ExitCode
    }
    Write-Host "Client process started with PID $($clientProcess.Id)."
}
finally {
    $env:ZERO_WIZARD_JAR = $oldJar
    $env:ZERO_WIZARD_ROOT = $oldRoot
    $env:ZERO_WIZARD_DISABLE_SERVICE_AUTOSTART = $oldDisable
}
