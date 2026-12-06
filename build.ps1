param (
    [Parameter(Position=0)]
    [ValidateSet("build", "native", "wasm", "serve", "run", "run-native", "run-wasm", "test", "check", "shaders", "shdc", "sync-odin-js", "debug", "release", "clean")]
    [string]$Action = "build",

    [ValidateSet("default", "gothic", "showcase", "render2d")]
    [string]$Demo = "default",

    [int]$Port = 8080,

    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$ExtraArgs = @()
)

$ErrorActionPreference = "Stop"

if (Test-Path "E:\OdinLang\raddbg") {
    $env:PATH = "E:\OdinLang\raddbg;$env:PATH"
}

$BuildDir = "build"
if ($Demo -eq "gothic") {
    $NativePkg = "examples/gothic_rt_native"
    $WasmPkg = "examples/gothic_rt_wasm"
    $WasmHtml = "examples/gothic_rt_wasm/index.html"
    $WebDir = "$BuildDir/web_gothic"
    $OutExe = "$BuildDir/oregl_gothic.exe"
    $OutWasm = "$WebDir/oregl_gothic.wasm"
} elseif ($Demo -eq "showcase") {
    $NativePkg = "examples/native"
    $WasmPkg = "examples/showcase_wasm"
    $WasmHtml = "examples/showcase_wasm/index.html"
    $WebDir = "$BuildDir/web_showcase"
    $OutExe = "$BuildDir/oregl_demo.exe"
    $OutWasm = "$WebDir/oregl_showcase.wasm"
} elseif ($Demo -eq "render2d") {
    $NativePkg = "examples/render2d_native"
    $WasmPkg = "examples/render2d_wasm"
    $WasmHtml = "examples/render2d_wasm/index.html"
    $WebDir = "$BuildDir/web_render2d"
    $OutExe = "$BuildDir/oregl_render2d.exe"
    $OutWasm = "$WebDir/oregl_render2d.wasm"
} else {
    $NativePkg = "examples/native"
    $WasmPkg = "examples/wasm"
    $WasmHtml = "examples/wasm/index.html"
    $WebDir = "$BuildDir/web"
    $OutExe = "$BuildDir/oregl_demo.exe"
    $OutWasm = "$WebDir/oregl_demo.wasm"
}
$ProjectFile = "oregl.raddbg"

$isWin = $IsWindows -or ($env:OS -eq "Windows_NT")
$hasRadlink = $isWin -and (Get-Command radlink -ErrorAction SilentlyContinue)
$linkerArgs = if ($hasRadlink) { @("-linker:radlink") } else { @() }

$RaddbgPath = $env:RADDBG_PATH
if (-not $RaddbgPath -or -not (Test-Path $RaddbgPath)) {
    $RaddbgPath = "E:\OdinLang\raddbg\raddbg.exe"
}

function Get-OdinRoot {
    $root = (& odin root 2>$null)
    if ($root) { return $root.Trim() }
    return $null
}

function Ensure-BuildDir {
    if (-not (Test-Path $BuildDir)) {
        New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null
    }
    $odinRoot = Get-OdinRoot
    if ($odinRoot) {
        $sdlDll = Join-Path $odinRoot "vendor/sdl3/SDL3.dll"
        if (Test-Path $sdlDll) {
            if (-not (Test-Path "$BuildDir/SDL3.dll")) { Copy-Item $sdlDll "$BuildDir/SDL3.dll" -Force }
            if (-not (Test-Path "SDL3.dll"))            { Copy-Item $sdlDll "SDL3.dll" -Force }
        }
    }
}

function Ensure-WebDir {
    if (-not (Test-Path $WebDir)) {
        New-Item -ItemType Directory -Path $WebDir -Force | Out-Null
    }
    if (Test-Path "scripts/stage_odin_js.ps1") {
        & "$PSScriptRoot/scripts/stage_odin_js.ps1" -Destination "$WebDir/odin.js"
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to stage odin.js"
        }
    } elseif (Test-Path "vendor/odin_patches/odin.js") {
        Copy-Item "vendor/odin_patches/odin.js" "$WebDir/odin.js" -Force
    } else {
        $odinRoot = Get-OdinRoot
        if ($odinRoot) {
            $odinJs = Join-Path $odinRoot "core/sys/wasm/js/odin.js"
            if (Test-Path $odinJs) {
                Copy-Item $odinJs "$WebDir/odin.js" -Force
            }
        }
    }
    if (Test-Path $WasmHtml) {
        Copy-Item $WasmHtml "$WebDir/index.html" -Force
    }
    $lilGui = Join-Path $WasmPkg "lil-gui.umd.min.js"
    if (Test-Path $lilGui) {
        Copy-Item $lilGui "$WebDir/lil-gui.umd.min.js" -Force
    }
}

function Invoke-NativeBuild {
    param($Output, $BuildFlags = @(), $OdinExtraArgs = @())

    Ensure-BuildDir
    Write-Host "Building native $Output..." -ForegroundColor Cyan
    $buildArgs = @("build", $NativePkg, "-out:$Output") + $linkerArgs + @("-show-timings") + $BuildFlags + $OdinExtraArgs
    odin @buildArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Native build failed with exit code $LASTEXITCODE"
    }
}

