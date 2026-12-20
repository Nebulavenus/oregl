param (
    [Parameter(Position=0)]
    [ValidateSet("help", "check", "check-lib", "test", "smoke", "shaders", "shdc", "build", "native", "wasm", "serve", "run", "run-native", "run-wasm", "examples", "release", "debug", "clean")]
    [string]$Action = "help",

    [ValidateSet("default", "minimal", "showcase", "render3d_rt", "render2d")]
    [string]$Demo = "default",

    [int]$Port = 8080,

    [switch]$Release,

    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$ExtraArgs = @()
)

$ErrorActionPreference = "Stop"

$RepoRoot = $PSScriptRoot
$BuildDir = "build"
$isWin = $IsWindows -or ($env:OS -eq "Windows_NT")
$isMac = [bool]$IsMacOS
$isLinux = [bool]$IsLinux
$exeExt = if ($isWin) { ".exe" } else { "" }

$Demos = [ordered]@{
    default = @{
        Description = "Gray-Scott reaction-diffusion GPGPU + Transform Feedback particles"
        SharedPkg   = "examples/demo_shared"
        NativePkg   = "examples/native"
        WasmPkg     = "examples/wasm"
        WebDir      = "$BuildDir/web"
        OutExe      = "./$BuildDir/oregl_demo$exeExt"
        OutWasm     = "$BuildDir/web/oregl_demo.wasm"
        ExtraAssets = @()
    }
    minimal = @{
        Description = "Minimal rotating-triangle starter template (shared + native + wasm)"
        SharedPkg   = "examples/minimal"
        NativePkg   = "examples/minimal_native"
        WasmPkg     = "examples/minimal_wasm"
        WebDir      = "$BuildDir/web_minimal"
        OutExe      = "./$BuildDir/oregl_minimal$exeExt"
        OutWasm     = "$BuildDir/web_minimal/oregl_minimal.wasm"
        ExtraAssets = @()
    }
    showcase = @{
        Description = "11-scene interactive full-library WebGL2 & OpenGL showcase"
        SharedPkg   = "examples/showcase"
        NativePkg   = "examples/showcase_native"
        WasmPkg     = "examples/showcase_wasm"
        WebDir      = "$BuildDir/web_showcase"
        OutExe      = "./$BuildDir/oregl_showcase$exeExt"
        OutWasm     = "$BuildDir/web_showcase/oregl_showcase.wasm"
        ExtraAssets = @("examples/showcase_wasm/lil-gui.umd.min.js")
    }
    render3d_rt = @{
        Description = "Hybrid G-Buffer + Ray Tracing + XPBD Physics Engine"
        SharedPkg   = "examples/render3d_rt"
        NativePkg   = "examples/render3d_rt_native"
        WasmPkg     = "examples/render3d_rt_wasm"
        WebDir      = "$BuildDir/web_render3d_rt"
        OutExe      = "./$BuildDir/oregl_render3d_rt$exeExt"
        OutWasm     = "$BuildDir/web_render3d_rt/oregl_render3d_rt.wasm"
        ExtraAssets = @()
    }
    render2d = @{
        Description = "320x180 pixel-art fluid, 4-mode 2D lighting/GI & Darkwood horror"
        SharedPkg   = "examples/render2d"
        NativePkg   = "examples/render2d_native"
        WasmPkg     = "examples/render2d_wasm"
        WebDir      = "$BuildDir/web_render2d"
        OutExe      = "./$BuildDir/oregl_render2d$exeExt"
        OutWasm     = "$BuildDir/web_render2d/oregl_render2d.wasm"
        ExtraAssets = @()
    }
}

function Assert-Odin {
    if (-not (Get-Command odin -ErrorAction SilentlyContinue)) {
        throw "Odin compiler ('odin') not found on PATH. Install Odin from https://odin-lang.org/ and retry."
    }
}

function Get-OdinRoot {
    $root = (& odin root 2>$null)
    if ($root) { return $root.Trim() }
    return $null
}

function Get-LinkerArgs {
    if ($env:OREGL_LINKER) {
        return @("-linker:$($env:OREGL_LINKER)")
    }
    if ($isWin -and (Get-Command radlink -ErrorAction SilentlyContinue)) {
        return @("-linker:radlink")
    }
    return @()
}

