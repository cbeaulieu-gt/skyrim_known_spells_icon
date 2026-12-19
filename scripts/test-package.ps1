<#
.SYNOPSIS
    Verifies a generated FOMOD package and its two staged DLLs.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ZipPath,
    [string]$ExpectedVersion
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot "common.ps1")

$ZipPath = (Resolve-Path -LiteralPath $ZipPath).Path
$distDir = Split-Path -Parent $ZipPath
$dllName = "inventory_injector_known_spells_skse.dll"

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
    $expected = @(
        "fomod/ModuleConfig.xml",
        "fomod/info.xml",
        "LICENSE",
        "Common/SKSE/Plugins/DIII/known_spells.json",
        "Common/Interface/KnownSpellTomeIcon/knownSpellTomeIcon.swf",
        "DIII-Original/SKSE/Plugins/$dllName",
        "DIII-Anpimi/SKSE/Plugins/$dllName"
    )
    if (Compare-Object $expected @($zip.Entries.FullName)) {
        throw "ZIP entries differ from the expected FOMOD layout."
    }

    # ZIP timestamps store calendar fields without a time-zone offset.
    $expectedTimestamp = [DateTime]::new(1980, 1, 1, 0, 0, 0)
    foreach ($entry in $zip.Entries) {
        if ($entry.LastWriteTime.DateTime -ne $expectedTimestamp) {
            throw "ZIP entry '$($entry.FullName)' does not use the fixed archive timestamp."
        }
    }

    $reader = [System.IO.StreamReader]::new($zip.GetEntry("fomod/ModuleConfig.xml").Open())
    try { [xml]$moduleConfig = $reader.ReadToEnd() }
    finally { $reader.Dispose() }

    $reader = [System.IO.StreamReader]::new($zip.GetEntry("fomod/info.xml").Open())
    try { [xml]$info = $reader.ReadToEnd() }
    finally { $reader.Dispose() }

    if (-not $ZipPath.EndsWith("-$($info.fomod.Version).zip")) {
        throw "FOMOD version does not match the archive name."
    }
    if ($ExpectedVersion -and $info.fomod.Version -ne $ExpectedVersion) {
        throw "FOMOD version does not match the expected release version $ExpectedVersion."
    }

    $common = $moduleConfig.config.requiredInstallFiles.folder
    $group = $moduleConfig.config.installSteps.installStep.optionalFileGroups.group
    $plugins = @($group.plugins.plugin)
    if ($group.type -ne "SelectExactlyOne" -or $plugins.Count -ne 2) {
        throw "The installer must offer exactly two mutually exclusive variants."
    }
    if ($common.source -ne "Common" -or $common.destination -ne "") {
        throw "Shared assets must install under the Data root."
    }

    $variants = @{ "DIII-Original" = "original"; "DIII-Anpimi" = "anpimi" }
    $hashes = @{}
    foreach ($plugin in $plugins) {
        $folder = $plugin.files.folder
        if (-not $variants.ContainsKey($folder.source) -or $folder.destination -ne "") {
            throw "Each variant must install its DLL under the same Data root."
        }
        $entry = $zip.GetEntry("$($folder.source)/SKSE/Plugins/$dllName")
        $stream = $entry.Open()
        try { $hash = (Get-FileHash -InputStream $stream).Hash }
        finally { $stream.Dispose() }

        $stagedDll = Join-Path $distDir "$($variants[$folder.source])/SKSE/Plugins/$dllName"
        if ($hash -ne (Get-FileHash -LiteralPath $stagedDll).Hash) {
            throw "Packaged DLL does not match the staged DLL: $($folder.source)"
        }
        if ((Get-SksePluginVersion -DllPath $stagedDll) -ne $info.fomod.Version) {
            throw "Packaged DLL version does not match the FOMOD version: $($folder.source)"
        }
        $hashes[$folder.source] = $hash
    }
    if ($hashes.Count -ne 2 -or $hashes["DIII-Original"] -eq $hashes["DIII-Anpimi"]) {
        throw "The installer must contain two different DLLs."
    }

    $reader = [System.IO.StreamReader]::new($zip.GetEntry("Common/SKSE/Plugins/DIII/known_spells.json").Open())
    try { $null = $reader.ReadToEnd() | ConvertFrom-Json }
    finally { $reader.Dispose() }

    $stream = $zip.GetEntry("Common/Interface/KnownSpellTomeIcon/knownSpellTomeIcon.swf").Open()
    try {
        $signature = [byte[]]@($stream.ReadByte(), $stream.ReadByte(), $stream.ReadByte())
        if ([Text.Encoding]::ASCII.GetString($signature) -notin @("FWS", "CWS", "ZWS")) {
            throw "The icon must be a SWF asset, not a Git LFS pointer."
        }
    }
    finally { $stream.Dispose() }

    Write-Host "FOMOD verified. Original SHA256: $($hashes['DIII-Original'])"
    Write-Host "Anpimi SHA256: $($hashes['DIII-Anpimi'])"
}
finally {
    $zip.Dispose()
}
