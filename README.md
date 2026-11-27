# RUMBLE 0.6 MelonLoader patch

Unofficial Windows x64 patch for Steam RUMBLE on Unity `6000.6.6f1`, IL2CPP metadata `108` and MelonLoader `0.7.3`. Tested on build `26953873`.

- Reads metadata 108 with Cpp2IL `development.1743`. First setup uses Il2CppInterop `1.5.3`. On a compatible update, MelonLoader regenerates the bindings on launch. [Clean and previous-cache tests](docs/AutomaticBindings.md)
- Updates Il2CppInterop for Unity `6000.6.6f1` and sets `Il2CppInterop.DisableEnumInjection=true` to skip the enum hook that crashed at startup.
- For UnityExplorer, installs a UniverseLib fix that reads scene roots through Unity's public API.

**Try it.** Install stock MelonLoader 0.7.3 x64 and the .NET 6 x64 runtime. Extract either [test ZIP](https://github.com/Faecous/rumble-melonloader-compat/releases), close RUMBLE and double-click **Start RUMBLE Test.cmd**. It keeps test mods, settings and logs in a separate folder. [Profile and platform details](docs/Installation.md)

**Verify it.** Check out the release tag and run `./Verify-Kit.ps1 <downloaded-zip>` in PowerShell. [Checksums](manifests/) · [Three patches](Compatibility/patches/) · [Patched source](source/) · [Rebuild the DLLs](docs/Rebuilding.md) · [Change log](docs/ThirdPartyChanges.md) · [Which mods use native enum injection?](docs/NativeEnumImpact.md)
