<#
.SYNOPSIS
    Test release tag normalization and protection of existing release assets.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot "common.ps1")

$valid = @{
    "1.2.1" = "1.2.1"
    "v1.2.1" = "1.2.1"
    "0.0.0" = "0.0.0"
    "255.255.4095" = "255.255.4095"
}
foreach ($tag in $valid.Keys) {
    if ((ConvertFrom-ReleaseTag -Tag $tag) -ne $valid[$tag]) {
        throw "Incorrect normalization for $tag"
    }
}

foreach ($tag in @("1.2", "1.2.3.4", "1.2.0-rc.1", "01.2.0", "v1.02.0", "1.2.00", "V1.2.0", "256.0.0", "1.256.0", "1.2.4096", "999999999999.0.0", "1.2.3`n")) {
    $rejected = $false
    try { $null = ConvertFrom-ReleaseTag -Tag $tag }
    catch { $rejected = $true }
    if (-not $rejected) { throw "Invalid tag was accepted: $tag" }
}

$filename = "inventory_injector_known_spells_skse-1.2.1.zip"
$hash = "a" * 64
$matching = @{ name = $filename; digest = "sha256:$hash"; state = "uploaded" }
if ((Get-ReleaseAssetAction -Assets @() -FileName $filename -Sha256 $hash) -ne "upload") {
    throw "A new release asset must be eligible for upload."
}
if ((Get-ReleaseAssetAction -Assets @($matching) -FileName $filename -Sha256 $hash) -ne "already-uploaded") {
    throw "An identical uploaded asset must be reused."
}

foreach ($asset in @(
    @{ name = $filename; digest = "sha256:$('b' * 64)"; state = "uploaded" },
    @{ name = $filename; digest = $null; state = "uploaded" },
    @{ name = $filename; digest = "sha256:$hash"; state = "starter" }
)) {
    $rejected = $false
    try { $null = Get-ReleaseAssetAction -Assets @($asset) -FileName $filename -Sha256 $hash }
    catch { $rejected = $true }
    if (-not $rejected) { throw "An existing unverifiable asset must be protected from overwrite." }
}

Write-Host "Release tag and asset protection tests passed."

# Exercise the release script with local fixtures and mock the GitHub CLI.
# A test run must never create or modify a real GitHub release.
$fixtureDir = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) ".tmp/release-tests") ([IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $fixtureDir -Force | Out-Null
$fixtureZip = Join-Path $fixtureDir $filename
Set-Content -LiteralPath $fixtureZip -Value "release upload fixture"
$fixture = @{
    Commit = "a" * 40
    Hash = (Get-FileHash -LiteralPath $fixtureZip).Hash
    Exists = $false
    Assets = @()
    Calls = @()
}

function git {
    if ($args[2] -ne "rev-parse") { throw "Unexpected git command in release test." }
    $global:LASTEXITCODE = 0
    return $fixture.Commit
}

function gh {
    if ($args[0] -ne "release") { throw "Unexpected gh command in release test." }
    $operation = $args[1]
    $fixture.Calls += $operation
    $global:LASTEXITCODE = 0
    switch ($operation) {
        "view" {
            if (-not $fixture.Exists) {
                $global:LASTEXITCODE = 1
                return "release not found"
            }
            return (@{ tagName = "1.2.1"; assets = $fixture.Assets } | ConvertTo-Json -Depth 4 -Compress)
        }
        "create" {
            if ("--draft" -notin $args -or "--verify-tag" -notin $args) {
                throw "A new release must be created as a draft for an existing tag."
            }
            $fixture.Exists = $true
            $fixture.Assets = @(@{ name = $filename; digest = "sha256:$($fixture.Hash)"; state = "uploaded" })
        }
        "upload" {
            if ("--clobber" -in $args) { throw "Existing release assets must never be overwritten." }
            $fixture.Assets = @(@{ name = $filename; digest = "sha256:$($fixture.Hash)"; state = "uploaded" })
        }
        default { throw "Unexpected release operation: $operation" }
    }
}

$publishParams = @{
    Tag = "1.2.1"
    Commit = $fixture.Commit
    ZipPath = $fixtureZip
    Sha256 = $fixture.Hash
    Repository = "fixture/test-repo"
}
$publishScript = Join-Path $PSScriptRoot "publish-release.ps1"
try {
    & $publishScript @publishParams
    if (($fixture.Calls -join ",") -ne "view,create,view") { throw "Expected draft creation and verification." }

    $fixture.Calls = @()
    & $publishScript @publishParams
    if (($fixture.Calls -join ",") -ne "view") { throw "An identical release asset must be reused." }

    $fixture.Calls = @()
    $fixture.Assets = @()
    & $publishScript @publishParams
    if (($fixture.Calls -join ",") -ne "view,upload,view") { throw "Expected upload to the existing release and verification." }

    $fixture.Calls = @()
    $fixture.Assets = @(@{ name = $filename; digest = "sha256:$('b' * 64)"; state = "uploaded" })
    $rejected = $false
    try { & $publishScript @publishParams }
    catch { $rejected = $true }
    if (-not $rejected -or ($fixture.Calls -join ",") -ne "view") {
        throw "A conflicting release asset must stop publishing without modifying the release."
    }
    Write-Host "Draft creation, asset upload, reuse, and conflict tests passed."
}
finally {
    Remove-Item -LiteralPath $fixtureZip -Force
    Remove-Item -LiteralPath $fixtureDir
}