function Get-BuildFlags {
    param([switch]$IsWasm)
    if ($Release) {
        if ($IsWasm) { return @("-o:speed") }
        return @("-o:speed", "-microarch:native")
    }
    return @("-debug")
}

function Show-Help {
    Write-Host "oregl build script" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Usage:"
    Write-Host "  Windows:       .\build.ps1 <action> [-Demo <name>] [-Port <port>] [-Release] [extra odin/exe args]"
    Write-Host "  Linux / macOS: pwsh ./build.ps1 <action> [-Demo <name>] [-Port <port>] [-Release] [extra odin/exe args]"
    Write-Host ""
    Write-Host "Library Actions:" -ForegroundColor Yellow
    Write-Host "  check-lib    Typecheck oregl (native + js_wasm32), tools/shdc, and tests"
    Write-Host "  check        Run check-lib, shdc -check, GLSL validation, and check all examples"
    Write-Host "  test         Run tests (Mock + native GL GPU tests) and tools/shdc tests"
    Write-Host "  shaders      Run oregl_shdc codegen and glslangValidator shader checks"
    Write-Host "  shdc         Run oregl_shdc (forwards extra args, e.g. -check)"
    Write-Host "  clean        Remove build/"
    Write-Host ""
    Write-Host "Example Actions:" -ForegroundColor Yellow
    Write-Host "  smoke        Build and run --smoke-test on all native examples"
    Write-Host "  examples     Build native and WASM binaries for all examples"
    Write-Host "  native       Build selected native example (alias: build)"
    Write-Host "  wasm         Build selected WASM example and stage odin.js + index.html"
    Write-Host "  run-native   Build and run selected native example (alias: run)"
    Write-Host "  serve        Build selected WASM example and serve locally over HTTP"
    Write-Host "  run-wasm     Build selected WASM example, open browser, and serve over HTTP"
    Write-Host "  release      Build optimized native + WASM binaries for selected example"
    Write-Host "  debug        Build selected native example and launch raddbg (if available)"
    Write-Host ""
    Write-Host "Demos (-Demo):" -ForegroundColor Yellow
    foreach ($k in $Demos.Keys) {
        Write-Host ("  {0,-12} {1}" -f $k, $Demos[$k].Description)
    }
}

function Ensure-BuildDir {
    if (-not (Test-Path $BuildDir)) {
        New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null
    }
    $absBuild = (Resolve-Path $BuildDir).Path
    if ($isWin) {
        $odinRoot = Get-OdinRoot
        if ($odinRoot) {
            $sdlDll = Join-Path $odinRoot "vendor/sdl3/SDL3.dll"
            $dstDll = Join-Path $absBuild "SDL3.dll"
            if ((Test-Path $sdlDll) -and (-not (Test-Path $dstDll))) {
                Copy-Item $sdlDll $dstDll -Force
            }
        }
        $pathSep = [System.IO.Path]::PathSeparator
        $pathParts = $env:PATH -split [regex]::Escape($pathSep)
        if ($pathParts -notcontains $absBuild) {
            $env:PATH = "$absBuild$pathSep$env:PATH"
        }
    }
}

function Ensure-WebDir {
    param($Target)
    $webDir = $Target.WebDir
    if (-not (Test-Path $webDir)) {
        New-Item -ItemType Directory -Path $webDir -Force | Out-Null
    }
    $odinRoot = Get-OdinRoot
    if (-not $odinRoot) {
        throw "Failed to locate Odin root for odin.js"
    }
    $odinJs = Join-Path $odinRoot "core/sys/wasm/js/odin.js"
    if (-not (Test-Path $odinJs)) {
        throw "Failed to locate upstream odin.js at $odinJs"
    }
    Copy-Item $odinJs (Join-Path $webDir "odin.js") -Force

    $html = Join-Path $Target.WasmPkg "index.html"
    if (Test-Path $html) {
        Copy-Item $html (Join-Path $webDir "index.html") -Force
    }
    foreach ($asset in $Target.ExtraAssets) {
        if (Test-Path $asset) {
            Copy-Item $asset (Join-Path $webDir (Split-Path $asset -Leaf)) -Force
        }
    }
}

