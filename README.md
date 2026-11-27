# RUMBLE 0.6 MelonLoader patch

**Linux with Steam Proton** has a one-time installer on this branch. Extract the ZIP, close RUMBLE and run `bash "Install RUMBLE Patch.sh"`, then use Play in Steam. [Download the Linux installer ZIP](https://github.com/Faecous/rumble-melonloader-compat/releases/download/v0.7.3-rumble108.2-dev.12-linux.2/RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.12-linux.2-proton-x64.zip) · [Linux setup and rollback](Compatibility/Proton/README.md)

**Install once, then press Play in Steam.** On Windows x64, install MelonLoader 0.7.3 and the .NET 6 x64 runtime, close RUMBLE, extract the ZIP and double-click **Install RUMBLE Patch.cmd**. After it says **Installed**, close the window. Steam uses the game's regular mods, settings and logs. Rollback files are in **backups for rollback** inside RUMBLE. [Download the Windows installer ZIP](https://github.com/Faecous/rumble-melonloader-compat/releases/download/v0.7.3-rumble108.2-dev.12/RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.12-win-x64.zip) Â· [Installation and rollback](docs/Installation.md)

The installer reads RUMBLE's own files and builds its C# bindings. On later launches the installed loader checks the game DLL, metadata and generated files. Compatible updates and missing bindings trigger a rebuild. This version targets Unity `6000.6.6f1` and IL2CPP metadata `108`.

Dev.12 supports RUMBLE 0.6.1. It restores the 14 RMAPI Gym lookups on the hotpatch, repairs incomplete generator settings on reinstall, and lets an enabled UnityExplorer load its verified pair when a mod manager links an older copy. [Loader changes](docs/ThirdPartyChanges.md#changes-in-dev12) · [0.6.1 Windows checks](docs/evidence/dev12-hotfix-26983328.json) · [DontDestroyOnLoad in the Gym](docs/evidence/dev12-ddol-26983328.png)

When a mod fails to load, the console and `MelonLoader/Latest.log` name the component and the missing DLL or other cause. Compatible mods continue running. In the dev.8 Steam test, UnityExplorer initialized with the original StaticLIVCamera and Arenas packages installed together. [Steam test and exact messages](docs/evidence/dev8-steam-26953873.json) Â· [Mod loading changes](docs/ThirdPartyChanges.md#changes-in-dev8)

The patch repairs supported UnityExplorer, UiF and RumbleModUI installations. It also applies in-memory fixes to the official RMAPI, LoaderSkipper, GrassEnabler and MoveRestrictor releases. The maintainer notes give the method, source change and acceptance test for each workaround. [Mod author changelog](docs/UpstreamHandoffs.md) Â· [Steam and Explorer tests](docs/SteamPlay.md) Â· [Loader and library changes](docs/ThirdPartyChanges.md)

On dev.7, Steam regenerated all 183 binding files after one was removed and reused them on the next launch. The generator also restores the Unity style constructor used by TextDisplayMod. Tests covered 259 Thunderstore packages at startup and 101 UiF tabs. [Dev.7 Steam results](docs/evidence/dev7-steam-26953873.json) Â· [Startup results by mod](docs/ModCompatibility.md) Â· [UiF menu tests](docs/MenuCompatibility.md)

To verify a kit, check out the matching release tag and run `./Verify-Kit.ps1 <downloaded-zip>`. [Checksums](manifests/) Â· [Source patches](Compatibility/patches/) Â· [Rebuild the DLLs](docs/Rebuilding.md)
