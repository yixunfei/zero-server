/// 本机验收材料初始化脚本；执行时在显式外部目录生成，不含任何预置秘密。
const networkProbeSecuritySetup =
    r'''param([Parameter(Mandatory=$true)][string]$ExternalDirectory)
$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$target = [IO.Path]::GetFullPath($ExternalDirectory)
if ($target.Equals($projectRoot, [StringComparison]::OrdinalIgnoreCase) -or $target.StartsWith($projectRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw 'Use a directory outside the generated project.' }
if (Test-Path -LiteralPath $target) { throw 'Target already exists; refusing to overwrite security materials.' }
$null = New-Item -ItemType Directory -Path $target
$acl = Get-Acl -LiteralPath $target
$acl.SetAccessRuleProtection($true, $false)
$principal = [Security.Principal.WindowsIdentity]::GetCurrent().User
$rule = [Security.AccessControl.FileSystemAccessRule]::new($principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
$acl.SetAccessRule($rule)
Set-Acl -LiteralPath $target -AclObject $acl
function RandomText {
  $bytes = New-Object byte[] 32
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
  return [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+','-').Replace('/','_')
}
$token = RandomText
$password = RandomText
$encoding = [Text.UTF8Encoding]::new($false)
$tokenFile = Join-Path $target 'token'
$passwordFile = Join-Path $target 'password'
$storeFile = Join-Path $target 'server.p12'
$certFile = Join-Path $target 'server.cer'
$authFile = Join-Path $target 'identity.json'
[IO.File]::WriteAllText($tokenFile, $token, $encoding)
[IO.File]::WriteAllText($passwordFile, $password, $encoding)
$sha = [Security.Cryptography.SHA256]::Create()
try { $hash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($token)))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
@{subject='local-probe'; tokenSha256=$hash; expiresAt=[DateTime]::UtcNow.AddHours(24).ToString('yyyy-MM-ddTHH:mm:ssZ')} | ConvertTo-Json | Set-Content -LiteralPath $authFile -Encoding utf8
$keytool = Join-Path $env:JAVA_HOME 'bin/keytool.exe'
& $keytool -genkeypair -alias probe -keyalg EC -groupname secp256r1 -dname CN=probe -ext SAN=ip:127.0.0.1 -validity 2 -storetype PKCS12 -keystore $storeFile -storepass:file $passwordFile
if ($LASTEXITCODE -ne 0) { throw 'keytool generation failed' }
& $keytool -exportcert -alias probe -keystore $storeFile -storepass:file $passwordFile -file $certFile
if ($LASTEXITCODE -ne 0) { throw 'certificate export failed' }
$variables = @{ZERO_PROBE_KEYSTORE=$storeFile; ZERO_PROBE_KEYSTORE_PASSWORD_FILE=$passwordFile; ZERO_PROBE_AUTH_FILE=$authFile; ZERO_PROBE_TRUST_CERT=$certFile; ZERO_PROBE_TOKEN_FILE=$tokenFile}
$lines = foreach ($entry in $variables.GetEnumerator()) { '$env:' + $entry.Key + "='" + $entry.Value.Replace("'", "''") + "'" }
[IO.File]::WriteAllLines((Join-Path $target 'environment.ps1'), [string[]]$lines, $encoding)
Write-Output 'Created external local-only security materials. Dot-source environment.ps1 in each server/client terminal.'
''';
