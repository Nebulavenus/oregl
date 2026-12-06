param(
    [string]$Destination = "",
    [switch]$RefreshFallback
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$patchFile = Join-Path $repoRoot "vendor/odin_patches/webgl2_pbo_odin_js.patch"
$fallbackFile = Join-Path $repoRoot "vendor/odin_patches/odin.js"

function Get-UpstreamOdinJs {
    $odinRoot = (& odin root 2>$null)
    if (-not $odinRoot) { return $null }
    $candidate = Join-Path $odinRoot.Trim() "core/sys/wasm/js/odin.js"
    if (Test-Path $candidate) { return (Resolve-Path $candidate).Path }
    return $null
}

function Test-UpstreamHasWebGL2Fixes {
    param([string]$Path)
    $raw = Get-Content -Path $Path -Raw
    return ($raw -match 'GetSyncParameter\s*:') -and
           ($raw -match 'GetQueryParameter\s*:') -and
           ($raw -match 'ReadnPixels\s*:[\s\S]{0,200}currentPixelPackBufferBinding')
}

$upstreamJs = Get-UpstreamOdinJs

if ($upstreamJs -and (Test-UpstreamHasWebGL2Fixes -Path $upstreamJs)) {
    Write-Host "Upstream odin.js already includes WebGL2 PBO/sync/query fixes (vendor/odin_patches/ can be removed)." -ForegroundColor Green
    if ($Destination) {
        Copy-Item $upstreamJs $Destination -Force
    }
    if ($RefreshFallback) {
        Copy-Item $upstreamJs $fallbackFile -Force
    }
    exit 0
}

$stagedOk = $false
if ($upstreamJs -and (Test-Path $patchFile) -and (Get-Command git -ErrorAction SilentlyContinue)) {
    $tempDir = Join-Path $env:TEMP ("oregl_odin_js_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempDir | Out-Null
    try {
        $workJs = Join-Path $tempDir "odin.js"
        Copy-Item $upstreamJs $workJs -Force
        Push-Location $tempDir
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $applyOut = & git apply --ignore-whitespace --whitespace=nowarn $patchFile 2>&1
            $applyCode = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $prevPref
            Pop-Location
        }
        if ($applyCode -eq 0) {
            if ($Destination) {
                Copy-Item $workJs $Destination -Force
            }
            if ($RefreshFallback) {
                Copy-Item $workJs $fallbackFile -Force
                Write-Host "Patched upstream odin.js cleanly and refreshed vendor/odin_patches/odin.js." -ForegroundColor Green
            }
            $stagedOk = $true
        } else {
            $msg = ($applyOut | ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { $_.ToString() } }) -join "`n"
            if ($RefreshFallback) {
                Write-Error "Failed to apply vendor/odin_patches/webgl2_pbo_odin_js.patch to upstream $upstreamJs`n$msg"
                exit 1
            }
            Write-Warning "Could not apply vendor/odin_patches/webgl2_pbo_odin_js.patch to upstream odin.js; falling back to vendor/odin_patches/odin.js.`n$msg"
        }
    } finally {
        if (Test-Path $tempDir) {
            Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
        }
    }
}

if (-not $stagedOk) {
    if (Test-Path $fallbackFile) {
        if ($Destination) {
            Copy-Item $fallbackFile $Destination -Force
        }
        if ($RefreshFallback) {
            Write-Warning "Could not locate upstream odin.js or git; kept existing vendor/odin_patches/odin.js."
        }
    } elseif ($upstreamJs) {
        Write-Warning "vendor/odin_patches/odin.js missing; copying unpatched upstream odin.js."
        if ($Destination) {
            Copy-Item $upstreamJs $Destination -Force
        }
    } else {
        throw "Failed to locate odin.js (neither vendor/odin_patches/odin.js nor upstream odin root found)."
    }
}
