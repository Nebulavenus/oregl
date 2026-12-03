param (
    [Parameter(Position=0)]
    [ValidateSet("build", "run", "test", "check", "debug", "release", "clean")]
    [string]$Action = "build",

    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$ExtraArgs = @()
)

$ErrorActionPreference = "Stop"

# Tooling paths
if (Test-Path "E:\OdinLang\raddbg") {
    $env:PATH = "E:\OdinLang\raddbg;$env:PATH"
}

$BuildDir = "build"
$OutExe = "$BuildDir/game.exe"
$Source = if (Test-Path "src") { "src" } else { "." }
$ProjectFile = "game.raddbg"

$isWin = $IsWindows -or ($env:OS -eq "Windows_NT")
$hasRadlink = $isWin -and (Get-Command radlink -ErrorAction SilentlyContinue)
$linkerArgs = if ($hasRadlink) { @("-linker:radlink") } else { @() }

$RaddbgPath = $env:RADDBG_PATH
if (-not $RaddbgPath -or -not (Test-Path $RaddbgPath)) {
    $RaddbgPath = "E:\OdinLang\raddbg\raddbg.exe"
}

function Compile-Shaders {
    $shaderDir = "src/shaders"
    $commonDir = "$shaderDir/common"
    if (-not (Test-Path $shaderDir)) {
        return
    }
    $glslc = Get-Command glslc -ErrorAction SilentlyContinue
    if (-not $glslc -and (Test-Path "C:\VulkanSDK")) {
        $found = Get-ChildItem -Path "C:\VulkanSDK" -Filter "glslc.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { $glslc = $found.FullName }
    }
    if (-not $glslc) {
        Write-Warning "glslc not found; relying on existing .spv binaries."
        return
    }

    # Track newest modification time among common headers so modifying a header triggers recompile
    $commonNewest = Get-ChildItem -Path $commonDir -Filter "*.glsl" -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $commonTime = if ($commonNewest) { $commonNewest.LastWriteTime } else { [DateTime]::MinValue }

    $shaders = Get-ChildItem -Path $shaderDir -Include "*.vert", "*.frag", "*.comp" -File -Recurse
    foreach ($s in $shaders) {
        $spv = "$($s.FullName).spv"
        $srcTime = if ($s.LastWriteTime -gt $commonTime) { $s.LastWriteTime } else { $commonTime }
        if (-not (Test-Path $spv) -or ($srcTime -gt (Get-Item $spv).LastWriteTime)) {
            Write-Host "Compiling shader $($s.Name) -> $($s.Name).spv..." -ForegroundColor Magenta
            & $glslc --target-env=vulkan1.0 -O -I "$commonDir" $s.FullName -o $spv
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to compile shader $($s.FullName)"
            }
        }
    }
}

function Ensure-BuildDir {
    Compile-Shaders
    if (-not (Test-Path $BuildDir)) {
        New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null
    }
    $odinRoot = (& odin root 2>$null)
    if ($odinRoot) {
        $sdlDll = Join-Path $odinRoot.Trim() "vendor/sdl3/SDL3.dll"
        if (Test-Path $sdlDll) {
            if (-not (Test-Path "$BuildDir/SDL3.dll")) { Copy-Item $sdlDll "$BuildDir/SDL3.dll" -Force }
            if (-not (Test-Path "SDL3.dll"))            { Copy-Item $sdlDll "SDL3.dll" -Force }
        }
        $ttfDll = Join-Path $odinRoot.Trim() "vendor/sdl3/ttf/SDL3_ttf.dll"
        if (Test-Path $ttfDll) {
            if (-not (Test-Path "$BuildDir/SDL3_ttf.dll")) { Copy-Item $ttfDll "$BuildDir/SDL3_ttf.dll" -Force }
            if (-not (Test-Path "SDL3_ttf.dll"))            { Copy-Item $ttfDll "SDL3_ttf.dll" -Force }
        }
    }
}

function Invoke-OdinBuild {
    param($Output, $BuildFlags = @())

    Ensure-BuildDir
    Write-Host "Building $Output..." -ForegroundColor Cyan
    $buildArgs = @("build", $Source, "-out:$Output") + $linkerArgs + @("-show-timings") + $BuildFlags + $ExtraArgs
    odin @buildArgs
    return $LASTEXITCODE
}

switch ($Action) {
    "clean" {
        if (Test-Path $BuildDir) {
            Write-Host "Cleaning $BuildDir..." -ForegroundColor Yellow
            Remove-Item -Recurse -Force $BuildDir
        }
    }
    "check" {
        Compile-Shaders
        Write-Host "Checking $Source..." -ForegroundColor Cyan
        odin check $Source @ExtraArgs
    }
    "test" {
        Ensure-BuildDir
        $testTarget = if (Test-Path "tests") { "tests" } else { $Source }
        Write-Host "Testing $testTarget..." -ForegroundColor Cyan
        odin test $testTarget -all-packages @ExtraArgs
    }
    "build" {
        Invoke-OdinBuild $OutExe @("-debug")
    }
    "release" {
        Invoke-OdinBuild $OutExe @("-o:speed", "-microarch:native")
    }
    "run" {
        if ((Invoke-OdinBuild $OutExe @("-debug")) -eq 0) {
            Write-Host "Running $OutExe..." -ForegroundColor Green
            & $OutExe
        }
    }
    "debug" {
        if ((Invoke-OdinBuild $OutExe @("-debug")) -eq 0) {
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
}
