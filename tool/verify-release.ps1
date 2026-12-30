param(
    [Parameter(Mandatory)][string]$Apk,
    [Parameter(Mandatory)][int]$PreviousVersionCode,
    [switch]$LocalUpgrade
)
$ErrorActionPreference = 'Stop'
$bt = Join-Path $env:ANDROID_HOME 'build-tools\36.0.0'
$expected = if ($LocalUpgrade) {
    'e896de007039816143e210d3883ed5ec1a3f71058a69fa5f921c057760ac92ba'
} else {
    '9fbfd3d710cb50f5fbeaf82ae1dfaf03745682579843f7d6d189417b9064d612'
}
$cert = & "$bt\apksigner.bat" verify --verbose --print-certs $Apk
if ($LASTEXITCODE -or ($cert -join ' ') -notmatch "Signer #1 certificate SHA-256 digest: $expected\b" -or ($cert -join ' ') -match 'Signer #2 certificate') { throw 'Unexpected APK signer' }
& "$bt\zipalign.exe" -c -P 16 4 $Apk
if ($LASTEXITCODE) { throw 'APK alignment check failed' }
$info = (& "$bt\aapt.exe" dump badging $Apk) -join ' '
if ($LASTEXITCODE -or $info -match 'application-debuggable' -or $info -notmatch "package: name='com\.pocketcode\.pocketcode' versionCode='(\d+)'") { throw 'Unexpected package or debug variant' }
if ([long]$Matches[1] -le $PreviousVersionCode) { throw 'Version code must increase' }
$manifest = (& "$bt\aapt.exe" dump xmltree $Apk AndroidManifest.xml) -join ' '
if ($LASTEXITCODE -or $manifest -notmatch 'android:allowBackup\S*=\(type 0x12\)0x0\b' -or $manifest -notmatch 'android:usesCleartextTraffic\S*=\(type 0x12\)0x0\b') { throw 'Unexpected backup or cleartext policy' }
Get-FileHash -Algorithm SHA256 $Apk
