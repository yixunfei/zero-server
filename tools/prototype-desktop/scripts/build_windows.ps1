[CmdletBinding()]
param(
    [string]$OutputRoot = (Join-Path $PSScriptRoot '..\dist'),
    [switch]$SkipPubGet,
    [switch]$SkipServiceBuild
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$repositoryRoot = (Resolve-Path (Join-Path $projectRoot '..\..')).Path
$pubspecPath = Join-Path $projectRoot 'pubspec.yaml'
$versionLine = Select-String -Path $pubspecPath -Pattern '^version:\s*(\S+)\s*$' | Select-Object -First 1
if ($null -eq $versionLine) { throw "Could not read the Flutter app version from $pubspecPath." }

$version = $versionLine.Matches[0].Groups[1].Value
$stamp = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')
$artifactName = "zero-wizard-windows-x64-v$version-$stamp"
$outputPath = [System.IO.Path]::GetFullPath($OutputRoot)
$stagePath = Join-Path $outputPath $artifactName
$zipPath = Join-Path $outputPath "$artifactName.zip"
$bundlePath = Join-Path $projectRoot 'build\windows\x64\runner\Release'
$executablePath = Join-Path $bundlePath 'zero_wizard.exe'
$serviceJarPath = Join-Path $repositoryRoot 'tools\prototype-wizard\target\zero-wizard-0.1.0-SNAPSHOT.jar'

$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if ($null -eq $flutter) { throw 'Flutter was not found on PATH. Install Flutter and reopen PowerShell before building.' }
$maven = Get-Command mvn -ErrorAction SilentlyContinue
$mavenCommand = $null
if (-not $SkipServiceBuild) {
    if ($null -ne $maven) {
        $mavenCommand = $maven.Source
    } else {
        $wrapper = Join-Path $repositoryRoot 'mvnw.cmd'
        if (-not (Test-Path -Path $wrapper -PathType Leaf)) {
            throw 'Maven was not found on PATH and mvnw.cmd is missing. Build the wizard JAR separately or pass -SkipServiceBuild.'
        }
        $mavenCommand = $wrapper
    }
}
New-Item -ItemType Directory -Path $outputPath -Force | Out-Null
if ((Test-Path $stagePath) -or (Test-Path $zipPath)) { throw "Output already exists: $artifactName" }

Push-Location $projectRoot
try {
    if (-not $SkipPubGet) {
        & $flutter.Source pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed with exit code $LASTEXITCODE." }
    }
    & $flutter.Source build windows --release
    if ($LASTEXITCODE -ne 0) { throw "Flutter Windows Release build failed with exit code $LASTEXITCODE." }
    if (-not $SkipServiceBuild) {
        & $mavenCommand -q -f (Join-Path $repositoryRoot 'tools\prototype-wizard\pom.xml') package -DskipTests
        if ($LASTEXITCODE -ne 0) { throw "Wizard service JAR build failed with exit code $LASTEXITCODE." }
    }
}
finally { Pop-Location }

$requiredFiles = @(
    $executablePath,
    (Join-Path $bundlePath 'flutter_windows.dll'),
    (Join-Path $bundlePath 'data\icudtl.dat'),
    (Join-Path $bundlePath 'data\flutter_assets\AssetManifest.bin'),
    $serviceJarPath
)
$missingFiles = @($requiredFiles | Where-Object { -not (Test-Path -Path $_ -PathType Leaf) })
if ($missingFiles.Count -gt 0) { throw "Release bundle is incomplete. Missing: $($missingFiles -join ', ')" }

Copy-Item -Path $bundlePath -Destination $stagePath -Recurse
$serviceRoot = Join-Path $stagePath 'service'
$repositoryBundle = Join-Path $serviceRoot 'zero-server'
New-Item -ItemType Directory -Path $repositoryBundle -Force | Out-Null
Copy-Item -Path $serviceJarPath -Destination (Join-Path $serviceRoot 'zero-wizard.jar')
Copy-Item -Path (Join-Path $repositoryRoot 'pom.xml'), (Join-Path $repositoryRoot 'README.md'), `
    (Join-Path $repositoryRoot 'mvnw'), (Join-Path $repositoryRoot 'mvnw.cmd'), `
    (Join-Path $repositoryRoot 'wizard.catalog.json') `
    -Destination $repositoryBundle
Copy-Item -Path (Join-Path $repositoryRoot '.mvn') -Destination $repositoryBundle -Recurse
Copy-Item -Path (Join-Path $repositoryRoot 'templates') -Destination $repositoryBundle -Recurse
New-Item -ItemType Directory -Path (Join-Path $repositoryBundle 'scripts') -Force | Out-Null
foreach ($scriptName in @('NewLocalGame.java', 'RunLocalPrototype.java', 'RunLocalScaffold.java', 'InspectLocalScaffold.java', 'GenerateKubernetesResources.java')) {
    Copy-Item -Path (Join-Path $repositoryRoot "scripts\$scriptName") `
        -Destination (Join-Path $repositoryBundle "scripts\$scriptName")
}
foreach ($module in Get-ChildItem -Path $repositoryRoot -Directory -Filter 'zero-*') {
    $destination = Join-Path $repositoryBundle $module.Name
    & robocopy $module.FullName $destination /E /XD target build .git .idea .vscode /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Could not stage runtime module $($module.Name) (robocopy exit code $LASTEXITCODE)." }
}
$files = @(Get-ChildItem -Path $stagePath -File -Recurse | ForEach-Object {
    [pscustomobject]@{
        path = $_.FullName.Substring($stagePath.Length + 1).Replace([System.IO.Path]::DirectorySeparatorChar, '/')
        bytes = $_.Length
        sha256 = (Get-FileHash -Path $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    }
})
$manifest = [pscustomobject]@{
    application = 'zeroServer Wizard'
    version = $version
    platform = 'windows-x64'
    buildMode = 'release'
    builtAtUtc = [DateTime]::UtcNow.ToString('o')
    executable = 'zero_wizard.exe'
    serviceJar = 'service/zero-wizard.jar'
    generationResources = 'service/zero-server'
    files = $files
}
$manifestPath = Join-Path $stagePath 'BUILD-MANIFEST.json'
$manifest | ConvertTo-Json -Depth 5 | Set-Content -Path $manifestPath -Encoding utf8
Compress-Archive -Path $stagePath -DestinationPath $zipPath -CompressionLevel Optimal
$zipHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -Path "$zipPath.sha256" -Value "$zipHash  $([System.IO.Path]::GetFileName($zipPath))" -Encoding ascii

Write-Host "Release bundle: $stagePath"
Write-Host "Portable package: $zipPath"
Write-Host "Package checksum: $zipPath.sha256"

# Robocopy uses nonzero success codes; do not leak them as a failed package build.
exit 0
