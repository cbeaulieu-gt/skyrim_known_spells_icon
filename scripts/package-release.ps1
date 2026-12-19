<#
.SYNOPSIS
    Build and verify a FOMOD from the exact checked-out release tag.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Tag
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot "common.ps1")

$repoRoot = Split-Path -Parent $PSScriptRoot
$version = ConvertFrom-ReleaseTag -Tag $Tag
$commit = Get-TaggedCommit -RepoRoot $repoRoot -Tag $Tag
$head = git -C $repoRoot rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $head -ne $commit) {
    throw "The checkout must point to the exact commit tagged '$Tag'."
}
$changes = @(git -C $repoRoot status --porcelain --untracked-files=all)
if ($LASTEXITCODE -ne 0 -or $changes.Count -ne 0) {
    throw "The tagged checkout must be clean before packaging a release."
}

if (-not $env:VCPKG_ROOT -and $env:VCPKG_INSTALLATION_ROOT) {
    $env:VCPKG_ROOT = $env:VCPKG_INSTALLATION_ROOT
}

& (Join-Path $PSScriptRoot "package.ps1") -ReleaseTag $Tag
$archive = "dist/inventory_injector_known_spells_skse-$version.zip"
$zipPath = Join-Path $repoRoot $archive
& (Join-Path $PSScriptRoot "test-package.ps1") -ZipPath $zipPath -ExpectedVersion $version
$hash = (Get-FileHash -LiteralPath $zipPath).Hash.ToLowerInvariant()

if ($env:GITHUB_OUTPUT) {
    @("tag=$Tag", "version=$version", "commit=$commit", "archive=$archive", "sha256=$hash") |
        Out-File -FilePath $env:GITHUB_OUTPUT -Encoding utf8 -Append
}