function Invoke-WasmBuild {
    param($Output, $BuildFlags = @(), $OdinExtraArgs = @())

    Ensure-WebDir
    Write-Host "Building WASM $Output..." -ForegroundColor Cyan
    $buildArgs = @("build", $WasmPkg, "-target:js_wasm32", "-out:$Output", "-show-timings") + $BuildFlags + $OdinExtraArgs
    odin @buildArgs
    if ($LASTEXITCODE -ne 0) {
        throw "WASM build failed with exit code $LASTEXITCODE"
    }
}

function Invoke-WasmServe {
    param([bool]$OpenBrowser = $false)

    Invoke-WasmBuild $OutWasm @("-debug")
    $url = "http://localhost:$Port"
    Write-Host "Serving $WebDir at $url ..." -ForegroundColor Green
    if ($OpenBrowser) {
        Start-Job -ScriptBlock {
            param($targetUrl)
            Start-Sleep -Milliseconds 600
            Start-Process $targetUrl
        } -ArgumentList $url | Out-Null
    }
    python -m http.server $Port --directory $WebDir
}

function Invoke-Shdc {
    param(
        [switch]$Check,
        [string[]]$ShdcArgs = @()
    )

    if (-not (Test-Path "tools/shdc")) {
        return
    }
    Ensure-BuildDir
    $shdcExe = "$BuildDir/oregl_shdc.exe"
    $needsBuild = -not (Test-Path $shdcExe)
    if (-not $needsBuild) {
        $exeTime = (Get-Item $shdcExe).LastWriteTimeUtc
        $newer = Get-ChildItem -Path "tools/shdc" -Filter "*.odin" | Where-Object { $_.LastWriteTimeUtc -gt $exeTime }
        if ($newer) {
            $needsBuild = $true
        }
    }
    if ($needsBuild) {
        Write-Host "Building tools/shdc -> $shdcExe..." -ForegroundColor Cyan
        $buildArgs = @("build", "tools/shdc", "-out:$shdcExe") + $linkerArgs
        odin @buildArgs
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to build tools/shdc"
        }
    }
    $runArgs = @()
    if ($ShdcArgs.Count -gt 0) {
        $runArgs += $ShdcArgs
    } else {
        $runArgs += "-all"
    }
    if ($Check) {
        $runArgs += "-check"
    }
    Write-Host "Running oregl_shdc $($runArgs -join ' ')..." -ForegroundColor Cyan
    & $shdcExe @runArgs
    if ($LASTEXITCODE -ne 0) {
        throw "oregl_shdc failed with exit code $LASTEXITCODE"
    }
}

function Invoke-ValidateShaders {
    if (Test-Path "scripts/validate_shaders.ps1") {
        Write-Host "Validating GLSL shaders (glslangValidator)..." -ForegroundColor Cyan
        & "$PSScriptRoot/scripts/validate_shaders.ps1" @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Shader validation failed" }
    }
}

