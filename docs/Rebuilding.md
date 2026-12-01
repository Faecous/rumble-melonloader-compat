# Verify or rebuild the public DLLs

## Check the pool hooks in dev.16

Install ReplayMod 1.2.4, DieHarder 2.0.17 and their dependencies in a disposable patched game. Run `dotnet build tests/PooledFetch -c Release -p:GameRoot="<game folder>"`, place `PooledFetch.dll` in that game's Mods folder and enter the Gym. Look for `PASS both pool overloads` and `PASS ReplayMod recorded one positioned ricochet` in MelonLoader's log. The witness checks both mods' Harmony registrations, the returned object's identity and pose, the VFX speed reset and the event ReplayMod added to its recording. For a headless offline player, set `RUMBLE_COMPAT_POOL_TEST_SCENE=Loader` to check the pool and VFX in the Loader scene. The recording check requires ReplayMod's initialized Gym session. [Source](../tests/PooledFetch/PoolCheck.cs)

## Check injected class names in dev.16

Build the disposable witness with `dotnet build tests/InjectedTypeNames -c Release -p:GameRoot="<patched game folder>"` and copy its DLL to the test profile's Mods folder. Start the player and check its MelonLoader log for the loaded Interop SHA-256, the full and assembly-qualified names of the component, its array, a stock Transform and a native generic list containing the component, and `PASS injected type names and component round trip`. The witness checks that the new hook was installed before reading injected names. [Runtime fingerprints](ThirdPartyChanges.md#injected-class-type-names-in-dev16)

## Linux Proton kit

