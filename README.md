# RUMBLE 0.6 MelonLoader patch

**Install once, then press Play in Steam.** On Windows x64, install MelonLoader 0.7.3 and the .NET 6 x64 runtime, close RUMBLE, extract the ZIP and double-click **Install RUMBLE Patch.cmd**. After it says **Installed**, close the window. Steam uses the game's regular mods, settings and logs. Rollback files are in **backups for rollback** inside RUMBLE. [Download the Windows installer ZIP](https://github.com/Faecous/rumble-melonloader-compat/releases/download/v0.7.3-rumble108.2-dev.4/RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.4-win-x64.zip) · [Installation and rollback](docs/Installation.md)

The installer reads RUMBLE's own files and builds its C# bindings. On later launches the installed loader checks the game DLL, metadata and generated files. Compatible updates and missing bindings trigger a rebuild. This version targets Unity `6000.6.6f1` and IL2CPP metadata `108`.

If you already use the upstream RUMBLE UnityExplorer 4.13.1, the installer backs it up and applies the persistent-scene fix. Custom Explorer builds are kept. [Steam and Explorer test results](docs/SteamPlay.md) · [Third-party changes](docs/ThirdPartyChanges.md)

To verify a kit, check out the matching release tag and run `./Verify-Kit.ps1 <downloaded-zip>`. [Checksums](manifests/) · [Source patches](Compatibility/patches/) · [Rebuild the DLLs](docs/Rebuilding.md)