function Invoke-CheckAll {
    if (Test-Path "tools/shdc") {
        Write-Host "Checking tools/shdc..." -ForegroundColor Cyan
        odin check tools/shdc @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: tools/shdc" }
    }

    Invoke-Shdc -Check
    Invoke-ValidateShaders

    Write-Host "Checking oregl (native)..." -ForegroundColor Cyan
    odin check oregl -no-entry-point @ExtraArgs
    if ($LASTEXITCODE -ne 0) { throw "Check failed: oregl (native)" }

    Write-Host "Checking oregl (js_wasm32)..." -ForegroundColor Cyan
    odin check oregl -target:js_wasm32 -no-entry-point @ExtraArgs
    if ($LASTEXITCODE -ne 0) { throw "Check failed: oregl (js_wasm32)" }

    if (Test-Path "examples/demo_shared") {
        Write-Host "Checking examples/demo_shared (native)..." -ForegroundColor Cyan
        odin check examples/demo_shared -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/demo_shared (native)" }

        Write-Host "Checking examples/demo_shared (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/demo_shared -target:js_wasm32 -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/demo_shared (js_wasm32)" }
    }

    if (Test-Path "examples/native") {
        Write-Host "Checking examples/native..." -ForegroundColor Cyan
        odin check examples/native @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/native" }
    }

    if (Test-Path "examples/wasm") {
        Write-Host "Checking examples/wasm (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/wasm -target:js_wasm32 @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/wasm (js_wasm32)" }
    }

    if (Test-Path "examples/gothic_rt") {
        Write-Host "Checking examples/gothic_rt (native)..." -ForegroundColor Cyan
        odin check examples/gothic_rt -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/gothic_rt (native)" }

        Write-Host "Checking examples/gothic_rt (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/gothic_rt -target:js_wasm32 -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/gothic_rt (js_wasm32)" }
    }

    if (Test-Path "examples/gothic_rt_native") {
        Write-Host "Checking examples/gothic_rt_native..." -ForegroundColor Cyan
        odin check examples/gothic_rt_native @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/gothic_rt_native" }
    }

    if (Test-Path "examples/gothic_rt_wasm") {
        Write-Host "Checking examples/gothic_rt_wasm (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/gothic_rt_wasm -target:js_wasm32 @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/gothic_rt_wasm (js_wasm32)" }
    }

    if (Test-Path "examples/showcase") {
        Write-Host "Checking examples/showcase (native)..." -ForegroundColor Cyan
        odin check examples/showcase -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/showcase (native)" }

        Write-Host "Checking examples/showcase (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/showcase -target:js_wasm32 -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/showcase (js_wasm32)" }
    }

    if (Test-Path "examples/showcase_wasm") {
        Write-Host "Checking examples/showcase_wasm (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/showcase_wasm -target:js_wasm32 @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/showcase_wasm (js_wasm32)" }
    }

    if (Test-Path "examples/render2d") {
        Write-Host "Checking examples/render2d (native)..." -ForegroundColor Cyan
        odin check examples/render2d -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/render2d (native)" }

        Write-Host "Checking examples/render2d (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/render2d -target:js_wasm32 -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/render2d (js_wasm32)" }
    }

    if (Test-Path "examples/render2d_native") {
        Write-Host "Checking examples/render2d_native..." -ForegroundColor Cyan
        odin check examples/render2d_native @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/render2d_native" }
    }

    if (Test-Path "examples/render2d_wasm") {
        Write-Host "Checking examples/render2d_wasm (js_wasm32)..." -ForegroundColor Cyan
        odin check examples/render2d_wasm -target:js_wasm32 @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: examples/render2d_wasm (js_wasm32)" }
    }

    if (Test-Path "tests") {
        Write-Host "Checking tests..." -ForegroundColor Cyan
        odin check tests -no-entry-point @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Check failed: tests" }
    }
}

switch ($Action) {
    "clean" {
        if (Test-Path $BuildDir) {
            Write-Host "Cleaning $BuildDir..." -ForegroundColor Yellow
            Remove-Item -Recurse -Force $BuildDir
        }
    }
    "check" {
        Invoke-CheckAll
    }
    "shaders" {
        Invoke-Shdc
        Invoke-ValidateShaders
    }
    "shdc" {
        Invoke-Shdc -ShdcArgs $ExtraArgs
    }
    "sync-odin-js" {
        Write-Host "Syncing & verifying odin.js patch against upstream Odin..." -ForegroundColor Cyan
        & "$PSScriptRoot/scripts/stage_odin_js.ps1" -RefreshFallback
        if ($LASTEXITCODE -ne 0) {
            throw "sync-odin-js failed"
        }
    }
    "test" {
        Ensure-BuildDir
        Write-Host "Testing tests..." -ForegroundColor Cyan
        odin test tests -all-packages @ExtraArgs
        if ($LASTEXITCODE -ne 0) {
            throw "Tests failed with exit code $LASTEXITCODE"
        }
        if (Test-Path "tools/shdc") {
            Write-Host "Testing tools/shdc..." -ForegroundColor Cyan
            odin test tools/shdc @ExtraArgs
            if ($LASTEXITCODE -ne 0) {
                throw "tools/shdc tests failed with exit code $LASTEXITCODE"
            }
        }
    }
    "build" {
        Invoke-NativeBuild $OutExe @("-debug") $ExtraArgs
    }
    "native" {
        Invoke-NativeBuild $OutExe @("-debug") $ExtraArgs
    }
    "wasm" {
        Invoke-WasmBuild $OutWasm @("-debug") $ExtraArgs
    }
    "serve" {
        Invoke-WasmServe -OpenBrowser $false
    }
    "run-wasm" {
        Invoke-WasmServe -OpenBrowser $true
    }
    "release" {
        Invoke-NativeBuild $OutExe @("-o:speed", "-microarch:native") $ExtraArgs
        Invoke-WasmBuild $OutWasm @("-o:speed") $ExtraArgs
    }
    { $_ -in @("run", "run-native") } {
        Invoke-NativeBuild $OutExe @("-debug")
        Write-Host "Running $OutExe..." -ForegroundColor Green
        & $OutExe @ExtraArgs
        if ($LASTEXITCODE -ne 0) {
            throw "Demo exited with code $LASTEXITCODE"
        }
    }
    "debug" {
        Invoke-NativeBuild $OutExe @("-debug") $ExtraArgs
        if (Test-Path $RaddbgPath) {
            Write-Host "Launching RAD Debugger..." -ForegroundColor Green
            $raddbgArgs = @($OutExe, "--auto_run")
            if (Test-Path $ProjectFile) {
                $raddbgArgs += "--project:$ProjectFile"
            }
            Start-Process -FilePath $RaddbgPath -ArgumentList $raddbgArgs
        } else {
            Write-Warning "RAD Debugger not found at $RaddbgPath. Running normally."
            & $OutExe
        }
    }
}