function Invoke-OdinCheck {
    param([string]$Label, [string]$Pkg, [string[]]$Flags = @())
    Write-Host "Checking $Label..." -ForegroundColor Cyan
    $cmdArgs = @("check", $Pkg) + $Flags + $ExtraArgs
    & odin @cmdArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Check failed: $Label"
    }
}

function Invoke-NativeBuild {
    param($Target, [string[]]$BuildFlags = @(), [string[]]$OdinExtraArgs = @())
    Ensure-BuildDir
    $out = $Target.OutExe
    Write-Host "Building native $out..." -ForegroundColor Cyan
    $cmdArgs = @("build", $Target.NativePkg, "-out:$out") + (Get-LinkerArgs) + @("-show-timings") + $BuildFlags + $OdinExtraArgs
    & odin @cmdArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Native build failed for $($Target.NativePkg) (exit $LASTEXITCODE)"
    }
}

function Invoke-WasmBuild {
    param($Target, [string[]]$BuildFlags = @(), [string[]]$OdinExtraArgs = @())
    Ensure-WebDir $Target
    $out = $Target.OutWasm
    Write-Host "Building WASM $out..." -ForegroundColor Cyan
    $cmdArgs = @("build", $Target.WasmPkg, "-target:js_wasm32", "-out:$out", "-show-timings") + $BuildFlags + $OdinExtraArgs
    & odin @cmdArgs
    if ($LASTEXITCODE -ne 0) {
        throw "WASM build failed for $($Target.WasmPkg) (exit $LASTEXITCODE)"
    }
}

function Find-Python {
    $candidates = if ($isWin) { @("python", "py", "python3") } else { @("python3", "python") }
    foreach ($cmdName in $candidates) {
        $cmd = Get-Command $cmdName -ErrorAction SilentlyContinue
        if (-not $cmd) { continue }
        $prefix = if ($cmdName -eq "py") { @("-3") } else { @() }
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $verArgs = $prefix + @("--version")
            & $cmd.Source @verArgs 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) {
                return @{ Exe = $cmd.Source; Prefix = $prefix }
            }
        } catch {} finally {
            $ErrorActionPreference = $prevPref
        }
    }
    return $null
}

function Assert-PortFree {
    param([int]$TargetPort)
    $inUse = $false
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $client.BeginConnect("127.0.0.1", $TargetPort, $null, $null)
        $ok = $ar.AsyncWaitHandle.WaitOne(150, $false)
        if ($ok -and $client.Connected) {
            $client.EndConnect($ar)
            $inUse = $true
        }
    } catch {} finally {
        $client.Close()
    }
    if ($inUse) {
        $ownerInfo = ""
        if ($isWin -and (Get-Command Get-NetTCPConnection -ErrorAction SilentlyContinue)) {
            $conn = Get-NetTCPConnection -LocalPort $TargetPort -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($conn) {
                $proc = Get-Process -Id $conn.OwningProcess -ErrorAction SilentlyContinue
                $procName = if ($proc) { $proc.ProcessName } else { "unknown" }
                $ownerInfo = " (held by PID $($conn.OwningProcess) / $procName)"
            }
        } elseif (($isMac -or $isLinux) -and (Get-Command lsof -ErrorAction SilentlyContinue)) {
            $lsofOut = & lsof -nP -iTCP:$TargetPort -sTCP:LISTEN -t 2>$null | Select-Object -First 1
            if ($lsofOut) {
                $ownerInfo = " (held by PID $lsofOut)"
            }
        }
        throw "Port $TargetPort is already in use$ownerInfo. Stop the existing server or pass -Port <other>."
    }
}

