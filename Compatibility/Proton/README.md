# RUMBLE patch for Linux and Proton

Close RUMBLE, extract this ZIP and run the following from the extracted folder.

```bash
bash "Install RUMBLE Patch.sh"
```

When it says **Ready**, press **Play** in Steam. The installer selects RUMBLE's own Proton prefix (app 890550) and sets its `version.dll` load order for this game. Your usual mod manager, mod folders and Steam launch options stay in place.

You need Steam on an x86-64 Linux PC, Protontricks, and the official **Windows x64 MelonLoader 0.7.3** in the RUMBLE game folder. Run RUMBLE once through Proton before patching to create its prefix. Setup downloads three checksum-verified dependencies and installs the Windows .NET 6 runtime through Protontricks if it is missing. PowerShell comes in the ZIP. [MelonLoader 0.7.3](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) · [Protontricks](https://github.com/Matoking/protontricks)

For Flatpak Protontricks with a separate Steam library, add `--steam-library "/path/to/SteamLibrary"` if the game is inaccessible. This grants access for the installer run. If you already have a Steam launch option explicitly forcing Wine's built-in `version.dll`, remove that conflicting override so the RUMBLE-specific setting can take effect.

## Rollback

Close RUMBLE. Find the dated folder printed by the installer under **RUMBLE/backups for rollback**, then run the command with that folder's name.

```bash
bash "Install RUMBLE Patch.sh" --restore steam06-YYYYMMDD-HHMMSS-XXXXXXXX
```

Restore checks the saved files and returns the game's Wine override to its recorded value if the installer changed it. Steam, Protontricks and shared runtime prerequisites are managed separately.

The patched DLLs and generator are from Windows dev.11. The ZIP lists their sources in `SOURCES.md` and includes Microsoft's unmodified PowerShell 7.2.24 framework-dependent Windows runner and its license. In the game, `MelonLoader/Latest.log` records binding generation or reuse and the selected Explorer DLLs. [PowerShell release and checksums](https://github.com/PowerShell/PowerShell/releases/tag/v7.2.24)
