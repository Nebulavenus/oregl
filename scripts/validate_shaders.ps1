param(
    [string[]]$Dirs = @(),
    [switch]$Strict
)

$ErrorActionPreference = "Stop"

function Find-GlslangValidator {
    $cmd = Get-Command glslangValidator -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    if ($env:VULKAN_SDK) {
        foreach ($rel in @("Bin/glslangValidator.exe", "bin/glslangValidator")) {
            $candidate = Join-Path $env:VULKAN_SDK $rel
            if (Test-Path $candidate) { return $candidate }
        }
    }
    return $null
}

$validator = Find-GlslangValidator
if (-not $validator) {
    $msg = "glslangValidator not found on PATH or VULKAN_SDK; skipping GLSL validation."
    if ($Strict) {
        throw $msg
    }
    Write-Warning $msg
    exit 0
}

if ($Dirs.Count -eq 0) {
    $foundDirs = Get-ChildItem -Path "examples" -Directory -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq "shaders" } |
        Select-Object -ExpandProperty FullName
    if ($foundDirs) {
        $Dirs = @($foundDirs)
    }
}

if ($Dirs.Count -eq 0) {
    Write-Host "No shader directories found." -ForegroundColor Yellow
    exit 0
}

$FULLSCREEN_VERT = @"
#version 300 es
precision highp float;
out vec2 v_uv;
void main() {
	vec2 p = vec2((gl_VertexID & 1) * 2, (gl_VertexID >> 1) * 2);
	v_uv = p;
	gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
"@

function Expand-Includes {
    param([string]$Source, [string]$BaseDir, [string[]]$Stack = @(), [int]$Depth = 0)
    if ($Depth -gt 16) {
        throw "Shader #include depth exceeded 16"
    }
    $out = New-Object System.Text.StringBuilder
    $inComment = $false
    foreach ($line in ($Source -split "`r?`n")) {
        $lt = $line.TrimStart()
        if (-not $inComment -and $lt -match '^#include\s+"([^"]+)"') {
            $incName = $Matches[1]
            if ($Stack -contains $incName) {
                throw "Circular shader #include detected: $incName"
            }
            $incPath = Join-Path $BaseDir $incName
            if (-not (Test-Path $incPath)) {
                throw "Missing shader #include file: $incPath"
            }
            $incSrc = Get-Content -Path $incPath -Raw
            $expanded = Expand-Includes -Source $incSrc -BaseDir $BaseDir -Stack ($Stack + $incName) -Depth ($Depth + 1)
            [void]$out.Append($expanded)
            continue
        }
        [void]$out.AppendLine($line)
        $i = 0
        while ($i -lt $line.Length) {
            if ($inComment) {
                if ($i + 1 -lt $line.Length -and $line[$i] -eq '*' -and $line[$i + 1] -eq '/') {
                    $inComment = $false
                    $i += 2
                    continue
                }
                $i++
            } else {
                if ($i + 1 -lt $line.Length -and $line[$i] -eq '/' -and $line[$i + 1] -eq '/') {
                    break
                }
                if ($i + 1 -lt $line.Length -and $line[$i] -eq '/' -and $line[$i + 1] -eq '*') {
                    $inComment = $true
                    $i += 2
                    continue
                }
                $i++
            }
        }
    }
    return $out.ToString()
}

function Adapt-ToGL330 {
    param([string]$Source, [string]$BaseDir)
    $expanded = Expand-Includes -Source $Source -BaseDir $BaseDir
    $out = New-Object System.Text.StringBuilder
    [void]$out.AppendLine("#version 330 core")
    $inPrecision = $false
    foreach ($line in ($expanded -split "`r?`n")) {
        $lt = $line.TrimStart()
        if ($lt -match '^#version\b') {
            continue
        }
        if ($lt -match '^#extension\s+GL_GOOGLE_include_directive\b') {
            continue
        }
        $cur = $line
        $stripped = $false
        if ($inPrecision) {
            $semi = $cur.IndexOf(';')
            if ($semi -lt 0) { continue }
            $cur = $cur.Substring($semi + 1)
            $inPrecision = $false
            $stripped = $true
        }
        while ($true) {
            $clt = $cur.TrimStart()
            if ($clt -notmatch '^precision(\s|$)') { break }
            $semi = $clt.IndexOf(';')
            if ($semi -lt 0) {
                $inPrecision = $true
                $cur = ""
                $stripped = $true
                break
            }
            $cur = $clt.Substring($semi + 1)
            $stripped = $true
        }
        if ($stripped -and $cur.Trim().Length -eq 0) {
            continue
        }
        [void]$out.AppendLine($cur)
    }
    return $out.ToString()
}

function Invoke-Glslang {
    param([string[]]$GlslangArgs)
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = & $validator @GlslangArgs 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
    $lines = $out | ForEach-Object {
        if ($_ -is [System.Management.Automation.ErrorRecord]) {
            $_.Exception.Message
        } else {
            $_.ToString()
        }
    } | Where-Object { $_ -and $_.Trim().Length -gt 0 }
    return [pscustomobject]@{
        ExitCode = $code
        Output   = $lines -join "`n"
    }
}

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("oregl_shader_val_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempDir | Out-Null

$shaderCount = 0
$linkCount = 0
$failures = @()

try {
    $fullscreenVertPath = Join-Path $tempDir "oregl_fullscreen.vert"
    [System.IO.File]::WriteAllText($fullscreenVertPath, $FULLSCREEN_VERT, [System.Text.UTF8Encoding]::new($false))

    foreach ($dir in $Dirs) {
        if (-not (Test-Path $dir)) { continue }
        $absDir = (Resolve-Path $dir).Path
        $relDir = $absDir
        $cwd = (Get-Location).Path
        if ($absDir.StartsWith($cwd)) {
            $relDir = $absDir.Substring($cwd.Length).TrimStart('\', '/')
        }

        $files = Get-ChildItem -Path $absDir -File | Where-Object { $_.Extension -in @(".vert", ".frag") } | Sort-Object Name
        foreach ($f in $files) {
            $shaderCount++
            $stage = $f.Extension.TrimStart('.')

            $esRes = Invoke-Glslang @("-I$absDir", "-l", $f.FullName)
            if ($esRes.ExitCode -ne 0) {
                $failures += [pscustomobject]@{
                    Target = "$relDir/$($f.Name) [ES 3.00]"
                    Output = $esRes.Output.Trim()
                }
            }

            try {
                $rawSrc = Get-Content -Path $f.FullName -Raw
                $gl330Src = Adapt-ToGL330 -Source $rawSrc -BaseDir $absDir
                $gl330Path = Join-Path $tempDir ("gl330_" + $shaderCount + "." + $stage)
                [System.IO.File]::WriteAllText($gl330Path, $gl330Src, [System.Text.UTF8Encoding]::new($false))
                $glRes = Invoke-Glslang @($gl330Path)
                if ($glRes.ExitCode -ne 0) {
                    $failures += [pscustomobject]@{
                        Target = "$relDir/$($f.Name) [GL 330 core]"
                        Output = $glRes.Output.Trim()
                    }
                }
            } catch {
                $failures += [pscustomobject]@{
                    Target = "$relDir/$($f.Name) [GL 330 adapt]"
                    Output = $_.Exception.Message
                }
            }
        }

        $manifestPath = Join-Path $absDir "shaders.json"
        $linkedPairs = New-Object System.Collections.Generic.HashSet[string]
        if (Test-Path $manifestPath) {
            $manifest = Get-Content -Path $manifestPath -Raw | ConvertFrom-Json
            foreach ($pair in $manifest.links) {
                $linkCount++
                $vPath = if ($pair.vert -eq "@fullscreen") { $fullscreenVertPath } else { Join-Path $absDir $pair.vert }
                $fPath = Join-Path $absDir $pair.frag
                [void]$linkedPairs.Add("$($pair.vert)|$($pair.frag)")

                $linkArgs = @("-I$absDir", "-l")
                if ($pair.defines) {
                    foreach ($d in $pair.defines) {
                        $linkArgs += "-D$d"
                    }
                }
                $linkArgs += @($vPath, $fPath)
                $linkRes = Invoke-Glslang $linkArgs
                if ($linkRes.ExitCode -ne 0) {
                    $pairLabel = if ($pair.name) { $pair.name } else { "$($pair.vert) + $($pair.frag)" }
                    $failures += [pscustomobject]@{
                        Target = "$relDir [$pairLabel link]"
                        Output = $linkRes.Output.Trim()
                    }
                }
            }
        }

        foreach ($f in $files | Where-Object { $_.Extension -eq ".vert" }) {
            $stem = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
            $fragName = "$stem.frag"
            $fragPath = Join-Path $absDir $fragName
            $key = "$($f.Name)|$fragName"
            if ((Test-Path $fragPath) -and (-not $linkedPairs.Contains($key))) {
                $linkCount++
                $linkRes = Invoke-Glslang @("-I$absDir", "-l", $f.FullName, $fragPath)
                if ($linkRes.ExitCode -ne 0) {
                    $failures += [pscustomobject]@{
                        Target = "$relDir [$($f.Name) + $fragName link]"
                        Output = $linkRes.Output.Trim()
                    }
                }
            }
        }
    }
} finally {
    if (Test-Path $tempDir) {
        Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
    }
}

$sw.Stop()

if ($failures.Count -gt 0) {
    Write-Host "Shader validation FAILED ($($failures.Count) error(s)):" -ForegroundColor Red
    foreach ($fail in $failures) {
        Write-Host "  --- $($fail.Target) ---" -ForegroundColor Red
        Write-Host $fail.Output
    }
    exit 1
}

Write-Host ("Validated {0} shader(s) (ES 3.00 + GL 330 core) and {1} stage link pair(s) in {2} ms." -f $shaderCount, $linkCount, $sw.ElapsedMilliseconds) -ForegroundColor Green
exit 0
