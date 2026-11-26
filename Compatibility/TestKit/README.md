# RUMBLE 0.6 · MelonLoader metadata-108 test kit

**Windows x64 · Steam build 26953873 · Unity 6000.6.6f1 · kit 0.7.3-rumble108.2-dev.1**

This unofficial kit runs the patched runtime and UniverseLib DLLs from the RUMBLE Gym test on top of official MelonLoader 0.7.3. It prepares a separate profile and starts it through Steam. You can use it to check the loader alone, or test your own mods.

## Start the test

1. Install **MelonLoader 0.7.3 x64** in Steam RUMBLE and the **.NET 6 x64 runtime**. For the same diagnostic test, have your own `RumbleProbe.dll` and the RUMBLE version of `UnityExplorer.ML.IL2CPP.CoreCLR.dll` in the game's `Mods` folder before first setup. [Official MelonLoader 0.7.3](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) · [.NET 6 runtime](https://dotnet.microsoft.com/en-us/download/dotnet/6.0) · [RUMBLE UnityExplorer](https://github.com/blankochan/UnityExplorer-Rumble/releases)
2. Close RUMBLE. If Windows shows **Unblock** in the downloaded ZIP's Properties, select it before choosing **Extract All**. Double-click **Start RUMBLE Test.cmd** in the extracted folder.
3. Allow a few minutes on the first run. The launcher finds your Steam game, checks the exact game build, downloads the public generator, its Windows dependency and Unity references, and generates 183 binding files from your installed game. It prints the test profile path and launches RUMBLE. Subsequent runs reuse the profile. Setup uses Windows PowerShell and the .NET runtime. Git and a .NET SDK are only needed for a source rebuild.
4. Complete normal calibration and enter the **Gym**. For another mod, put its DLL and dependencies in the printed profile's `Mods` and `UserLibs` folders and launch again with the same button. The kit copies existing Probe and Explorer DLLs on first setup and supplies the patched UniverseLib itself.

**To return to your usual game**, close the test and launch RUMBLE normally from Steam. The custom base directory is passed for one launch. Your normal loader installation and mod preferences stay in place. The two profiles share RUMBLE's own game saves and settings.

The profile is under `%LOCALAPPDATA%\RumbleModding\TestProfiles`. To print its exact path without launching, or select a nonstandard Steam install, run the following from the extracted kit.

```powershell
& '.\Start RUMBLE Test.cmd' -PrepareOnly -GameRoot 'D:\SteamLibrary\steamapps\common\RUMBLE'
```

## What to check

Look in the printed profile's `MelonLoader\Latest.log` for `MelonLoader v0.7.3`, the profile path on `Core::BasePath`, and, if installed, `UnityExplorer 4.13.1 (IL2CPP) initialized.` With Probe installed on the default port, run this read-only check after entering spawn.

```powershell
(Invoke-RestMethod 'http://127.0.0.1:8777/status').result.scenes
(Invoke-RestMethod 'http://127.0.0.1:8777/find?name=MatchConsole').result
```

On the original test PC, Probe 0.1.0 reported `Gym` and found the active `MatchConsole` with 13 children. Explorer's former per-frame update error stopped. To report a different result, send the game build, the last scene reached, the installed mod versions and the first relevant exception with its stack. For a setup failure, the terminal gives the build log directory.

**Known limitation.** This profile disables Il2CppInterop's optional `EnumInjector` because its field-default-value hook crashed this game build. Existing native enum values work. Mods that add values to a game enum or register a new native enum will get `NotSupportedException`. Gameplay and multiplayer compatibility depend on the individual mod. [Maintainer change log](docs/ThirdPartyChanges.md)

The two ZIPs carry identical modified DLLs, plugin, source and patches. The smaller ZIP downloads the pinned Cpp2IL reader on first setup. The larger ZIP includes that reader and stays usable after the upstream CI artifact expires. Both download the generator and Unity references on first setup. [Source and credits](SOURCES.md)
