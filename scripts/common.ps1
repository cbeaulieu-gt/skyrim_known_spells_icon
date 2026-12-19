# Shared helpers for deploy.ps1 and package.ps1. Dot-source this file.

function Get-VisualStudioDevCmd {
    $vswhere = "C:/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
    if (-not (Test-Path $vswhere)) {
        throw "vswhere.exe not found. Install Visual Studio Build Tools."
    }

    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $vsPath) {
        throw "MSVC build tools were not found by vswhere."
    }

    $devCmd = Join-Path $vsPath "Common7/Tools/VsDevCmd.bat"
    if (-not (Test-Path $devCmd)) {
        throw "VsDevCmd.bat not found at $devCmd"
    }

    return $devCmd.Replace('/', '\\')
}

function Get-DllDependencies {
    param(
        [string]$DllPath
    )

    $escapedDevCmd = Get-VisualStudioDevCmd
    $cmd = '"{0}" -arch=x64 && dumpbin /nologo /dependents "{1}"' -f $escapedDevCmd, $DllPath
    $output = cmd /c $cmd 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "dumpbin failed while checking dependencies for $DllPath`n$output"
    }

    $dependencies = @()
    foreach ($line in $output) {
        $match = [regex]::Match([string]$line, '^\s+([A-Za-z0-9_.-]+\.dll)\s*$', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if ($match.Success) {
            $dependencies += $match.Groups[1].Value.ToLowerInvariant()
        }
    }

    if ($dependencies.Count -eq 0) {
        throw "dumpbin did not report any dependencies for $DllPath"
    }

    return $dependencies | Select-Object -Unique
}

function Get-DotEnvValue {
    param(
        [string]$Path,
        [string]$Key
    )

    if (-not (Test-Path $Path)) {
        return $null
    }

    foreach ($line in Get-Content -Path $Path) {
        $trimmed = $line.Trim()
        if (-not $trimmed -or $trimmed.StartsWith("#")) {
            continue
        }

        $parts = $trimmed -split "=", 2
        if ($parts.Count -ne 2) {
            continue
        }

        $currentKey = $parts[0].Trim()
        if ($currentKey -ne $Key) {
            continue
        }

        $value = $parts[1].Trim()
        if (($value.StartsWith('"') -and $value.EndsWith('"')) -or ($value.StartsWith("'") -and $value.EndsWith("'"))) {
            $value = $value.Substring(1, $value.Length - 2)
        }
        return $value
    }

    return $null
}

function Get-DotEnvPathList {
    param(
        [string]$Path,
        [string]$Key
    )

    $rawValue = Get-DotEnvValue -Path $Path -Key $Key
    if (-not $rawValue) {
        return @()
    }

    $items = $rawValue -split "[;,]"
    $results = @()
    foreach ($item in $items) {
        $trimmed = $item.Trim()
        if ($trimmed) {
            $results += $trimmed
        }
    }

    return $results
}

function Assert-NoForbiddenDependencies {
    param(
        [Parameter(Mandatory)][string]$DllPath
    )

    $dependencies = Get-DllDependencies -DllPath $DllPath
    Write-Host ("Dependents of {0}: {1}" -f $DllPath, ($dependencies -join ", "))

    $forbiddenDependencies = @(
        "msvcp140d.dll",
        "vcruntime140d.dll",
        "vcruntime140_1d.dll",
        "ucrtbased.dll",
        "spdlogd.dll",
        "fmtd.dll",
        "spdlog.dll",
        "fmt.dll",
        "jsoncpp.dll",
        "jsoncppd.dll"
    )

    $badDependencies = @($dependencies | Where-Object { $forbiddenDependencies -contains $_ })
    if ($badDependencies.Count -gt 0) {
        $badList = ($badDependencies | Sort-Object -Unique) -join ", "
        throw "Blocked deployment: plugin imports disallowed runtime dependencies: $badList. Reconfigure and rebuild with x64-windows-static-md release presets."
    }
}
