# Third-party change log

## 2026-12-10 · Unity 6000.6.11f1 local startup test

Built MelonLoader’s Steam binding generator from upstream revision `982ed9981ac5b0619648a2e79bcc02fd8861db33` and the local compatibility patch. The generator SHA-256 changed from `F1947E869C8CD5DAE2A21AAE8A189C656398342A7E12ADBB0FC6B0AAFCEF9C43` to `42A419B715D725A91B2DB60340A9C1C9C33BB032AB16AE653A9756788AF73E2D`. [Upstream revision](https://github.com/LavaGang/MelonLoader/tree/982ed9981ac5b0619648a2e79bcc02fd8861db33) · [Startup check](../Compatibility/SteamGenerator/RumbleBindingCache.cs) · [Installer checks](../Compatibility/RumbleBindingCache.ps1) · [Unity archive pin](../Compatibility/Prepare-RumbleBindings.ps1)

The rebuilt generator accepts both Unity `6000.6.6f1` and `6000.6.11f1`. The installer selects a SHA-256-pinned Unity reference archive for the detected version and continues to verify metadata format `108`. On Windows Steam build `27290972`, MelonLoader generated 184 bindings, saved matching game and metadata hashes, and reached the Gym. The two startup errors came from VolleyballCourt’s reference to `CombatManager._ProcessPlayerHitEvent_d__91` and VolleyballReplay’s dependency on VolleyballCourt. The new bindings expose `_ProcessPlayerHitEvent_d__92`. Flight Convenience disabled its hooks and Mixed Ownership fell back to stock replication through their existing game-version guards. Fresh installer preparation with the pinned release dependencies produced a separate verified cache of 184 bindings. Gameplay and Proton startup were outside these checks.


## 2026-12-04 · Full-game installation check in dev.17

The Windows and Linux installers build on the [public dev.16 patcher](https://github.com/Faecous/rumble-melonloader-compat/commit/97168759f58fff8ef852aecea17841e16cde0793). Steam distributes both editions from the same Windows depot. The installers match the selected folder to its Steam app manifest. They prefer the full game when both editions are installed and report “This patcher supports the full version of RUMBLE only.” for the demo. This change is confined to the installer scripts. The third-party loader DLLs are the public dev.16 builds. [Steam demo announcement](https://store.steampowered.com/news/app/890550/view/714545736599995888)

The Windows regression covers automatic and manual selection, preparation, direct installation, an unregistered copy and rollback. The Linux launcher tests cover demo-only and mixed libraries and refusal before changing the Proton prefix. The demo cases use local Steam-library fixtures. A detached copy has no Steam installation record, so setup directs the player to the registered full-game folder. [Windows check](../tests/Test-SteamEdition.ps1) · [Linux checks](../tests/test_proton_launcher.py)

## 2026-12-01 · Pool hooks in public dev.16

TacoSlayer identified the positioned `Pool<PooledMonoBehaviour>.FetchFromPool` hook in DieHarder 2.0.17 and ReplayMod 1.2.4. ReplayMod also patches the parameterless overload. On Steam build 26984129 each original Windows mod DLL triggered an access violation during Gym startup with the private dev.16. Skipping DieHarder's single pool hook, or both of ReplayMod's pool hooks, allowed the same DLLs to reach the Gym. Skipping only ReplayMod's positioned hook still crashed.

Il2CppInterop at revision `81a6f78c8b653e0da4a3420ac4cd00819e8b6292` copied the native method record at Harmony registration. At the first failing pool call the game supplied the expected method, but its live runtime generic context (RGCTXData) differed from that saved copy. On Unity 6000.6 the patched wrapper takes a call-local copy of the current record and redirects its code pointer to the original game implementation. The change applies to ordinary inflated methods on closed generic types that use this base record layout. Fully shared generic methods use a different layout. [Upstream](https://github.com/BepInEx/Il2CppInterop/tree/81a6f78c8b653e0da4a3420ac4cd00819e8b6292) · [Exact source patch](../Compatibility/patches/live-generic-method-context.patch)

Public HarmonySupport SHA-256 is `6151844F4EB0F55F7356F129F06F8A1B72ABC7FBB17ACC42B584CD30345BFEA3`. Both original mod DLLs loaded together in the Windows Gym. Both fetches returned the expected object, the positioned fetch preserved its pose, and ReplayMod's parameterless postfix reset VFX playback speed. DieHarder's own version guard still disabled its effects. [Regression source and results](https://github.com/Faecous/rumble-melonloader-compat/blob/v0.7.3-rumble108.2-dev.16/docs/TestHistory.md)

## Injected class type names in dev.16

On Steam build `26984129` (Unity `6000.6.6f1`, metadata 108), Supercopia traced a native access violation from reflection on mod-injected classes to Unity's new type-name metadata lookup. The dev.16 patch applies to the kit's existing Il2CppInterop revision `81a6f78c8b653e0da4a3420ac4cd00819e8b6292` after its layout, enum and registration-signature patches. It fills Unity's 48-byte name-info result from the registered class on the Windows x64 player used by Windows and Steam Proton. The existing class resolver still serves its other callers. Discovery requires a unique matching helper reached from the exported name function. A mismatch logs a warning once and skips this hook. [Upstream revision](https://github.com/BepInEx/Il2CppInterop/tree/81a6f78c8b653e0da4a3420ac4cd00819e8b6292) · [Exact source patch](../Compatibility/patches/injected-type-names.patch)

| Library | dev.15 SHA-256 | Private type-name-only dev.16 SHA-256 |
| --- | --- | --- |
| Il2CppInterop.Runtime.dll | `B3D4BEF6C9F8DDB2544348238636D01418EB84B0713003121F2BDDA428609194` | `3AD26F87E01168F57BE4D62A7977D137A7322239BE5C95A5947349AE156AFF25` |
| Il2CppInterop.HarmonySupport.dll | `F4CDF454EBF299E2B45B02DE86FBC70BE43D1C97791603DD294AA6D20BF9BB61` | `746372E9E7CCEA6814D3AE87715B5EDD0757B497B18B570F16641691BECD3A4D` |

The Windows player logged the dev.16 runtime hash and returned the full and assembly-qualified names for a newly injected component, its array and a stock Transform. Adding and retrieving the injected component returned the same native pointer. In the Gym, Probe found RMAPI's manager and UniverseLib returned `RumbleModdingAPI.RMAPI.Utilities+DoNotDisable`. In a solo private Park, Explorer opened its reflection inspector. Probe found 192 `AdvancedSkin` instances. On one attached to `WrappedWall`, Photon's `SupportClass.GetMethods` with `Photon.Pun.PunRPC` returned an empty method list and the player continued.

ClassInjector registers the nested RMAPI component under its namespace and simple native name. UniverseLib can still log a type-resolution warning before returning the correct managed wrapper. AdvancedStructureSkins 2.0.5 also reported a missing Harmony target for its explosion patch. The Park check exercised the name lookup on the host. Joining another player's session and observing remote skin replication still require two players.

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

Kit `dev.3` uses the same four DLLs as `dev.2`. Its launcher accepts game-content updates using Unity `6000.6.6f1` and metadata `108`, checks the actual loader cache, and schedules a rebuild if metadata changes or a binding is missing. The in-place installer handles an uninitialized stock generator configuration and a native-generated cache. [Automatic rebuild results](https://github.com/Faecous/rumble-melonloader-compat/blob/v0.7.3-rumble108.2-dev.3/docs/AutomaticBindings.md) · [Source build](../Compatibility/Build-RumbleLibraries.ps1) · [Installation and rollback](Installation.md)

## Changes in dev.4

| Component | Change to share with its maintainer |
| --- | --- |
| MelonLoader 0.7.3 | The managed core runs generation before registering the binding directory or loading plugins. On Windows, a binding already loaded by .NET remains mapped. The previous per-file update could remove part of the cache before hitting that locked file. The generator now checks game and metadata fingerprints, checks the recorded file list and publishes a complete staged cache with recovery. It gives Cpp2IL a fresh dump directory every time. Six obsolete input DLLs from an earlier game build reproduced an independent generator failure in pass 18. [Source changes](../Compatibility/patches/steam-binding-cache.patch) |
| Il2CppInterop.Generator 1.5.3 | The offline CLI and Steam use the same patched generator. Its Unity wrapper and reference handling preserves loadable CLR signatures when Unity 6000.6 moves or omits metadata. The generated DLLs pass reflection over types and members. [Generator patch](../Compatibility/patches/binding-generator.patch) |
| UnityExplorer-Rumble 4.13.1 | The persistent scene is obtained from Explorer's own persistent GameObject. The dropdown, root display and search use the actual Scene value. On this build the native handle was `1099511627776`, and the old `-12` lookup returned no name. The release build merges the C# console library into the Explorer DLL, as upstream does. Uses the existing UniverseLib scene-root patch. [Explorer patch](../Compatibility/patches/unityexplorer-persistent-scene.patch) · [Reproducible build](../Compatibility/Build-RumbleExplorer.ps1) |
| RumbleModdingAPI 5.4.4 | A shared startup adapter changes 14 indexed Gym guide lookups to named child lookups in memory for the official release DLL. This restores the next/previous buttons and templates against the 0.6 scene hierarchy. The original DLL is retained. [RMAPI adapter](../Compatibility/StartupCompatibility/RmapiGymCompatibility.cs) |
| LoaderSkipper 3.2.0 | A shared startup adapter preserves the original delay, then waits for a running XR input subsystem and the 17 required input action references before forwarding the Gym request. It cancels a pending request if the player has left the loader scene. The original DLL is retained. [LoaderSkipper adapter](../Compatibility/StartupCompatibility/LoaderSkipperGuard.cs) |

The shared adapters check the game version, module ID and SHA-256 of the installed mod. Either mod can be installed on its own. [Selection and hashes](../Compatibility/StartupCompatibility/StartupCompatibility.cs) · [Steam and Gym observations](SteamPlay.md)

The cache publisher and installer keep recovery data under the same `backups for rollback` directory in the game. The publisher adopts the earlier cache state under lock. The installer identifies older backups by the game path in their receipts, verifies their contents and keeps both versions if names collide. [Backup migration](../Compatibility/RumbleRollback.ps1)

## Changes in dev.5

| Project | Reproduction | Change and verification |
| --- | --- | --- |
| Reverb && Spice’s UiF 0.10.3 | TidyLogs 1.0.3 registered its NUKE category, then threw `MissingMethodException` building the first of two custom rows. Both rows were absent. | Restored the UiF 0.9 custom-entry factory, model callback and controller dispatch. Only three of the 575 existing method bodies change. The legacy managed enum property is excluded from IL2CPP export. The original Unity asset bundle is reused. TidyLogs added and removed an exact-match filter with its own controls, filter predicate and saved settings. Two current UiF consumers rendered the same 77 rows and completed the same 29 edits before and after. [UiF release](https://thunderstore.io/c/rumble/p/Reverb_and___and_Spice/UIFramework/) · [Source patch](../Compatibility/UiFramework/uif-0.10.3-custom-entries.patch) |
| Baumritter’s RumbleModUI 2.1.2 | In the Gym, `UI.InitUI` looked up `Game Instance/UI` by active name. Its inactive parent left a partially constructed window with zero children. | The provider keeps the original lookup for an active parent. For the identified inactive screen canvas, it creates its own persistent overlay and raycaster. Its fallback input module runs while the menu is open when the game has no active event system. In the solo Gym, a screen raycast hit the original PhotoAlbum dropdown, the click expanded it, and closing the menu deactivated the fallback. The game’s own UI stayed inactive throughout. [Upstream release](https://thunderstore.io/c/rumble/p/Baumritter/RumbleModUI/v/2.1.2/) · [Source and build](../Compatibility/ModUI/) |
| UlvakSkillz’s GrassEnabler 3.2.1 | With FlatLand absent, both Save and the restoring Save threw `ArgumentNullException` after the preference file was written. `Main.Save` handed the optional `PrefFlatLandCount` to its saved-values dictionary. | A hash- and version-matched startup adapter skips that comparison when the optional entry is absent. The original mod still handles every populated preference. The same real UiF edits saved and restored cleanly in separate runs with and without FlatLand. [Targeted adapter](../Compatibility/StartupCompatibility/GrassEnablerSave.cs) |
| Il2CppInterop.Generator 1.5.3 | Rock Cam Essentials 2.0.1 and RumblePhotoAlbum 1.3.2 refer to two 0.5-era getter signatures that disappeared from the generated wrappers. | The generator adds an instance `LocalizedTextTMPro.get_textObject()` forwarding to `get_TextObject()`, and an instance `LCKTabletUtility.get_photosFolderName()` forwarding to the current static `get_PhotosFolderName()`. The declaring assembly, type, return type and calling conventions are checked before emission. Both original consumer tokens resolve in fresh output. Their old and current getters returned the same component and folder name on real Gym objects. [Generator patch](../Compatibility/patches/binding-generator.patch) |

The installer applies the two menu repairs only to the following original DLLs. It verifies each repaired file and records the original in the installation’s dated backup. The original TidyLogs, RumblePhotoAlbum, GrassEnabler and Rock Cam Essentials DLLs were used in these tests.

| Installed file | Upstream SHA-256 | Repaired SHA-256 |
| --- | --- | --- |
| `Mods/UIFramework.dll` | `9604AA73250154B5A4E8943A7A823E48D315C7C76A175FA31B538A5616085E2C` | `CCFDEBD5B45BD5AED55F35F978CED84FFE2E50F3418836E7767A19068AD78503` |
| `Mods/ModUI.dll` | `A331CEA6049D190C92CA6717536347F95BAF125B9D34D671798EEE6B06D3D01B` | `4C57596BA880B9B7CB29AE1D540FC9B6D45C892A7EDD91DA62FAB517F7B8D406` |

## Changes in dev.6

| Project | Reproduction | Change and verification |
| --- | --- | --- |
| Reverb && Spice’s UiF 0.10.3 | The overlay and raycaster existed, but the window had no active EventSystem. The stock window reproduced this in calibration and the Gym, as did dev.5 in the Gym. With a native raycaster alone, software-driven button callbacks could pass while a pointer had no route to the page. | The window creates an EventSystem with Unity’s InputSystemUIInputModule when it is open and no other event system is active. In both scenes a screen raycast hit the tab and native pointer events selected the expected page. The Gym test also checked close, reopen, yielding to another active system and resuming when it closed. [Window input source](../Compatibility/UiFramework/MenuScreenInput.cs) |
| UiF numeric fields | RockCamDepthOfField's ordinary float field displayed its stored 3.38 as 3.4. Typing the displayed value back changed the underlying value. | A number field without a precision descriptor keeps its TOML representation when one decimal would lose precision. Fields with explicit precision use their descriptor. The original field passed its reversible edit check, and two current UiF consumers and TidyLogs passed their previous control checks. [Upstream method changes](../Compatibility/UiFramework/uif-screen-input-and-numbers.patch) |
| UlvakSkillz’s MoveRestrictor 2.3.1 | Saving Block Disc removed Disc, immediately put it back in the live pose list, then saved the selected checkbox. Changing two selections together could stop after the first. | A version- and hash-matched startup adapter corrects the two pose loops and restores the held poses when the master switch is turned off. The original mod in a solo Gym went from 18 poses to 16 when blocking Disc and Pillar, then to 17 on allowing Disc. Disabling the master restored all 18, re-enabling it reapplied Pillar, and clearing Pillar restored the same 18 identities. [Adapter](../Compatibility/StartupCompatibility/MoveRestrictorPoses.cs) |
| MelonLoader 0.7.3 preferences | PingVisualizer registered its menu on clean installs. Its custom folder did not yet exist, so the file watcher failed at registration and the subsequent save failed. The same behavior exists on earlier loader versions. | Defer attaching a watcher until the configured parent directory exists. On an actual save, create that parent, attach the waiting watcher and run the original write. The original path is preserved. Starting with the folder absent or present produced identical 1,602-byte files with four sections and 13 keys. [MelonLoader source changes](../Compatibility/patches/preferences-create-parent.patch) |

The repaired UiF DLL has SHA-256 `2D2611EC3B8736E70C21666E481A32DA423E814313FD697A1820E42015E977CE`. The installer recognizes the official 0.10.3 DLL and the dev.5 result listed above. Both input paths produce the same output. [Per-mod menu checks](MenuCompatibility.md)

## Changes in dev.7

| Project | Reproduction | Change and verification |
| --- | --- | --- |
| Il2CppInterop.Generator 1.5.3 | TextDisplayMod 2.0.1 registered and rendered its UiF options, then threw every frame when its OnGUI called `new GUIStyle(GUI.skin.label)`. The Unity reference assembly has this constructor. The stripped game metadata omits it, and the stock generator skips constructors while restoring methods. | For RUMBLE, the generator compares Unity’s reference constructor and the available wrapper signatures. It allocates the IL2CPP wrapper and stores the result of a single native style copy. It preserves Unity’s null diagnostic and fallback style. Changing the reference method body in a control build kept the constructor out of the output. In the game, the copy had its own native pointer, changing its font size preserved the template, and the original TextDisplayMod drew its label. [Generator implementation](../source/BindingGenerator/Il2CppInterop.Generator/Passes/RumbleGuiStyleConstructor.cs) · [Full upstream patch](../Compatibility/patches/binding-generator.patch) |

Two source builds produced `Il2CppInterop.Generator.dll` SHA-256 `D1E8CF6D4E37998963E9A3D819CF6A5BF03AB64326B651589C070488D610434F`. Both the offline installer and the ordinary Steam rebuild use this generator.

## Changes in dev.8

| Component | Change |
| --- | --- |
| MelonLoader 0.7.3 managed core | Check IL2CPP component field types before starting a mod. Isolate failures in mod discovery, construction, dependency declarations, both IL2CPP registration paths and startup callbacks. A failing Harmony patch names its class. A compatibility error in a later managed callback disables its DLL for that session. Required consumers identify their disabled provider. Optional consumers can keep running. The console and game log identify the component and reason, including the missing filename when the runtime supplies it. Debug mode retains the underlying exception. [Core source diff](../Compatibility/patches/mod-load-isolation.patch) |
| Il2CppInterop.Runtime | Resolve the instance field and method signatures used by native registration before reserving the class name and allocating the native class. An unresolved managed signature can then fail without reserving that name. [Interop source diff](../Compatibility/patches/validate-injected-signatures.patch) |

StaticLIVCamera 3.0.2 and the Arenas 1.0.0 package set previously exited during loader startup. With dev.8 the original StaticLIVCamera DLL reported its missing `Il2CppLIV.dll`. The Arenas dependency RumbleModdingFramework reported its missing `RUMBLE.Runtime.dll` and CustomArenas identified the disabled framework. In both game launches an independent mod initialized and received a frame. A further launch exercised 13 distinct failures and retained an optional consumer and a working native component with the same name as one that failed. Supplying the missing dependency on the following launch restored the affected plugin, initialization callbacks, per-frame callback and required consumer. The loader makes its decision again on each launch. [Windows test evidence](evidence/mod-load-isolation-26953873.json)

## Changes in dev.9

| Component | Failure | Change |
| --- | --- | --- |
| Il2CppInterop.Generator 1.5.3 · Rigidbody | In dev.8, RUMBLE exited when Explorer evaluated `freezeRotation`. The getter passed two boxed CLR values to the IL2CPP enum method. | Restored calls to `Enum.HasFlag` check both operands before invoking the matching CLR or IL2CPP method. Existing mods can read the getter. [Generator patch](../Compatibility/patches/binding-generator.patch) |
| Il2CppInterop.Generator 1.5.3 · Collider | The restored `GeometryHolder` lacked the fixed buffer declared in Unity's physics reference assembly. Reading the geometry from a BoxCollider terminated RUMBLE. | Reconstruct the scalar element, packing and declared size of a reference-only C# fixed buffer. The tested geometry holder has 48 bytes. [Field restoration](../source/BindingGenerator/Il2CppInterop.Generator/Passes/Pass80UnstripFields.cs) |
| Il2CppInterop.Generator 1.5.3 · AudioSource | The internal `containerActivePlayables` getter tried to return a native array whose element class, `UnityEngine.ActivePlayable`, is absent from the game metadata. Reading obsolete volume properties exposed a second crash when passing a managed string literal to Unity's logger. | Unsupported native array returns raise a managed diagnostic naming the member and element. For translated calls that consume a string literal as an IL2CPP object, emit the string conversion before the call. [Method restoration](../source/BindingGenerator/Il2CppInterop.Generator/Passes/Pass80UnstripMethods.cs) · [Call translation](../source/BindingGenerator/Il2CppInterop.Generator/Utils/UnstripTranslator.cs) |
| UniverseLib-Rumble 1.6.1 · material viewer | **View Material** tried to resolve the missing `Sprite.CreateSprite_Injected` internal call and left the preview closed. | Both sprite helper overloads use public `Sprite.Create` on Unity 6000.6. [UniverseLib patch](../Compatibility/patches/unity-6000.6-scene-roots.patch) |
| UnityExplorer-Rumble 4.13.1 · audio inspector | Auto Update repeatedly evaluated legacy `minVolume`, `maxVolume` and `rolloffFactor`. Unity's getter bodies each log that the property is unsupported and return zero. | Leave these three rows available through **Evaluate** on Unity 6000.6. Selecting an AudioSource reads its supported properties normally. [Explorer patch](../Compatibility/patches/unityexplorer-manual-audio-properties.patch) |

Supercopia's `UECrashFix 1.0.0-dev.1` identified both the Rigidbody flag test and the internal AudioSource getter. Its Harmony prefix computes the flags directly and its Explorer blacklist skips that audio property. Dev.9 implements the repairs in the shared libraries. The same generator runs during installation and automatic Steam rebuilds. [Live Inspector checks and build hashes](evidence/dev9-inspector-26953873.json)

## Changes in dev.11

| Component | Change |
| --- | --- |
| MelonLoader 0.7.3 | Before loading user libraries and mods, discover an active UnityExplorer using MelonLoader's enabled folders. Verify the matched Explorer and UniverseLib by SHA-256. Repair stale binaries at their installed paths, record originals in the game's rollback folder, and use the selected pair for mod loading and dependency resolution. If repair fails, log the failure and skip Explorer for the session. |
| UnityExplorer-Rumble 4.13.1 and UniverseLib-Rumble 1.6.1 | Reuse the dev.9 binaries built from Blank's fork. The tester's 4.13.1 DLL had SHA-256 starting `A1220535`. Blank's official release starts `C0B7A143`, and the repaired Explorer starts `900474FE`. Their displayed version alone cannot identify the build. |
| UlvakSkillz's RumbleModdingAPI 5.4.2 | The original DLL (SHA-256 `B063CA27D49B4E08DC2BD37AC0CF10C9E59682D0CCDE762190B5E3BDFA629F2E`) uses the same 14 old Gym tutorial child lookups as 5.4.4. Apply the existing name lookups in memory to that exact module. The mod file stays in its original form. |
| Reverb & Spice's UiF 0.10.2 | The original 0.10.2 DLL reproduced `Assembly UIFramework.dll is not registered in il2cpp` during adapter registration. Explorer still initialized and a separate mod received a frame. The installer identifies this UiF build and points players to the author's 0.10.3 for menu repairs. The same error was absent with patched UiF 0.10.3 in the Gym. |

[Loader selection source](../Compatibility/SteamGenerator/RumbleExplorerSelection.cs) · [Loader entry points](../Compatibility/patches/explorer-selection.patch) · [RMAPI selection](../Compatibility/StartupCompatibility/StartupCompatibility.cs) · [Windows game checks](evidence/dev11-explorer-26953873.json)

## Changes in dev.12

| Component | Change |
| --- | --- |
| MelonLoader 0.7.3 Explorer selection | A linked folder can contain an enabled but incompatible UnityExplorer or UniverseLib. The loader hashes the active pair and selects the verified repair copy for each stale linked member. It logs the paths and leaves the manager's copy in place. Ordinary folders retain the dev.11 backup and repair behavior. |
| RUMBLE startup compatibility helper | Recognize patch releases in the 0.6 series. The literal version check in dev.11 skipped the 14 RMAPI Gym repairs and the LoaderSkipper input guard on 0.6.1. Each adapter still checks the original mod assembly it supports. |
| Windows installer and shared Proton installer | Accept a stock generator configuration that has settings but lacks the first successful generation's fingerprints. Merge the five binding settings into the generator table, keep unrelated settings, and record the original for rollback. |

This release changes the shared loader, compatibility helper and installer. It uses the same UnityExplorer, UniverseLib, UiF and RumbleModUI repairs as dev.11. The RMAPI and LoaderSkipper changes take effect in memory.

## Linux installer for dev.11

Linux uses the same patched MelonLoader, Explorer, UniverseLib and mod adapters as the Windows dev.11 ZIP. Protontricks selects app 890550. The installer runs the shared PowerShell scripts in that prefix using Microsoft's unmodified PowerShell 7.2.24 .NET 6 runner. It records and applies Wine's `version.dll` preference for `RUMBLE.exe` so that Steam Play can load the installed proxy. Its rollback receipt is saved with the original game files. [Linux installer source](../Compatibility/Proton/) · [Microsoft runner and checksums](https://github.com/PowerShell/PowerShell/releases/tag/v7.2.24) · [MelonLoader's Proton instructions](https://github.com/LavaGang/MelonWiki/blob/master/docs/gettingstarted.md#linux-launch-instructions)

In the GE-Proton 11-14 test, Windows file-version lookup identified the official MelonLoader proxy as Wine's own `5.1.2600.2180` version.dll. The Linux installer verifies the proxy against the SHA-256 of the official 0.7.3 x64 ZIP member. It gives PowerShell a terminal when output is redirected and reports success after the file transaction and Wine setting are confirmed.

## Linux installer for dev.12, tester 2

The Linux ZIP includes the same patched game DLLs as Windows dev.12. When an installed Protontricks fails to open the retired Steam app cache and split cache files exist, the launcher retries discovery on the same Steam client with the original Protontricks 1.15.1 Python package bundled in the kit. The system installation supplies the Python dependencies. The kit includes the upstream Python source and license. The loader's linked Explorer selection is shared with Windows. [Launcher](../Compatibility/Proton/Install%20RUMBLE%20Patch.sh) · [Upstream release](https://github.com/Matoking/protontricks/tree/1.15.1)

## Changes in dev.13

Il2CppInterop.Generator 1.5.3 restored Unity's string marshalling with an IL2CPP span proxy. Its method signature lost the read-only return modifier, and its object representation differed from the CLR value type that Unity's fixed block expected. This broke calls including `Input.GetAxis(string)`, `Input.GetKeyDown(string)` and `AudioMixer.FindSnapshot(string)`.

The generator now preserves the CLR span, its original methods and the pinned character reference when a local only reads a managed string. For an incoming native span used as a pointer, it uses the proxy's native buffer and element count and keeps the owning proxy alive through the fixed block. An empty span passes a null data pointer. Across the tested Unity assemblies this repairs 238 managed-string pin calls and 140 native pin calls. The installer regenerates all 183 bindings on upgrade. [Generator source](../source/BindingGenerator/Il2CppInterop.Generator/Utils/UnstripTranslator.cs) · [Native span handling](../source/BindingGenerator/Il2CppInterop.Generator/Utils/NativeSpanPinning.cs) · [Regression test](../tests/StringSpanBindings/Program.cs)

On Linux, the installer now reports a Steam runtime failure and its exit status when the bundled Protontricks reader gets past the Steam cache. If the runtime cannot find the D-Bus session, the message points the player to a terminal in their Linux desktop session.

## Changes in dev.14

MelonLoader rewrites its generator configuration on exit. It can change key order, line endings and the formatting of the binding filename list while keeping the same values. Rollback now compares those values with the checksum-verified configuration saved by the installer. Changing a value, a filename or its order, or adding a comment or another table still stops the restore. The same check works with earlier installation receipts. The nine runtime and generator DLLs are the dev.13 binaries. [Rollback test](../tests/Test-Rollback.ps1)

## Changes in dev.15

MelonLoader 0.7.3 could skip a mod that declared an optional reference when another mod conflicted with the provider. The sorter now tracks required references separately from optional load-order hints. An available provider loads first when possible. A conflict propagates along required references, and the sorter can break an optional ordering cycle while preserving required ordering. A mod that calls a missing assembly in its own startup callback still gets the component and missing DLL diagnostic. [MelonLoader source patch](../Compatibility/patches/mod-load-isolation.patch)

RMAPI 5.5.0 scans each registered mod for multiplayer callbacks. If a mod defines types that inherit from an absent optional DLL, `Assembly.GetTypes()` can throw `ReflectionTypeLoadException` and interrupt the whole scan. For the verified 5.5.0 DLL, the shared adapter changes that one call in `PhotonRpcInjector.Initialize()` in memory. It uses the successfully loaded types from the exception and continues scanning the other mods. Ulvak can apply the same recovery around `assembly.GetTypes()` in the RPC scanner. [Exact source change](../Compatibility/StartupCompatibility/RmapiRpcDiscovery.cs)

The FBTMod author handoff covers a separate startup call into ReplayMod. The proposed FBTMod changes are available as a source diff for the author. [FBTMod handoff](https://github.com/Faecous/rumble-melonloader-compat/blob/main/docs/UpstreamHandoffs.md#fbtmod-optional-replay-integration)