Run `python3 Compatibility/Proton/package.py verify <linux-zip>` from the matching tag to verify the ZIP and each member. Build it with `python3 Compatibility/Proton/package.py build <bundled-windows-dev.16-zip> <PowerShell-7.2.24-win-fxdependent.zip>`. The packager verifies those two archives and the original Protontricks 1.15.1 wheel before unpacking. Pass `--protontricks-wheel <wheel>` for an offline build. Run `python3 tests/test_proton_launcher.py` on Linux for the native and simulated Flatpak dispatch tests. [Linux release checksums](../manifests/0.7.3-rumble108.2-dev.16-linux.1/) · [Microsoft runner](https://github.com/PowerShell/PowerShell/releases/tag/v7.2.24) · [Upstream wheel](https://pypi.org/project/protontricks/1.15.1/#files)

The Linux installer lets the Windows .NET host use its prefix temporary directory when `DOTNET_BUNDLE_EXTRACT_BASE_DIR` contains a Unix path such as `/home/user/.cache/dotnet_bundle_extract`. Run `pwsh -File tests/Test-ProtonReaderCache.ps1` with PowerShell 7 for Windows to check the installer with a Unix path, a Windows drive path, a network share and the default setting.

On Debian with GE-Proton 11-14, dev.15-linux.1 reproduced Windows error 3 with a writable Linux cache. With the same account and cache setting, dev.15-linux.2 read metadata 108, generated 183 binding files and reached the installer's **Ready** message with exit code 0.

On Steam build 26984129, the dev.13 generator installed 183 bindings and the headless Proton player sampled both mouse axes and the string key three times. It loaded RMAPI 5.5.0 and initialized UnityExplorer. All nine DLLs match the final dev.14 kit. After the game rewrote its configuration, the dev.14 ZIP restored the eight original files and removed all 418 additions. Both mod-manager links kept their targets. The installer host had returned 137 after writing its verified completion receipt. The kernel recorded zero OOM kills, and the player reused the installed files. [Generator, player and rollback results](evidence/dev14-linux-26984129.json)

The dev.12 Linux ZIP rebuilt byte for byte on Debian and Windows. On Steam build 26983328, the installer generated 183 bindings with system Protontricks 1.14.1 still installed. The RUMBLE player reused those bindings and loaded the verified Explorer and UniverseLib DLLs alongside the original linked mod-manager folders. UnityExplorer initialized, RMAPI installed its 14 Gym lookups, and MelonLoader logged zero errors. Rollback restored all eight original files, removed all 418 added files and preserved both manager links. The Linux player ran headless. Opening Explorer with F7 and playing in VR still need an interactive Linux test. [Hotpatch test evidence](evidence/dev12-linux-26983328.json)

The 14 launcher tests cover the older native reader, Flatpak arguments, missing completions and the exit-137 diagnostic. On the 3 GiB Debian guest with swap disabled, the kernel killed the generator while it was writing assemblies. Six files checked after that failure, including the original loader, config, mod-manager DLLs and user-data sentinel, retained their hashes. The same install completed with 3 GiB of swap.

### Earlier dev.11 tester

On Debian 13.8 x86-64 with GE-Proton 11-14, Steam Linux Runtime 4 and Protontricks 1.15.1, the installer generated all 183 filenames present in the Windows dev.11 binding set. Starting the actual RUMBLE player in batch mode loaded the dev.11 MelonLoader core, reused those bindings and registered RMAPI 5.4.2 and UnityExplorer 4.13.1. The log also recorded the repaired Explorer and UniverseLib SHA-256 values. The guest had no headset or OpenXR runtime. The headset, Gym and visible Explorer UI still require a Linux VR playtest.

The rollback test checked all 428 entries against the saved receipt. It recovered the nine original files, removed all 419 additions and preserved an existing user-data file. Rebuilding the kit on Windows and Debian produced byte-identical ZIPs. Run `python3 tests/test_proton_launcher.py` on Linux for the launcher regression tests, including external-library paths, Flatpak argument handling and missing completion receipts.

## Windows kits

Check out `v0.7.3-rumble108.2-dev.16` to verify the public dev.16 kit. For older releases, use their matching tags. Each tag contains the sources, patches and checksum lists for that release.

To check a generated binding set, run `dotnet run --project tests/StringSpanBindings -p:GameRoot="<RUMBLE folder>" -- "<RUMBLE folder>"` with .NET 6 installed. The test resolves the emitted member references, checks pinning across a compacting garbage collection and scans Unity modules for calls through the old span proxies.

```powershell
git clone https://github.com/Faecous/rumble-melonloader-compat.git
cd rumble-melonloader-compat
git checkout v0.7.3-rumble108.2-dev.16
.\Verify-Kit.ps1 -Zip 'C:\Downloads\RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.16-win-x64-small.zip'
```

The verifier reads the ZIP without launching its scripts. It compares the archive and every entry with the checksums in Git. It also compares the packaged launchers, patches, notices and every file in the four library source archives against the checkout. [Versioned manifests](../manifests/)

To rebuild just the four managed DLLs, use Git, PowerShell and a .NET SDK. The public binaries were built on Windows x64 with SDK `9.0.318`. This step works without an installed copy of RUMBLE.

```powershell
$out = Join-Path $env:TEMP ('rumble-managed-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
.\Compatibility\Build-RumbleLibraries.ps1 -OutputDirectory $out
Get-ChildItem "$out\profile" -Recurse -File | Get-FileHash
```

Compare the four library hashes with the corresponding `payload/` entries in the kit manifest. The build script fetches pinned upstream revisions, applies the layout, enum, native registration, injected type-name, live generic method context and UniverseLib patches and maps compiler source paths to `/_/Il2CppInterop` and `/_/UniverseLib`. Two builds in different directories on the same PC produced the same four SHA-256 values. Other SDK versions can produce different binaries. [Build script](../Compatibility/Build-RumbleLibraries.ps1) · [Compact kit contents](../manifests/0.7.3-rumble108.2-dev.16/contents-small.txt)

## Reproduce the additional dev.4 components

Use Windows x64 and .NET SDK 9.0.318. Each build script takes a new output directory. Build the four runtime libraries above before Explorer. The startup helper additionally requires the generated RUMBLE bindings from the supported game build. These build tools are for maintainers. Players need only the runtime prerequisites in the installation guide.

```powershell
.\Compatibility\Build-SteamGenerator.ps1 -OutputDirectory "$out-steam"
.\Compatibility\Build-BindingGenerator.ps1 -OutputDirectory "$out-bindings"
.\Compatibility\Build-RumbleExplorer.ps1 -OutputDirectory "$out-explorer" -UniverseLib "$out\profile\UserLibs\UniverseLib.ML.IL2CPP.Interop.dll"
dotnet build .\Compatibility\StartupCompatibility\RumbleStartupCompatibility.csproj -c Release "-p:GameRoot=D:\SteamLibrary\steamapps\common\RUMBLE"
```

The Steam build produces both `MelonLoader.dll` and `Il2CppAssemblyGenerator.dll`. The Explorer build merges its C# console using the pinned ILRepack package. Compare the output hashes with the corresponding `payload/` entries in the matching kit manifest. [Complete change record](ThirdPartyChanges.md)

## Verify the UiF 0.10.3 repair

The player installer reconstructs the repaired DLL from the installed official DLL. To reproduce the same bytes from source, use the pinned .NET SDK, Git, the original UiF DLL and a RUMBLE installation with generated bindings. The build reads the public source at revision `630a0c20`, applies the custom-entry, screen-input and numeric-field changes and reuses the original Unity asset bundle. It writes the result to the new output directory. [Source patch](../Compatibility/UiFramework/uif-0.10.3-custom-entries.patch) Â· [Build script](../Compatibility/UiFramework/Build-RumbleUiFramework.ps1)

```powershell
.\Compatibility\UiFramework\Build-RumbleUiFramework.ps1 -OutputDirectory "$out-uif" -GameRoot $game -StockUiFramework $originalUiFrameworkDll
Get-FileHash -LiteralPath "$out-uif\UIFramework.dll"
```

The source build and the installer both produce SHA-256 `2D2611EC3B8736E70C21666E481A32DA423E814313FD697A1820E42015E977CE`. The included Python script can reproduce the JSON byte ranges from the original and rebuilt DLLs. [Delta generator](../Compatibility/UiFramework/make-delta.py)

The RumbleModUI 2.1.2 overlay follows the same stock-input verification. Its maintainer build uses the public DLL and generated Unity references. [Overlay source, expected hashes and rebuild command](../Compatibility/ModUI/README.md)

## Verify Explorer on dev.11 and later

Install an older UnityExplorer and UniverseLib, then run the installer. Check the active DLLs in the normal mod and library folders. Restore the older copies with the game closed and launch again. MelonLoader should log the originals' backup location and the two verified paths. Open **Object Explorer → Scene Explorer**, select **DontDestroyOnLoad** and inspect a player in the Gym. The log check below also detects multiple Explorer registrations or an unexpected DLL hash.

```powershell
.\tests\Test-ExplorerSelection.ps1 -GameRoot 'D:\SteamLibrary\steamapps\common\RUMBLE'
```

With Explorer removed from the enabled mod folders, no Explorer should register. With stale copies installed and the trusted repair library unavailable, the loader should name the library, disable Explorer for the session and continue loading healthy mods. [Test results](evidence/dev11-explorer-26953873.json) · [Live scene dropdown](evidence/dev11-ddol-26953873.png)

## Verify the dev.10 installer

Run `tests/Test-BindingCache.ps1` and `tests/Test-Rollback.ps1` with Windows PowerShell 5.1 or PowerShell 7. They cover short temporary filenames, restoring compact and older mirrored backups, digest checks and migration.

The test game folder had the same path length as the default Steam installation (52 characters). With the legacy Windows path limit enabled, dev.9 failed while creating the 262-character temporary path for `AYellowpaper.SerializedCollections.dll`. Dev.10 retried the same installation and saved the DLL at its 221-character mirrored backup path. A second test added 32 characters to the game path and used two short backup filenames. Both kits generated 183 binding files. Restoring each installation returned all 176 pre-existing files to their original SHA-256 values and removed the added game files.

## Verify the dev.9 Inspector bindings

To check dev.9's generated physics and audio bindings on Steam build `26953873`, run `./tests/Test-InspectorBindings.ps1 -GameRoot <game-folder>`. The check reads the generated DLLs and the corresponding Unity reference assembly. [Original crashes and repairs](evidence/dev9-inspector-26953873.json) Â· [Packaged installers, Steam Play and Gym Inspector checks](evidence/dev9-installed-26953873.json)

## Verify mod loading in dev.8

The original StaticLIVCamera 3.0.2 and Arenas 1.0.0 packages exercise missing assemblies during native component discovery. The fixtures exercise constructors, plugins, required and optional dependencies, native registration, initialization and a later game frame. An independent mod records its loaded core hash and first frame. [Per-launch results](evidence/mod-load-isolation-26953873.json)

On Windows, build the fixtures with `py -3 tests/ModLoadIsolation/build_fixtures.py <game-folder> <empty-output-folder>`. Copy the contents of the generated `payload` folder into a disposable game copy and launch it. Run `py -3 tests/ModLoadIsolation/check_log.py lifecycle <log-file>` against its `MelonLoader/Latest.log`. The player kit contains the runtime repairs and test results. Fixture DLLs stay in the test workspace.

For the recovery test, use `BadConstructor`, `BadInit`, `BadLate`, `BadUpdate`, `IsolationWitness`, `OptionalConsumer` and `RequiredConsumer` from the fixture Mods folder, plus `BadPlugin` from Plugins. Put the built `FixtureMissingFeature.dll` in `UserLibs`, relaunch and run the log check with `recovered` in place of `lifecycle`.

## Check optional dependencies

Build the disposable mods with `tests/ModLoadIsolation/build_fixtures.py`. In a test game, install the resulting `IsolationWitness`, `ConflictingMod`, `ConflictProvider`, `OptionalConflictConsumer`, `RequiredConflictConsumer`, `CycleFirst` and `CycleSecond` mod DLLs. Start the game and run `python tests/ModLoadIsolation/check_log.py optional-conflict PATH_TO_LATEST_LOG`. The check requires a game frame, a surviving optional consumer, an excluded required consumer and the required ordering of the two cycle members.

For RMAPI 5.5.0, add `--rmapi PATH_TO_RUMBLEMODDINGAPI_DLL` when building the fixtures. Install `OptionalRpcTypes` and `IsolationWitness` beside that API and leave `FixtureMissingFeature.dll` in the build directory. After a game frame, run the log check with `optional-rpc`. It requires RMAPI to discover a valid RPC in a mod that also contains a type with a missing optional base class.
