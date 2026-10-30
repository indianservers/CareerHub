param(
    [string]$JavaTempDirectory = "$env:WINDIR\Temp",
    [string]$Flutter = 'C:\tools\flutter\bin\flutter.bat'
)

# Debug only: use adb reverse tcp:8018 tcp:8018 on the selected device.
# A short absolute Java temporary path avoids Windows AF_UNIX selector failures
# in the bundled JDK. Apply to the Gradle launcher AND its daemon, then restore.
$ErrorActionPreference = 'Stop'
$resolvedJavaTemp = (Resolve-Path -LiteralPath $JavaTempDirectory).Path.Replace('\', '/')
if ($resolvedJavaTemp.Contains(' ')) {
    throw 'Choose an existing Java temporary directory without spaces.'
}
$previousJavaOptions = $env:JAVA_TOOL_OPTIONS
Push-Location (Join-Path $PSScriptRoot '..\frontend')
try {
    $env:JAVA_TOOL_OPTIONS = "$previousJavaOptions -Djava.io.tmpdir=$resolvedJavaTemp -Djdk.net.unixdomain.tmpdir=$resolvedJavaTemp".Trim()
    & $Flutter build apk --debug --dart-define=API_BASE_URL=http://127.0.0.1:8018/api --no-pub
    if ($LASTEXITCODE -ne 0) { throw "Android build failed with exit code $LASTEXITCODE" }
}
finally {
    $env:JAVA_TOOL_OPTIONS = $previousJavaOptions
    Pop-Location
}