function Invoke-WasmServe {
    param($Target, [string]$DemoName, [bool]$OpenBrowser = $false)
    $py = Find-Python
    if (-not $py) {
        throw "Python 3 ('python', 'python3', or 'py') not found on PATH; required for 'serve'/'run-wasm'."
    }
    Assert-PortFree -TargetPort $Port
    $flags = Get-BuildFlags -IsWasm
    Invoke-WasmBuild $Target $flags
    $url = "http://localhost:$Port/?demo=$DemoName"
    $webDir = $Target.WebDir
    Write-Host "Serving $webDir at $url (no-cache) ..." -ForegroundColor Green
    $pyScript = @'
import functools, http.server, sys, webbrowser
class Server(http.server.ThreadingHTTPServer):
    allow_reuse_address = False
class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0')
        self.send_header('Pragma', 'no-cache')
        self.send_header('Expires', '0')
        super().end_headers()
Handler.extensions_map['.wasm'] = 'application/wasm'
port = int(sys.argv[1])
directory = sys.argv[2]
open_url = sys.argv[3] if len(sys.argv) > 3 else ''
with Server(('127.0.0.1', port), functools.partial(Handler, directory=directory)) as httpd:
    if open_url:
        webbrowser.open(open_url)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
'@
    $pyArgs = $py.Prefix + @("-c", $pyScript, "$Port", $webDir)
    if ($OpenBrowser) { $pyArgs += $url }
    & $py.Exe @pyArgs
}

function Invoke-Shdc {
    param([switch]$Check, [string[]]$ShdcArgs = @())
    if (-not (Test-Path "tools/shdc")) {
        return
    }
    Ensure-BuildDir
    $shdcExe = "./$BuildDir/oregl_shdc$exeExt"
    $needsBuild = -not (Test-Path $shdcExe)
    if (-not $needsBuild) {
        $exeTime = (Get-Item $shdcExe).LastWriteTimeUtc
        $newer = Get-ChildItem -Path "tools/shdc" -Filter "*.odin" | Where-Object { $_.LastWriteTimeUtc -gt $exeTime }
        if ($newer) { $needsBuild = $true }
    }
    if ($needsBuild) {
        Write-Host "Building tools/shdc -> $shdcExe..." -ForegroundColor Cyan
        $cmdArgs = @("build", "tools/shdc", "-out:$shdcExe") + (Get-LinkerArgs)
        & odin @cmdArgs
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to build tools/shdc"
        }
    }
    [string[]]$runArgs = if ($ShdcArgs.Count -gt 0) { @($ShdcArgs) } else { @("-all") }
    if ($Check) { $runArgs += "-check" }
    Write-Host "Running oregl_shdc $($runArgs -join ' ')..." -ForegroundColor Cyan
    & $shdcExe @runArgs
    if ($LASTEXITCODE -ne 0) {
        throw "oregl_shdc failed with exit code $LASTEXITCODE"
    }
}

function Invoke-ValidateShaders {
    if (Test-Path "scripts/validate_shaders.ps1") {
        Write-Host "Validating GLSL shaders (glslangValidator)..." -ForegroundColor Cyan
        & (Join-Path $RepoRoot "scripts/validate_shaders.ps1") @ExtraArgs
        if ($LASTEXITCODE -ne 0) { throw "Shader validation failed" }
    }
}

function Invoke-CheckLib {
    if (Test-Path "tools/shdc") {
        Invoke-OdinCheck "tools/shdc" "tools/shdc"
    }
    Invoke-OdinCheck "oregl (native)" "oregl" @("-no-entry-point")
    Invoke-OdinCheck "oregl (js_wasm32)" "oregl" @("-target:js_wasm32", "-no-entry-point")
    if (Test-Path "tests") {
        Invoke-OdinCheck "tests" "tests" @("-no-entry-point")
    }
}

function Invoke-CheckAll {
    Invoke-CheckLib
    Invoke-Shdc -Check
    Invoke-ValidateShaders
    foreach ($k in $Demos.Keys) {
        $d = $Demos[$k]
        if (Test-Path $d.SharedPkg) {
            Invoke-OdinCheck "$($d.SharedPkg) (native)" $d.SharedPkg @("-no-entry-point")
            Invoke-OdinCheck "$($d.SharedPkg) (js_wasm32)" $d.SharedPkg @("-target:js_wasm32", "-no-entry-point")
        }
        if (Test-Path $d.NativePkg) {
            Invoke-OdinCheck $d.NativePkg $d.NativePkg
        }
        if (Test-Path $d.WasmPkg) {
            Invoke-OdinCheck "$($d.WasmPkg) (js_wasm32)" $d.WasmPkg @("-target:js_wasm32")
        }
    }
}

