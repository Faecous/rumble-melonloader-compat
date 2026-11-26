# RUMBLE 0.6 MelonLoader patch

Unofficial Windows x64 test kit for Steam RUMBLE build `26953873` and MelonLoader `0.7.3`.

- Reads IL2CPP metadata 108 with Cpp2IL `development.1743` and regenerates the game's C# bindings with Il2CppInterop `1.5.3`.
- Updates Il2CppInterop for Unity `6000.6.6f1` and sets `Il2CppInterop.DisableEnumInjection=true` to skip the enum hook that crashed at startup.
- Fixes UniverseLib's scene-root lookup. The original RumbleProbe and UnityExplorer DLLs reached the Gym.

**Try it.** Install stock MelonLoader 0.7.3 x64 and the .NET 6 x64 runtime. Extract either [test ZIP](https://github.com/Faecous/rumble-melonloader-compat/releases), close RUMBLE and double-click **Start RUMBLE Test.cmd**. It keeps test mods, settings and logs in a separate folder. [Profile and platform details](docs/Installation.md)

**Verify it.** Check out the release tag and run `./Verify-Kit.ps1 <downloaded-zip>` in PowerShell. It checks the ZIP, every entry and both bundled source trees. [Checksums](manifests/) · [Patches](Compatibility/patches/) · [Patched source](source/) · [Upstream credits and test results](docs/ThirdPartyChanges.md)
