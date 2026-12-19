# Shared helpers for deploy.ps1 and package.ps1. Dot-source this file.

function ConvertFrom-ReleaseTag {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Tag
    )

    if ($Tag -cnotmatch '\Av?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z') {
        throw "Invalid release tag '$Tag'. Use X.Y.Z or vX.Y.Z with no leading zeros."
    }

    $version = $Tag.TrimStart('v')
    $parsed = $null
    if (-not [version]::TryParse($version, [ref]$parsed) -or
        $parsed.Major -gt 255 -or $parsed.Minor -gt 255 -or $parsed.Build -gt 4095) {
        throw "Release tag '$Tag' exceeds the SKSE plugin version limits (255.255.4095)."
    }
    return $version
}

function Get-TaggedCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$Tag
    )

    $null = ConvertFrom-ReleaseTag -Tag $Tag
    $commit = git -C $RepoRoot rev-parse --verify "refs/tags/${Tag}^{commit}"
    if ($LASTEXITCODE -ne 0) { throw "Release tag '$Tag' does not resolve to a commit." }
    return $commit
}

function Get-ReleaseAssetAction {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$Assets = @(),
        [Parameter(Mandatory)][string]$FileName,
        [Parameter(Mandatory)][string]$Sha256
    )

    $matching = @($Assets | Where-Object { $_.name -eq $FileName })
    if ($matching.Count -eq 0) { return "upload" }
    if ($matching.Count -ne 1 -or $matching[0].digest -ne "sha256:$Sha256" -or
        $matching[0].state -ne "uploaded") {
        throw "Release asset '$FileName' already exists with different or missing content. Refusing to overwrite it."
    }
    return "already-uploaded"
}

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

function Get-SksePluginVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$DllPath
    )

    # SKSEPlugin_Version exports a data structure. Read it from the PE file without loading the DLL.
    $devCmd = Get-VisualStudioDevCmd
    $cmd = '"{0}" -arch=x64 && dumpbin /nologo /exports "{1}"' -f $devCmd, $DllPath
    $output = cmd /c $cmd 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "dumpbin failed to read SKSE plugin exports from $DllPath"
    }
    $export = [regex]::Match(($output -join "`n"), '(?im)^\s*\d+\s+[0-9a-f]+\s+([0-9a-f]+)\s+SKSEPlugin_Version\b')
    if (-not $export.Success) {
        throw "SKSEPlugin_Version export missing from $DllPath"
    }
    $rva = [Convert]::ToInt64($export.Groups[1].Value, 16)

    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($DllPath))
    try {
        $reader.BaseStream.Position = 0x3c
        $peHeader = $reader.ReadUInt32()
        $reader.BaseStream.Position = $peHeader
        if ($reader.ReadUInt32() -ne 0x4550) { throw "Invalid PE header in $DllPath" }
        $reader.BaseStream.Position = $peHeader + 6
        $sections = $reader.ReadUInt16()
        $reader.BaseStream.Position = $peHeader + 20
        $optionalHeaderSize = $reader.ReadUInt16()
        $sectionTable = $peHeader + 24 + $optionalHeaderSize

        for ($i = 0; $i -lt $sections; $i++) {
            $reader.BaseStream.Position = $sectionTable + $i * 40 + 12
            $virtualAddress = [long]$reader.ReadUInt32()
            $rawSize = [long]$reader.ReadUInt32()
            $rawOffset = [long]$reader.ReadUInt32()
            if ($rva -lt $virtualAddress -or $rva + 8 -gt $virtualAddress + $rawSize) { continue }

            $reader.BaseStream.Position = $rawOffset + $rva - $virtualAddress
            if ($reader.ReadUInt32() -ne 1) { throw "Unknown SKSE plugin metadata format in $DllPath" }
            $packed = $reader.ReadUInt32()
            $major = ($packed -shr 24) -band 0xff
            $minor = ($packed -shr 16) -band 0xff
            $patch = ($packed -shr 4) -band 0xfff
            $build = $packed -band 0xf
            if ($build -ne 0) { return "$major.$minor.$patch.$build" }
            return "$major.$minor.$patch"
        }
        throw "SKSE plugin metadata RVA is outside the DLL's sections: $DllPath"
    }
    finally {
        $reader.Dispose()
    }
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
