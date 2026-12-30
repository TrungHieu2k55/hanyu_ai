param(
    [ValidateSet('backend', 'api', 'ocr', 'conversation', 'cleanup', 'deletion', 'web', 'web-server', 'android', 'check')]
    [string]$Target = 'backend',
    [string]$DeviceId = 'emulator-5554',
    [switch]$Fast,
    [switch]$Rebuild
)

$ErrorActionPreference = 'Stop'
$config = @{}
$lineNumber = 0
foreach ($line in Get-Content -LiteralPath (Join-Path $PSScriptRoot '.env')) {
    $lineNumber++
    if ($line -match '^\s*(#|$)') { continue }
    if ($line -notmatch '^\s*((?:HANYU_|SUPABASE_|OCR_)[A-Z0-9_]+|GEMINI_API_KEY|OPENROUTER_API_KEY)\s*=\s*(.*)$') {
        throw "Dòng $lineNumber trong .env cần là một biến cấu hình Hanyu AI."
    }
    $name = $Matches[1]
    $value = $Matches[2].Trim()
    if ($value -match '^("(.*)"|''(.*)'')$') {
        $value = $Matches[2] + $Matches[3]
    }
    if ($config.ContainsKey($name)) { throw "Biến $name bị khai báo trùng." }
    $config[$name] = $value
}

