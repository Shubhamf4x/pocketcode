$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
try {
    flutter pub get --enforce-lockfile
    if ($LASTEXITCODE) { throw 'Dependency lockfile check failed' }
    $report = dart pub outdated --show-all --json
    if ($LASTEXITCODE) { throw 'Could not inspect dependencies' }
    $packages = ($report | ConvertFrom-Json).packages
    if (!$packages.Count) { throw 'No package report returned' }
    $flagged = @($packages | Where-Object { $_.isCurrentRetracted -or $_.isCurrentAffectedByAdvisory })
    if ($flagged.Count) { throw "Review these dependencies before release: $($flagged.package -join ', ')" }
    flutter analyze --no-pub
    if ($LASTEXITCODE) { throw 'Analysis failed' }
    flutter test --no-pub
    if ($LASTEXITCODE) { throw 'Flutter tests failed' }
    flutter build apk --release --split-per-abi --no-pub
    if ($LASTEXITCODE) { throw 'Release build failed' }
    flutter build apk --release --no-pub
    if ($LASTEXITCODE) { throw 'Universal release build failed' }
    Set-Location android
    $properties = Get-Content local.properties -Encoding utf8
    $properties | ForEach-Object {
        if ($_ -match '^(sdk.dir|flutter.sdk)=([A-Za-z]):(.*)$') {
            $Matches[1] + '=' + $Matches[2] + '\:' + ($Matches[3] -replace '\\+', '/')
        } else { $_ }
    } | Set-Content local.properties -Encoding utf8NoBOM
    .\gradlew.bat :app:check :app:lintRelease --max-workers=2
    if ($LASTEXITCODE) { throw 'Android checks failed' }
    .\gradlew.bat :app:dependencies --configuration releaseRuntimeClasspath
    if ($LASTEXITCODE) { throw 'Could not inspect Android dependencies' }
} finally {
    Pop-Location
}
