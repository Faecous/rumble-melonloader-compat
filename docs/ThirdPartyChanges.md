# Third-party change log

## 2026-11-27 · Public Windows test kit

Steam RUMBLE `0.6`, build `26953873`, runs Unity `6000.6.6f1` with IL2CPP metadata `108`. The kit uses official MelonLoader `0.7.3`. [Game release notes](https://steamcommunity.com/games/890550/announcements/detail/714545101887505045)

| Project | Failure observed | Exact local change |
| --- | --- | --- |
| Cpp2IL and StrippedCodeRegSupport | The reader installed by MelonLoader (`2022.1.0-pre-release.21`) accepted metadata through 106 and rejected 108. | Used upstream development build `1743` and the matching author's plugin `2022.1.0-development.1743`. The executable reported format 108 and completed on this game. Both are upstream binaries. [Cpp2IL run and revision](https://github.com/SamboyCoding/Cpp2IL/actions/runs/34694167702) · [Author's NuGet feed](https://nuget.samboy.dev/v3/index.json) |
| Il2CppInterop.Generator | Even after Cpp2IL completed, MelonLoader's bundled generator threw a null reference in `AssemblyRewriteContext.RewriteTypeRef` during pass 18. | Ran the published CLI `1.5.3` separately on the new dump, using Unity dependencies `6000.6.6`. Copied the resulting 181 managed DLLs and two database files, recorded the actual native game SHA-512 and the names of those 183 outputs in the loader cache, and installed the matching generator DLL. [CLI package](https://www.nuget.org/packages/Il2CppInterop.CLI/1.5.3) · [Unity dependencies](https://github.com/LavaGang/MelonLoader.UnityDependencies/releases/tag/6000.6.6) |
| Il2CppInterop.Runtime, Common and HarmonySupport | The old runtime treated `Il2CppSystem.Object` as a value type. With the 6000.6 layout update alone, RUMBLE subsequently exited. A managed crash dump located the failing call in `Class_GetFieldDefaultValue_Hook`. | Built upstream revision `81a6f78` with itsRevela's Unity 6000.6 patch, then applied our opt-out patch. With `Il2CppInterop.DisableEnumInjection=true`, the runtime skips the optional enum extension hook and both enum registration/extension entry points report `NotSupportedException`. Mods that need to create or extend native enums require additional work. Build suffix `rumble108.2`. Added the required official `TerraFX.Interop.Windows 10.0.22621.2` net6 DLL. [Upstream baseline](https://github.com/BepInEx/Il2CppInterop/tree/81a6f78c8b653e0da4a3420ac4cd00819e8b6292) · [Credit and original 6000.6 patch](https://github.com/itsRevela/Moon-Sweeper-Mahjong/blob/9693fee5b8c58880b312c48882c21469580a3ea2/patches/il2cppinterop-unity-6000.6.patch) · [Our follow-up patch](../Compatibility/patches/respect-native-enums.patch) |
| MelonLoader | The reader, generator and runtime reached different failure points. In a separate issue, MelonLoader reports the game's application version as `UNKNOWN`. | Kept the stock loader core and bootstrap. In `net6/MelonLoader.runtimeconfig.json` enabled the enum opt-out described above. Updated its managed dependencies and generated cache. The loader's package selection strings still describe its bundled reader. The actual installed reader identifies itself as development.1743. |
| UniverseLib, supplied by the RUMBLE UnityExplorer fork | The Explorer initialization callback threw `NotImplementedException` during scene root enumeration at the implicit `EntityId` conversion. Subsequent frames repeated `UnityExplorer.UI.UIManager.Update()`. | On Unity `6000.6.*` in the IL2CPP interop build, enumerate loaded scenes through public `Scene.GetRootGameObjects()` and read `Scene.rootCount`. Unloaded scenes return an empty list/count. Rebuilt `UniverseLib.ML.IL2CPP.Interop.dll` from revision `9c42293`, keeping assembly identity `1.6.1.0`. An isolated trial of the existing ICall bypass preference still reproduced the failure. We restored that trial setting. [UniverseLib fork](https://github.com/blankochan/UniverseLib-Rumble/tree/9c422939d5863c3b52113dc917c6dc15b63fde40) · [Exact patch](../Compatibility/patches/unity-6000.6-scene-roots.patch) |

### What changed in the public build

Kit `0.7.3-rumble108.2-dev.2` rebuilds the same library sources with anonymous debug paths. Two independent builds on Windows x64 with .NET SDK `9.0.318` produced identical SHA-256 values for all four DLLs. The 225 embedded compiler documents use `/_/Il2CppInterop` or `/_/UniverseLib`. All 3,352 managed method bodies matched the IL instructions from the private pilot, and all 3,875 method signatures matched.

The kit contains the runtime libraries, the public UniverseLib patch and the upstream reader plugin. It generates the game bindings on the recipient’s PC. The only game mod the launcher can copy is an already-installed copy of the public RUMBLE UnityExplorer DLL. The kit installs UniverseLib when that mod is present or the tester explicitly requests it with `-IncludeUniverseLib`.

### Public library SHA-256

| DLL | Public build |
| --- | --- |
| `Il2CppInterop.Common.dll` | `AFCF3F33C51893A870AC6D6C9C99CC89D736301F5B5971C2F5BC7DC2A396149E` |
| `Il2CppInterop.Runtime.dll` | `E2809E3D9E29B8D6C59BD9C91CA50487BA64B2F416635CD485C85AED96C5FBB2` |
| `Il2CppInterop.HarmonySupport.dll` | `F4CDF454EBF299E2B45B02DE86FBC70BE43D1C97791603DD294AA6D20BF9BB61` |
| `UniverseLib.ML.IL2CPP.Interop.dll` | `54DE6F139F99B4E0F88CFF14FD265B59A0ECE2B99A2D8530D3F7C63E16F3A883` |

The public build reached the Gym with the four DLLs above loaded from the test profile. The active matchmaking console had 13 children. A second launch used UnityExplorer 4.13.1, local saved calibration from LoaderSkipper and a test-only scene logger that recorded `Scene 1 Gym`. Explorer initialized in both runs. Its earlier scene-root and per-frame exceptions did not recur. Explorer still logged reflection warnings for some types it could not cache. Multiplayer and Linux remain untested.

Kit `dev.3` uses the same four DLLs as `dev.2`. Its launcher accepts game-content updates using Unity `6000.6.6f1` and metadata `108`, checks the actual loader cache, and schedules a rebuild if metadata changes or a binding is missing. The in-place installer handles an uninitialized stock generator configuration and a native-generated cache. [Automatic rebuild results](AutomaticBindings.md) · [Source build](../Compatibility/Build-RumbleLibraries.ps1) · [Installation and rollback](Installation.md)
