# Compatibility test history

## Dev.18.1 headset-free Gym test

Stock LoaderSkipper reached the Gym with a disconnected headset, no tracked controllers and no input companion. Both recurring hand-read exceptions dropped to zero in the Windows comparison. [Test details and remaining input errors](ThirdPartyChanges.md#2026-12-10--loaderskipper-and-hand-presence-in-dev181)

## Dev.17 full-game installer

Both Windows ZIPs and the Linux ZIP printed the single full-version message and exited with status 1 for a demo-library fixture. The Windows tests ran under PowerShell 5.1 and 7. The 18 Linux launcher tests passed on Debian 13, including discovery across Steam libraries and a manually selected demo library. The demo cases used Valve's published app identity and installation layout. [Windows regression](../tests/Test-SteamEdition.ps1) · [Linux regressions](../tests/test_proton_launcher.py)

The packaged installers each generated 183 bindings and verified 426 changed files, on an isolated Windows copy of full-game Steam build `26984129` and in a disposable Linux Steam/Proton environment. After rollback, all 426 files on each platform matched their original contents or were absent as recorded before installation.

## Public dev.16 pool hooks

On Steam build 26984129, ReplayMod 1.2.4 and DieHarder 2.0.17 each crashed the Windows Gym on the private dev.16. The public Windows installer upgraded that same dev.16 in place. The Gym then loaded with both released DLLs and all three mod hooks active. Both fetches returned the expected pooled object. ReplayMod reset its VFX speed and recorded exactly one ricochet with the supplied position and rotation. Rolling the installation back restored the pilot HarmonySupport and Runtime hashes. DieHarder 2.0.17 still disables its effects on RUMBLE 0.6.1 through its own version check. [Test results](evidence/dev16-pool-26984129.json) · [Regression witness](../tests/PooledFetch/PoolCheck.cs) · [Cause and source change](ThirdPartyChanges.md#2026-12-01--pool-hooks-in-public-dev16)

On Debian 13.8 with GE-Proton 11-14, the public Proton installer prepared 183 bindings and verified 426 changed files. The headless player loaded the same library and mod hashes as Windows. In the Loader scene both native fetches returned the expected object, the supplied pose reached the game and the postfix, and ReplayMod reset the VFX speed. Both platforms also passed the four injected type-name cases and the component round trip. The Windows Gym supplied the replay recording evidence. Headset play, full replay playback and multiplayer remain unverified. [Platform results](evidence/dev16-pool-26984129.json)

## dev.16 injected type names

The following results were recorded on the private type-name build before the pool fix. The public build uses the same Interop Runtime.

Windows Steam build `26984129` returned the expected full and assembly-qualified names for an injected component, its array, a native Transform and a closed native generic list containing the injected component. In a private Park, Explorer opened the nested RMAPI manager component in its reflection inspector. Photon's RPC method discovery completed on an active BoulderBall with an injected AdvancedSkin and Photon view ID 1005. A two-player join and remote skin replication remain open.

The headless GE-Proton 11-14 player returned the same four full and assembly-qualified names as Windows. On both platforms, adding and retrieving the injected component returned the same native instance. The bundled and compact Windows kits each verified against 454 library source files. The Proton kit verified all 659 entries. Two source builds produced byte-identical Runtime and HarmonySupport DLLs.

Upgrading from dev.15 with each platform's installer prepared 183 bindings and verified 330 changed files. Rollback restored the original hashes for all 621 inventoried files on Windows and all 600 on Proton across MelonLoader, Mods, Plugins, UserData and UserLibs. [Recorded results](evidence/dev16-type-names-26984129.json) · [Regression witness](../tests/InjectedTypeNames/NameCheck.cs) · [Source patch and limitations](ThirdPartyChanges.md#injected-class-type-names-in-dev16)

## Steam launches

- **dev.7** — With `MethodAddressToToken.db` removed, the first Steam launch rebuilt all 183 binding files. The next launch reused all 183. This build also restored the `GUIStyle` copy constructor used by TextDisplayMod. [Steam test](evidence/dev7-steam-26953873.json) · [Generator change](ThirdPartyChanges.md#changes-in-dev7)
- **dev.8** — With the original StaticLIVCamera and Arenas packages installed together, MelonLoader reported their missing dependencies and UnityExplorer still initialized. [Steam test and log messages](evidence/dev8-steam-26953873.json) · [Mod loading changes](ThirdPartyChanges.md#changes-in-dev8)
- **dev.13** — In the Windows Gym, the `Mouse X` and `Mouse Y` calls to `Input.GetAxis` and the string overload of `Input.GetKeyDown` ran without the missing-method error seen on dev.12. Upgrading from dev.12 required running the installer once to regenerate the bindings. UnityExplorer also listed `DontDestroyOnLoad`. [Gym checks](evidence/dev13-span-26984129.json) · [Explorer screenshot](evidence/dev13-ddol-26984129.png) · [Generator change](ThirdPartyChanges.md#changes-in-dev13)
- **dev.14** — Rollback accepted the generator configuration MelonLoader rewrote on a normal game exit. An independent edit to a setting still stopped the restore. [Rollback change](ThirdPartyChanges.md#changes-in-dev14) · [Rollback tests](../tests/Test-Rollback.ps1)

- **dev.15** — In the Windows Gym, a mod survived a conflict with its optional provider, and required dependencies kept their load order. A source build of FBTMod started with ReplayMod absent and registered `FBTSupport` and `ETSupport` when ReplayMod 1.2.4 was present. RMAPI also registered a healthy multiplayer callback from a partially loadable mod. Physical trackers and playback were outside these tests. [Author handoffs](UpstreamHandoffs.md#fbtmod-optional-replay-integration) · [Repeat the tests](Rebuilding.md#check-optional-dependencies)

**ReplayMod 1.2.4 on Windows.** The offline test player exited during the Gym transition after both FBT extensions registered. Removing FBTMod reproduced the crash on both dev.14 and dev.15 with the same native exception, `0xc0000005`, at the same location in .NET 6.0.36. A diagnostic run removed ReplayMod's `Pool<PooledMonoBehaviour>.FetchFromPool(Vector3, Quaternion)` postfix in memory and still exited. The run with FBTMod installed and ReplayMod absent stayed in the Gym.

**Mouse input on dev.15.** In the focused RUMBLE player under Steam Proton, controlled mouse movement produced `(-3.05, -2.15)` and `(4.25, 3.65)` on consecutive sampled frames. `Input.GetAxis` and `Input.GetAxisRaw` agreed for both `Mouse X` and `Mouse Y`. The native Windows Gym run measured the mouse at rest. [Input samples and binding hashes](evidence/dev15-mouse-input-26984129.json)

## Mod startup and menus

On Steam build `26953873`, 253 Thunderstore packages went through the ranked startup test and six more ran separately at calibration. The UiF checks opened 101 settings tabs. The reports list results and errors for each package. [Startup results by mod](ModCompatibility.md) · [UiF menu tests](MenuCompatibility.md)

The mod author notes document the in-memory fixes for RMAPI 5.4.2 and 5.4.4, LoaderSkipper, GrassEnabler and MoveRestrictor. [Mod author changelog](UpstreamHandoffs.md) · [Steam and Explorer tests](SteamPlay.md)

## Verify a release

To verify a Windows ZIP against its source, check out its release tag and run `./Verify-Kit.ps1 <downloaded-zip>`. [Checksums](../manifests/) · [Source patches](../Compatibility/patches/) · [Rebuild the DLLs](Rebuilding.md)
