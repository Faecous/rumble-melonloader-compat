# Compatibility test history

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
