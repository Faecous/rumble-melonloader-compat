# Source, credits and build inputs

The four patched DLLs in `payload/` are the binaries tested in the Gym. `SHA256SUMS.txt` identifies the contents of the kit. The [maintainer change log](docs/ThirdPartyChanges.md) records original and tested binaries, the symptoms each change addressed, and remaining limitations.

| Component | Provenance |
| --- | --- |
| MelonLoader core and bootstrap | The recipient's official Windows x64 0.7.3 installation. The custom profile overrides the managed runtime and sets the native enum extension opt-out. [LavaGang release](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) |
| Il2CppInterop.Common, Runtime and HarmonySupport | Upstream `81a6f78c8b653e0da4a3420ac4cd00819e8b6292`, with itsRevela's 6000.6 layout patch at `9693fee5b8c58880b312c48882c21469580a3ea2` and our follow-up opt-out. The source archive contains the patched sources, project files and build metadata. Both patches are also under `Compatibility/patches/`. [Il2CppInterop](https://github.com/BepInEx/Il2CppInterop/tree/81a6f78c8b653e0da4a3420ac4cd00819e8b6292) · [itsRevela's patch](https://github.com/itsRevela/Moon-Sweeper-Mahjong/blob/9693fee5b8c58880b312c48882c21469580a3ea2/patches/il2cppinterop-unity-6000.6.patch) |
| UniverseLib.ML.IL2CPP.Interop | The RUMBLE fork at `9c422939d5863c3b52113dc917c6dc15b63fde40`, with the local change to use public Unity scene-root APIs on 6000.6. Its patched sources, projects and embedded UI resources are in the UniverseLib source archive. [UniverseLib fork](https://github.com/blankochan/UniverseLib-Rumble/tree/9c422939d5863c3b52113dc917c6dc15b63fde40) |
| Cpp2IL and StrippedCodeRegSupport | Original reader archive from run 1743 at `b5ad444b82267cb1e4b88b8b373c008105bdea52` and matching author's NuGet package `2022.1.0-development.1743`. Both editions bundle the plugin. The small edition retrieves the reader from the pinned CI artifact. The larger edition bundles the identical upstream archive. [Reader source](https://github.com/SamboyCoding/Cpp2IL/tree/b5ad444b82267cb1e4b88b8b373c008105bdea52) · [Official CI run](https://github.com/SamboyCoding/Cpp2IL/actions/runs/34694167702) · [Plugin feed](https://nuget.samboy.dev/v3/index.json) |
| Binding generator and reference assemblies | First setup downloads the official Il2CppInterop.CLI 1.5.3 NuGet package, TerraFX.Interop.Windows 10.0.22621.2 and the MelonLoader Unity 6000.6.6 reference archive. The included script pins their SHA-256 values and runs the published generator through the .NET 6 host. [Il2CppInterop.CLI](https://www.nuget.org/packages/Il2CppInterop.CLI/1.5.3) · [TerraFX](https://www.nuget.org/packages/TerraFX.Interop.Windows/10.0.22621.2) · [Unity references](https://github.com/LavaGang/MelonLoader.UnityDependencies/releases/tag/6000.6.6) |

The upstream notices and license texts are under `licenses/`. The project containing itsRevela's patch also includes its own license. Packaging and local fixes are dated 2026-11-26.

## Rebuilding the modified libraries

From the extracted kit, the following command retrieves the pinned upstream trees including their build-time reference libraries, applies the patches and builds the sources. Install Git, a .NET SDK and the diagnostic mods listed in the main README for this developer path. Use a new output directory and an initialized stock MelonLoader 0.7.3 installation. The source archives under `source/` allow inspection of the actual modified code without a checkout. Use the upstream repositories for their external binary references.

```powershell
$out = Join-Path $env:TEMP ('RumbleSourceBuild-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
.\Compatibility\New-Rumble06Profile.ps1 -GameRoot 'D:\SteamLibrary\steamapps\common\RUMBLE' -OutputDirectory $out
```

For an individual build, use `dotnet build Il2CppInterop.HarmonySupport/Il2CppInterop.HarmonySupport.csproj -c Release -p:VersionPrefix=1.5.3 -p:VersionSuffix=rumble108.2` in the patched Interop tree, or `dotnet build src/UniverseLib.csproj -c Release_IL2CPP_Interop_ML` in the patched UniverseLib tree. A different build directory can change whole-file hashes.