if ($Target -in @('web', 'web-server', 'android')) {
    $publicNames = @('HANYU_API_ORIGIN', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')
    foreach ($name in $publicNames) {
        if ([string]::IsNullOrWhiteSpace($config[$name])) { throw "Thiếu $name trong .env." }
    }
    if ($config['SUPABASE_PUBLISHABLE_KEY'] -notmatch '^sb_publishable_[A-Za-z0-9_-]+$') {
        throw 'Flutter cần khóa sb_publishable_.'
    }

    if ($Target -eq 'android') {
        $adb = Join-Path $env:LOCALAPPDATA 'Android/Sdk/platform-tools/adb.exe'
        if (-not (Test-Path -LiteralPath $adb)) {
            $adb = (Get-Command adb -ErrorAction Stop).Source
        }
        & $adb -s $DeviceId reverse tcp:8000 tcp:8000
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $config['HANYU_API_ORIGIN'] = 'http://127.0.0.1:8000'
        # flutter run may uninstall the existing app after an install error.
        # Preserve app data even when a split APK has a higher version code.
        $package = 'com.example.doanchuyennganh2'
        $details = & $adb -s $DeviceId shell dumpsys package $package
        if ($LASTEXITCODE -ne 0) { throw 'Không kiểm tra được phiên bản Android.' }
        # Profile uses AOT compilation. Keep the same app id and development signing.
        $buildMode = if ($Fast) { 'profile' } else { 'debug' }
        $flutterArgs = @('build', 'apk', "--$buildMode")
        $abi = (& $adb -s $DeviceId shell getprop ro.product.cpu.abi).Trim()
        $platform = @{
            'x86_64' = 'android-x64'
            'arm64-v8a' = 'android-arm64'
            'armeabi-v7a' = 'android-arm'
        }[$abi]
        if ($platform) { $flutterArgs += "--target-platform=$platform" }
        if (($details -join [Environment]::NewLine) -match 'versionCode=(\d+)') {
            $installed = [int]$Matches[1]
            $pubspec = Get-Content (Join-Path $PSScriptRoot '../../apps/hanyu_app/pubspec.yaml') -Raw
            if ($pubspec -notmatch '(?m)^version:\s+[^+\s]+\+(\d+)') {
                throw 'Không đọc được version trong pubspec.yaml.'
            }
            $versionCode = [Math]::Max($installed, [int]$Matches[1])
            $flutterArgs += "--build-number=$versionCode"
        }
    } else {
        if ($Fast) {
            # A compiled web bundle uses a single origin for auth, fonts and CanvasKit.
            $flutterArgs = @('build', 'web', '--release', '--no-web-resources-cdn', '--no-wasm-dry-run')
        } else {
            $webDevice = if ($Target -eq 'web-server') { 'web-server' } else { 'chrome' }
            $flutterArgs = @('run', '-d', $webDevice, '--web-port', '5173')
        }
        if ($config['HANYU_AUTH_REDIRECT']) {
            $flutterArgs += "--dart-define=HANYU_AUTH_REDIRECT=$($config['HANYU_AUTH_REDIRECT'])"
        }
    }
    # Leaves the offline app and its database out of the build.
    $entry = 'lib/main_online.dart'
    $flutterArgs += @('--dart-define=APP_MODE=online', "--target=$entry")
    foreach ($name in $publicNames) {
        $flutterArgs += "--dart-define=$name=$($config[$name])"
    }
    Push-Location (Join-Path $PSScriptRoot '../../apps/hanyu_app')
    try {
        # Packages are looked up again only after their list changes.
        $resolved = Get-Item '.dart_tool/package_config.json' -ErrorAction SilentlyContinue
        $newest = (Get-Item 'pubspec.yaml', 'pubspec.lock' -ErrorAction SilentlyContinue |
            Measure-Object LastWriteTimeUtc -Maximum).Maximum
        if ($resolved -and $resolved.LastWriteTimeUtc -ge $newest) { $flutterArgs += '--no-pub' }
        # Only reuse finished APKs and compiled web bundles. Keep hot reload live.
        $cache = Join-Path $PSScriptRoot 'flutter_build_cache.py'
        $pythonCache = Join-Path $PSScriptRoot '../../.venv/Scripts/python.exe'
        $key = $null
        if (($Target -eq 'android' -or $Fast) -and (Test-Path $pythonCache) -and (Test-Path $cache)) {
            $sdk = Split-Path (Split-Path (Get-Command flutter).Source)
            $mode = if ($Rebuild) { 'refresh' } else { 'probe' }
            $key = & $pythonCache $cache $sdk $mode @flutterArgs
        }
        if ($key -eq 'hit' -and !$Rebuild) {
            Write-Host 'Flutter cache hit - using verified build.'
        } else {
            & flutter @flutterArgs
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            if ($key -match '^[0-9a-f]{64}$') {
                & $pythonCache $cache $sdk $key @flutterArgs | Out-Null
            }
        }
        if ($Target -ne 'android') {
            if (!$Fast) { exit 0 }
            $pythonWeb = Join-Path $PSScriptRoot '../../.venv/Scripts/python.exe'
            if (!(Test-Path -LiteralPath $pythonWeb)) { $pythonWeb = 'python' }
            $serveArgs = @((Join-Path $PSScriptRoot 'serve-web.py'), (Join-Path $PWD 'build/web'))
            if ($Target -eq 'web') { $serveArgs += '--open' }
            & $pythonWeb @serveArgs
            exit $LASTEXITCODE
        }
        & $adb -s $DeviceId install -r -t "build/app/outputs/flutter-apk/app-$buildMode.apk"
        if ($LASTEXITCODE -ne 0) {
            throw 'Cập nhật APK thất bại. Đã dừng để giữ dữ liệu bản cài hiện tại.'
        }
        & $adb -s $DeviceId shell am start -W -n "$package/.MainActivity"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        if ($Fast) { exit 0 }
        & flutter attach -d $DeviceId --app-id $package --target=$entry
        exit $LASTEXITCODE
    }
    finally { Pop-Location }
}

$modules = @{
    backend = @('-m', 'app.dev_backend')
    check = @('-X', 'utf8', '-m', 'app.cli.check_supabase')
    api = @('-m', 'uvicorn', 'app.main:app', '--loop', 'app.infrastructure.postgres:server_loop_factory', '--host', '127.0.0.1', '--port', '8000')
    ocr = @('-m', 'app.features.ocr.ocr_worker')
    conversation = @('-m', 'app.features.roleplay.conversation')
    cleanup = @('-m', 'app.features.ocr.cleanup_ocr')
    deletion = @('-m', 'app.features.accounts.deletion_worker')
}
$python = @(
    (Join-Path $PSScriptRoot '.venv/Scripts/python.exe')
    (Join-Path $PSScriptRoot '../../.venv/Scripts/python.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $python) { $python = 'python' }
$pythonArgs = $modules[$Target]
$previous = @{}
Push-Location $PSScriptRoot
try {
    foreach ($name in $config.Keys) {
        $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $config[$name], 'Process')
    }
    & $python @pythonArgs
    exit $LASTEXITCODE
} finally {
    foreach ($name in $previous.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process')
    }
    Pop-Location
}
