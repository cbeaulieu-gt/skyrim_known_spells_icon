# Description

This project is an SKSE plugin for Skyrim that marks spell tomes as known or unknown by integrating with Dynamic Inventory Icon Injector (DIII), then applies the icon state in game through an SKSE plugin DLL.

## Requirements

- Skyrim Special Edition 1.5.97, Anniversary Edition 1.6.x, or Skyrim 1.7.104+
- SKSE matching your game version
- Address Library for SKSE Plugins (the version matching your runtime; 1.7.104 uses the new format)
- Dynamic Inventory Icon Injector (DIII), installed separately (not bundled):
  - Original (JerryYOJ) for SE 1.5.97 / AE 1.6.x: https://github.com/JerryYOJ/Dynamic-Inventory-Icon-Injector-SKSE
  - Anpimi fork for 1.7.104+: https://github.com/Anpimi/Dynamic-Inventory-Icon-Injector-SKSE
- Visual Studio 2022 with Desktop development with C++
- CMake 3.25+ and Ninja
- Git and Git LFS (run `git lfs pull` to fetch the binary icon asset)
- vcpkg (set VCPKG_ROOT)

## Variants

Two builds of the plugin are produced, differing only in dependency set (same DLL name, same source):

| Variant | Presets | Targets | CommonLibSSE-NG |
| ------- | ------- | ------- | --------------- |
| Original | `vs2022-release` / `build-release` (and `-debug`) | SE 1.5.97, AE 1.6.x with original DIII | colorglass registry (root `vcpkg.json`) |
| Anpimi | `vs2022-release-anpimi` / `build-release-anpimi` (and `-debug-anpimi`) | 1.7.104+ with the Anpimi DIII fork | 16.13.0 via overlay port (`vcpkg/anpimi/`) |

Both are built against `x64-windows-static-md`, so vcpkg libraries are statically linked and the MSVC release runtime is linked dynamically. The plugin and DIII exchange `Json::Value`, so the Anpimi variant pins the same vcpkg baseline as the fork for a matching jsoncpp.

## How to Build

1. Ensure `VCPKG_ROOT` is set. Dependencies are resolved automatically when you run the configure step (CMake + vcpkg manifest mode). The first configure compiles CommonLibSSE-NG and is slow. The presets keep vcpkg's temporary build directories under `.tmp/` to shorten Windows compiler paths.

2. Configure and build one variant:

```powershell
./scripts/configure.ps1 -Preset vs2022-release
./scripts/build.ps1 -Preset build-release

./scripts/configure.ps1 -Preset vs2022-release-anpimi
./scripts/build.ps1 -Preset build-release-anpimi
```

3. Debug presets (`vs2022-debug`/`build-debug`, `vs2022-debug-anpimi`/`build-debug-anpimi`) are for local testing only.

## Packaging

One command builds both release variants, verifies their imports, and creates the FOMOD zip:

```powershell
./scripts/package.ps1
```

Output:

- `dist/original/SKSE/Plugins/inventory_injector_known_spells_skse.dll`
- `dist/anpimi/SKSE/Plugins/inventory_injector_known_spells_skse.dll`
- `dist/inventory_injector_known_spells_skse-<version>.zip` (FOMOD)

Options: `-SkipBuild` packages existing builds; `-CopyZip` also copies the zip to `DEPLOY_ZIP_TARGET_DIRS` from `.env`.

Pass `-ReleaseTag 1.2.1` (or `v1.2.1`) to build a local installer with that version. The tag version is embedded in both DLLs and the generated FOMOD metadata and ZIP filename. A `-SkipBuild` package requires both existing DLLs to contain the requested version.

Packaging disables automatic deployment to a live Skyrim directory while building both variants. Verify the generated archive and staged DLLs with:

```powershell
./scripts/test-package.ps1 -ZipPath dist/inventory_injector_known_spells_skse-0.2.0.zip
```

For an installer built with `-ReleaseTag 1.2.1`, verify the matching archive:

```powershell
./scripts/test-package.ps1 -ZipPath dist/inventory_injector_known_spells_skse-1.2.1.zip -ExpectedVersion 1.2.1
```

## Release packaging (GitHub Actions)

Once the release workflow is on `main`, create and push a new three-component tag from the commit to release:

```bash
git switch main
git pull --ff-only origin main
git tag 1.2.1
git push origin 1.2.1
```

The **Package release** workflow builds both DLLs from the exact tagged commit on Windows, runs the installer verification, and uploads `inventory_injector_known_spells_skse-1.2.1.zip` as a workflow artifact. It also attaches the ZIP to the matching GitHub release (creating a draft when no release exists). Existing release assets are protected against overwrites.

If the attach job fails, choose **Re-run failed jobs** on that workflow run to reuse the original verified build artifact. If an identical installer is already attached, the release step reuses it.

To build again for an existing tag that contains the release tooling, use **Actions → Package release → Run workflow**. Rebuilding can change the DLL bytes and therefore the ZIP checksum. If the release already contains an asset with a different checksum, the attachment job fails safely. Review the existing release before replacing any asset.

Download the ZIP from the GitHub release, install it in MO2 or Vortex to test it, and publish the draft release and upload that same ZIP to Nexus manually. Use the release tag as the Nexus file version.

## Installing (FOMOD)

Install the zip with Mod Organizer 2 or Vortex. The installer asks which DIII you use (Original for SE 1.5.97 / AE 1.6.x, Anpimi fork for 1.7.104+) and installs the matching DLL plus the shared DIII config and icon. DIII itself must be installed separately.

## Runtime Compatibility

- Plugin metadata uses SKSE Address Library version independence.
- Do not distribute Debug builds. Debug artifacts depend on debug runtime DLLs that are not present on player systems.

## Deployment Notes

- `scripts/deploy.ps1` defaults to a release preset and rejects debug artifacts unless `-AllowDebug` is explicitly provided.
- Deploy and package both validate imported DLLs and block builds that depend on debug runtimes or dynamic fmt/spdlog/jsoncpp DLLs.

## License

GPL-3.0 (see `LICENSE`). The Anpimi variant statically links CommonLibSSE-NG, which is GPL-3.0-or-later.