function Invoke-SmokeAll {
    $flags = Get-BuildFlags
    foreach ($k in $Demos.Keys) {
        $d = $Demos[$k]
        if (-not (Test-Path $d.NativePkg)) { continue }
        Invoke-NativeBuild $d $flags
        Write-Host "Smoke-testing $k ($($d.OutExe))..." -ForegroundColor Green
        & $d.OutExe --smoke-test
        if ($LASTEXITCODE -ne 0) {
            throw "Smoke test failed for '$k' (exit $LASTEXITCODE)"
        }
    }
}

Push-Location $RepoRoot
try {
    if ($Action -eq "help") {
        Show-Help
        exit 0
    }

    Assert-Odin
    $Selected = $Demos[$Demo]

    switch ($Action) {
        "clean" {
            if (Test-Path $BuildDir) {
                Write-Host "Cleaning $BuildDir..." -ForegroundColor Yellow
                Remove-Item -Recurse -Force $BuildDir
            }
        }
        "check-lib" {
            Invoke-CheckLib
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
        "test" {
            Ensure-BuildDir
            Write-Host "Testing tests..." -ForegroundColor Cyan
            & odin test tests -all-packages @ExtraArgs
            if ($LASTEXITCODE -ne 0) {
                throw "Tests failed with exit code $LASTEXITCODE"
            }
            if (Test-Path "tools/shdc") {
                Write-Host "Testing tools/shdc..." -ForegroundColor Cyan
                & odin test tools/shdc @ExtraArgs
                if ($LASTEXITCODE -ne 0) {
                    throw "tools/shdc tests failed with exit code $LASTEXITCODE"
                }
            }
        }
        "smoke" {
            Invoke-SmokeAll
        }
        "examples" {
            $nFlags = Get-BuildFlags
            $wFlags = Get-BuildFlags -IsWasm
            foreach ($k in $Demos.Keys) {
                $d = $Demos[$k]
                if (Test-Path $d.NativePkg) { Invoke-NativeBuild $d $nFlags }
                if (Test-Path $d.WasmPkg)   { Invoke-WasmBuild $d $wFlags }
            }
        }
        { $_ -in @("build", "native") } {
            Invoke-NativeBuild $Selected (Get-BuildFlags) $ExtraArgs
        }
        "wasm" {
            Invoke-WasmBuild $Selected (Get-BuildFlags -IsWasm) $ExtraArgs
        }
        "serve" {
            Invoke-WasmServe $Selected -DemoName $Demo -OpenBrowser $false
        }
        "run-wasm" {
            Invoke-WasmServe $Selected -DemoName $Demo -OpenBrowser $true
        }
        "release" {
            Invoke-NativeBuild $Selected @("-o:speed", "-microarch:native") $ExtraArgs
            Invoke-WasmBuild $Selected @("-o:speed") $ExtraArgs
        }
        { $_ -in @("run", "run-native") } {
            Invoke-NativeBuild $Selected (Get-BuildFlags)
            Write-Host "Running $($Selected.OutExe)..." -ForegroundColor Green
            & $Selected.OutExe @ExtraArgs
            if ($LASTEXITCODE -ne 0) {
                throw "Demo exited with code $LASTEXITCODE"
            }
        }
        "debug" {
            Invoke-NativeBuild $Selected @("-debug") $ExtraArgs
            $raddbg = if ($env:RADDBG_PATH -and (Test-Path $env:RADDBG_PATH)) {
                $env:RADDBG_PATH
            } else {
                $cmd = Get-Command raddbg -ErrorAction SilentlyContinue
                if ($cmd) { $cmd.Source } else { $null }
            }
            if ($raddbg) {
                Write-Host "Launching RAD Debugger..." -ForegroundColor Green
                $raddbgArgs = @($Selected.OutExe, "--auto_run")
                if (Test-Path "oregl.raddbg") {
                    $raddbgArgs += "--project:oregl.raddbg"
                }
                Start-Process -FilePath $raddbg -ArgumentList $raddbgArgs
            } else {
                Write-Warning "RAD Debugger not found (set RADDBG_PATH or add raddbg to PATH). Running normally."
                & $Selected.OutExe
            }
        }
    }
} finally {
    Pop-Location
}
