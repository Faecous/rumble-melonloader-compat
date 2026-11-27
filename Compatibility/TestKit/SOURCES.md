# Source, credits and build inputs

The rebuilt DLLs use anonymous compiler source paths. Dev.9 updates Il2CppInterop.Generator, UniverseLib and UnityExplorer for physics inspection, audio inspection and material previews. Supercopia's earlier UECrashFix identified the Rigidbody flag test and the internal AudioSource getter. `SHA256SUMS.txt` identifies the exact contents of this kit. [Maintainer changelog](docs/ThirdPartyChanges.md#changes-in-dev9)

| Component | Provenance |
| --- | --- |
| MelonLoader core and bootstrap | Starts from the official Windows x64 0.7.3 installation. Rebuilds the managed core and generator from revision 982ed9981ac5b0619648a2e79bcc02fd8861db33 for early cache checks, transactional updates and isolation of incompatible mod components. The Windows bootstrap comes from the official installer. [LavaGang release](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) |
| Il2CppInterop.Common, Runtime and HarmonySupport | Upstream `81a6f78c8b653e0da4a3420ac4cd00819e8b6292`, with itsRevela's 6000.6 layout patch at `9693fee5b8c58880b312c48882c21469580a3ea2` and our enum opt-out and managed signature validation. The source archive contains the patched sources, project files and build metadata. The patches are also under `Compatibility/patches/`. [Il2CppInterop](https://github.com/BepInEx/Il2CppInterop/tree/81a6f78c8b653e0da4a3420ac4cd00819e8b6292) · [itsRevela's patch](https://github.com/itsRevela/Moon-Sweeper-Mahjong/blob/9693fee5b8c58880b312c48882c21469580a3ea2/patches/il2cppinterop-unity-6000.6.patch) |
| UniverseLib.ML.IL2CPP.Interop | The RUMBLE fork at `9c422939d5863c3b52113dc917c6dc15b63fde40`, with the local change to use public Unity scene-root APIs on 6000.6. Its patched sources, projects and embedded UI resources are in the UniverseLib source archive. [UniverseLib fork](https://github.com/blankochan/UniverseLib-Rumble/tree/9c422939d5863c3b52113dc917c6dc15b63fde40) |
| Cpp2IL and StrippedCodeRegSupport | Original reader archive from run 1743 at `b5ad444b82267cb1e4b88b8b373c008105bdea52` and matching author's NuGet package `2022.1.0-development.1743`. Both editions bundle the plugin. The small edition retrieves the reader from the pinned CI artifact. The larger edition bundles the identical upstream archive. [Reader source](https://github.com/SamboyCoding/Cpp2IL/tree/b5ad444b82267cb1e4b88b8b373c008105bdea52) · [Official CI run](https://github.com/SamboyCoding/Cpp2IL/actions/runs/34694167702) · [Plugin feed](https://nuget.samboy.dev/v3/index.json) |
| Binding generator and reference assemblies | First setup downloads the official Il2CppInterop.CLI 1.5.3 NuGet package, TerraFX.Interop.Windows 10.0.22621.2 and the MelonLoader Unity 6000.6.6 reference archive. The included script pins their SHA-256 values and runs the patched 1.5.3 generator through the .NET 6 host. The Steam loader uses the same wrapper generator DLL. [Il2CppInterop.CLI](https://www.nuget.org/packages/Il2CppInterop.CLI/1.5.3) · [TerraFX](https://www.nuget.org/packages/TerraFX.Interop.Windows/10.0.22621.2) · [Unity references](https://github.com/LavaGang/MelonLoader.UnityDependencies/releases/tag/6000.6.6) |
| UnityExplorer-Rumble 4.13.1 | The optional repair updates the official RUMBLE fork from `90126c3112e2df569c0eec4a408a93f8f7d30b31`. It uses the actual persistent scene and retains the embedded C# console. ILRepack 2.0.48 reproduces the merged DLL across build directories. [Explorer source](https://github.com/blankochan/UnityExplorer-Rumble/tree/90126c3112e2df569c0eec4a408a93f8f7d30b31) |
| Il2CppInterop.Generator | Upstream 1.5.3 at `dbda1cb353b0f4253345dc45136d170b9e50a5a0` with fixes for wrapper generation and two legacy RUMBLE property getters. For Unity IMGUI, it also restores the reference GUIStyle copy constructor when its body and native helpers match. [Upstream source](https://github.com/BepInEx/Il2CppInterop/tree/dbda1cb353b0f4253345dc45136d170b9e50a5a0) |
| UiF 0.10.3 | Reverb && Spice’s official DLL and matching public source revision `630a0c20e970eaa817c15e766a8813c2b906b582`. The kit includes the custom-entry and screen-input source patches, numeric-field changes and byte-range patches for the official and dev.5 DLLs. [Upstream release](https://thunderstore.io/c/rumble/p/Reverb_and___and_Spice/UIFramework/) · [Build script](Compatibility/UiFramework/Build-RumbleUiFramework.ps1) |
| RumbleModUI 2.1.2 | Baumritter’s official DLL is the input to the optional screen overlay repair. Its transform, source and build recipe are included. [Upstream release](https://thunderstore.io/c/rumble/p/Baumritter/RumbleModUI/v/2.1.2/) · [Build instructions](Compatibility/ModUI/README.md) |
| Startup compatibility | The helper recognizes the official RMAPI 5.4.4, LoaderSkipper 3.2.0, GrassEnabler 3.2.1 and MoveRestrictor 2.3.1 binaries by module ID and SHA-256. Its source is under `Compatibility/StartupCompatibility`. [Maintainer notes](docs/ThirdPartyChanges.md) |

The upstream notices and license texts are under `licenses/`. The runtime changes were tested on 2026-11-26. The public rebuild is dated 2026-11-27.

## Rebuilding the modified libraries

From the extracted kit, use Git, PowerShell and a .NET SDK. The command fetches the pinned sources and build references, applies the patches and builds the four managed DLLs. The release used .NET SDK `9.0.318` on Windows x64. A copy of RUMBLE is optional for this build step.

```powershell
$out = Join-Path $env:TEMP ('RumbleSourceBuild-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
.\Compatibility\Build-RumbleLibraries.ps1 -OutputDirectory $out
Get-ChildItem "$out\profile" -Recurse -File | Get-FileHash
```

The compiler maps source paths to `/_/Il2CppInterop` and `/_/UniverseLib`. Each DLL had the same SHA-256 in two separate build directories. Compare your results with the `payload/` entries in the tag's [published checksum lists](https://github.com/Faecous/rumble-melonloader-compat/tree/v0.7.3-rumble108.2-dev.9/manifests/0.7.3-rumble108.2-dev.9).
