<#
.SYNOPSIS
    Builds both DIII variants (original + Anpimi) and packages a FOMOD installer zip.

.DESCRIPTION
    Configures and builds the release preset of each variant, verifies each DLL has no
    forbidden runtime dependencies, then writes:
      dist/original/SKSE/Plugins/<name>.dll
      dist/anpimi/SKSE/Plugins/<name>.dll
      dist/<project>-<version>.zip   (FOMOD layout, forward-slash entries)

.PARAMETER SkipBuild
    Package the existing builds without configuring or building.

.PARAMETER CopyZip
    Also copy the zip to every directory in DEPLOY_ZIP_TARGET_DIRS from .env, if set.

.PARAMETER ReleaseTag
    Use a Git release tag (X.Y.Z or vX.Y.Z) for both DLLs and the FOMOD package.
#>
[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$CopyZip,
    [string]$ReleaseTag
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot "common.ps1")

$repoRoot = Split-Path -Parent $PSScriptRoot
$binaryName = "inventory_injector_known_spells_skse"
$distDir = Join-Path $repoRoot "dist"

# name = dist subfolder / FOMOD folder; configure+build presets; build configuration dir.
$variants = @(
    @{ Dist = "original"; Fomod = "DIII-Original"; Configure = "vs2022-release"; Build = "build-release" },
    @{ Dist = "anpimi"; Fomod = "DIII-Anpimi"; Configure = "vs2022-release-anpimi"; Build = "build-release-anpimi" }
)
$configuration = "RelWithDebInfo"

$cmakeText = Get-Content -Raw (Join-Path $repoRoot "CMakeLists.txt")
$versionMatch = [regex]::Match($cmakeText, 'project\(\s*(\w+)\s+VERSION\s+([0-9.]+)')
if (-not $versionMatch.Success) {
    throw "Could not read project name/version from CMakeLists.txt"
}
$projectName = $versionMatch.Groups[1].Value
$defaultVersion = $versionMatch.Groups[2].Value
$version = if ($ReleaseTag) { ConvertFrom-ReleaseTag -Tag $ReleaseTag } else { $defaultVersion }

foreach ($v in $variants) {
    if (-not $SkipBuild) {
        & (Join-Path $PSScriptRoot "configure.ps1") -Preset $v.Configure -NoDeploy -ReleaseVersion $version
        & (Join-Path $PSScriptRoot "build.ps1") -Preset $v.Build
    }

    $sourceDll = Join-Path $repoRoot ("build/{0}/{1}/{2}.dll" -f $v.Configure, $configuration, $binaryName)
    if (-not (Test-Path $sourceDll)) {
        throw "Built DLL not found: $sourceDll (run without -SkipBuild)"
    }

    Assert-NoForbiddenDependencies -DllPath $sourceDll
    $dllVersion = Get-SksePluginVersion -DllPath $sourceDll
    if ($dllVersion -ne $version) {
        throw "DLL version $dllVersion does not match package version $version for $($v.Dist). Rebuild both variants."
    }

    $v.SourceDll = $sourceDll
}

$hashes = @($variants | ForEach-Object { (Get-FileHash -LiteralPath $_.SourceDll).Hash })
if ($hashes[0] -eq $hashes[1]) {
    throw "The original and Anpimi builds have identical DLLs. Check the build presets."
}

foreach ($v in $variants) {
    $pluginDir = Join-Path $distDir ("{0}/SKSE/Plugins" -f $v.Dist)
    New-Item -ItemType Directory -Path $pluginDir -Force | Out-Null
    Copy-Item -LiteralPath $v.SourceDll -Destination $pluginDir -Force
    $v.PackagedDll = Join-Path $pluginDir "$binaryName.dll"
}

# zip entry name (always '/') -> source file
$entries = [ordered]@{
    "fomod/info.xml"                                              = Join-Path $repoRoot "fomod/info.xml"
    "fomod/ModuleConfig.xml"                                      = Join-Path $repoRoot "fomod/ModuleConfig.xml"
    "LICENSE"                                                     = Join-Path $repoRoot "LICENSE"
    "Common/SKSE/Plugins/DIII/known_spells.json"                  = Join-Path $repoRoot "config/known_spells.json"
    "Common/Interface/KnownSpellTomeIcon/knownSpellTomeIcon.swf"  = Join-Path $repoRoot "assets/Interface/KnownSpellTomeIcon/knownSpellTomeIcon.swf"
}
foreach ($v in $variants) {
    $entries["{0}/SKSE/Plugins/{1}.dll" -f $v.Fomod, $binaryName] = $v.PackagedDll
}

$zipPath = Join-Path $distDir ("{0}-{1}.zip" -f $projectName, $version)
$temporaryZip = "$zipPath.tmp"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

foreach ($file in $entries.Values) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Missing packaging input: $file"
    }
}
[xml]$info = Get-Content -Raw -LiteralPath $entries["fomod/info.xml"]
[xml]$moduleConfig = Get-Content -Raw -LiteralPath $entries["fomod/ModuleConfig.xml"]
if ($info.fomod.Version -ne $defaultVersion -or -not $moduleConfig.config.moduleName) {
    throw "FOMOD metadata is invalid or its version differs from CMakeLists.txt."
}
$info.fomod.Version = $version

if (Test-Path -LiteralPath $temporaryZip) {
    Remove-Item -LiteralPath $temporaryZip -Force
}
$zip = [System.IO.Compression.ZipFile]::Open($temporaryZip, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    # Use the earliest ZIP timestamp so archive metadata is independent of build and packaging times.
    $entryTimestamp = [DateTimeOffset]::new(1980, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
    foreach ($entryName in $entries.Keys) {
        $entry = $zip.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Optimal)
        $entry.LastWriteTime = $entryTimestamp
        $stream = $entry.Open()
        try {
            if ($entryName -eq "fomod/info.xml") {
                $info.Save($stream)
            }
            else {
                $source = [System.IO.File]::OpenRead($entries[$entryName])
                try { $source.CopyTo($stream) }
                finally { $source.Dispose() }
            }
        }
        finally { $stream.Dispose() }
    }
}
finally {
    $zip.Dispose()
}
Move-Item -LiteralPath $temporaryZip -Destination $zipPath -Force
Write-Host "Created: $zipPath"

if ($CopyZip) {
    $targets = @(Get-DotEnvPathList -Path (Join-Path $repoRoot ".env") -Key "DEPLOY_ZIP_TARGET_DIRS")
    if ($targets.Count -eq 0) {
        Write-Warning "-CopyZip specified but DEPLOY_ZIP_TARGET_DIRS is missing or empty in .env"
    }
    foreach ($target in $targets) {
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        Copy-Item -Path $zipPath -Destination $target -Force
        Write-Host "Copied zip to: $target"
    }
}
