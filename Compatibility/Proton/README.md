# RUMBLE patch for Linux and Proton

Dev.18.1 removes the patcher’s XR input check from LoaderSkipper. To upgrade, close the game, extract the new kit into a fresh folder, run its installer once and relaunch. LoaderSkipper controls when it requests the Gym, including when the headset is disconnected. When a local hand has missing input bindings, the patcher skips its hand-presence read for that call.

This patcher supports the full version of RUMBLE only. When both editions are installed, it selects the full game's Proton prefix. If you specify an external Steam library, choose the one containing the full game.

Close RUMBLE, extract this ZIP and run the following from the extracted folder.

```bash
bash "Install RUMBLE Patch.sh"
```

When it says **Ready**, press **Play** in Steam. The installer selects RUMBLE's own Proton prefix (app 890550) and sets its `version.dll` load order for this game. Your usual mod manager, mod folders and Steam launch options stay in place.

You need Steam on an x86-64 Linux PC, Protontricks, and the official **Windows x64 MelonLoader 0.7.3** in the RUMBLE game folder. Run RUMBLE once through Proton before patching to create its prefix. Setup downloads checksum-verified dependencies, including reference archives for Unity 6000.6.6 and 6000.6.11, and installs the Windows .NET 6 runtime through Protontricks if it is missing. PowerShell comes in the ZIP. [MelonLoader 0.7.3](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) · [Protontricks](https://github.com/Matoking/protontricks)

For Flatpak Protontricks with a separate Steam library, add `--steam-library "/path/to/SteamLibrary"` if the game is inaccessible. This grants access for the installer run. If you already have a Steam launch option explicitly forcing Wine's built-in `version.dll`, remove that conflicting override so the RUMBLE-specific setting can take effect.

If your Protontricks looks for a missing `appinfo.vdf` and Steam uses the newer `appcache/appinfo/` directory, setup retries with the upstream Protontricks 1.15.1 included in the ZIP. It uses your existing dependencies and Steam client for this run. You can keep your distro's installed version. If discovery still fails, set `PROTON_VERSION` to the exact Proton name used by RUMBLE in Steam and rerun the installer. [Upstream release notes](https://github.com/Matoking/protontricks/blob/1.15.1/CHANGELOG.md#1151---2026-11-21)

If the reported client has no app cache, open Steam and launch RUMBLE once through Proton, then close RUMBLE. If you use a different Steam client folder, select it with `STEAM_DIR="/path/to/Steam" bash "Install RUMBLE Patch.sh"`. This path contains Steam's `appcache` and `steamapps` folders.

## Rollback

Close RUMBLE. Find the dated folder printed by the installer under **RUMBLE/backups for rollback**, then run the command with that folder's name.

```bash
bash "Install RUMBLE Patch.sh" --restore steam06-YYYYMMDD-HHMMSS-XXXXXXXX
```

Restore checks the saved files and returns the game's Wine override to its recorded value if the installer changed it. Steam, Protontricks and shared runtime prerequisites are managed separately.

The loader DLLs and generator come from Windows dev.18.1 and support Unity 6000.6.6f1 and 6000.6.11f1 on Steam. The ZIP lists their sources in `SOURCES.md`. It also includes Microsoft's PowerShell 7.2.24 Windows runner and the unmodified Python files and license from the upstream Protontricks 1.15.1 wheel. In the game, `MelonLoader/Latest.log` records binding generation or reuse and the selected Explorer DLLs. [PowerShell release](https://github.com/PowerShell/PowerShell/releases/tag/v7.2.24) · [Protontricks source](https://github.com/Matoking/protontricks/tree/1.15.1) · [Upstream Python distribution](https://pypi.org/project/protontricks/1.15.1/#files)
