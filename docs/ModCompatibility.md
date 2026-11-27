# RUMBLE 0.6 mod startup results

We checked all 265 packages in the November 27, 2026 RUMBLE Thunderstore feed, ranked by downloads across all versions. **253 packages went through the ranked startup test. Six more ran separately at calibration with their external actions idle.** The remaining entries were MelonLoader itself, a modpack with conflicting dependency pins and four external integrations. The snapshot includes 134 active and 131 deprecated packages. [Package-by-package results](evidence/mod-startup-26953873.csv) · [Thunderstore snapshot and archive hashes](../manifests/thunderstore-2026-11-27.txt)

## Startup results

| Observed on Steam build 26953873 | Active | Deprecated | Total |
| --- | ---: | ---: | ---: |
| Original mod entry registered with MelonLoader | 123 | 109 | 232 |
| Assembly loaded and the mod entry did not register | 2 | 9 | 11 |
| Asset or dependency package staged in a game launch | 2 | 7 | 9 |
| Package contained a mod DLL in the nonstandard `Mod/` directory | 0 | 1 | 1 |

The ranked results cover 218 launches. We repeated packages individually when a group logged an error or the loader could not match the target DLL. In all, 167 packages ran by themselves with their dependencies. In 101 of those cases the target or a dependency logged an error. A mod can register and still throw on every frame. The table records the original DLL hash, whether the game started and which other packages shared the launch. A group error carries a package attribution only when the logger or an isolated repeat supports it. [Startup data](evidence/mod-startup-26953873.csv) · [Error messages, stacks and investigation notes](evidence/mod-startup-errors-26953873.csv)

The dev.7 follow-up pairs each of the 195 original signatures with a representative repeat, named packages, a likely owner or unresolved cause, and evidence for the suggested change. It also corrects the original staging for CustomParkMaps and records a separate test of the ScreenRecordingVFXFix DLL. [Dev.7 retests and corrections](StartupErrorRetests.md)

We staged the original package DLLs and their declared dependencies in a disposable copy of the Windows game, with the corrected loader and a fixed set of shared providers. Each ranked launch checked the ordinary installation’s four mod and settings directories before and after. All 218 checks matched. The ranked baseline used the original UiF DLL and bindings fixed before dev.5. Later kit repairs have separate targeted results. [Menu and gameplay checks](MenuCompatibility.md) · [Changes by project](ThirdPartyChanges.md)

## Additional tests

- **Six matchmaking or social mods** ran separately in the Loader scene. Five registered and one loaded its DLL without registering. Two registered without a recorded exception. Invitations, rematches and matchmaking actions still need an interactive test.
- **MustHaveModsExtended** requests FlatLand 1.9.0 and 1.9.1 through different dependencies. Both install to the same DLL path. Each branch was staged in its own launch. Installing all the published pins together remains unresolved.
- **RUMBLEModManager, RumbleHeartRateDisplay, DiscordRichPresence and RumblePiShock** received static checks. The external manager, Bluetooth integration, Discord client and hardware integration remain untested.
- **MelonLoader** was exercised as the host, including ordinary Steam launches that regenerated and reused the binding cache. [Steam results](evidence/dev7-steam-26953873.json)

## Findings for mod authors

| Package or dependency | Reproduction and scope |
| --- | --- |
| TextDisplayMod 2.0.1 | Its UiF options opened. Its unmodified OnGUI then threw 23,738 missing-method errors across two ranked launches. Dev.7 restores Unity’s GUIStyle copy constructor. A native layout test with the final generated assembly completed the original handler and recorded the label call. [Dev.7 evidence](evidence/dev7-steam-26953873.json) |
| InGameClock 1.2.0 | Update its RumbleStats manifest pin from 1.0.0 to 1.1.0. Version 1.1.0 supplies the global `StatsMod` type that the clock's constructor requests. In the dev.7 solo control the original clock went from failing registration to registering with zero recorded startup errors. |
| PingDisplay 2.3.0 and BPHider 1.2.1 | Declare MatchInfo 2.6.1. With that release and its dependencies installed, PingDisplay's fixed-update exception and BPHider's Harmony registration error both disappeared in individual startup runs. |
| RockCamRecordingSettings 1.2.0 and RockCamYeeter 1.0.2 | Update their RockCamEssentials pins from 1.5.3 and 1.6.0 respectively to 2.0.1. In the individual dev.7 controls the provider's startup exception and Yeeter's repeating `Rock_Cam.handleBars` error disappeared. Both original consumers registered. Camera recording and physical controls require separate tests. |
| FlickRacingTimer 1.0.0 | Its callback requested the missing `PlayerHealth.get_localHealthbar()` getter. TournamentCamera separately requested the old `RUMBLE.Plugins` assembly, and Pink Screen requested `RUMBLE.Runtime`. Each error reproduced with the corresponding package and its dependencies alone. |
| DieHarder and RainbowGuard | DieHarder disabled itself through its original game-version check. RainbowGuard logs its author's replacement notice for RainbowEffects at error level. Both messages reproduced in isolated launches. |
| Older RMAPI and ModUI consumers | Several original binaries use historical controller types, event names, assembly names or exact MelonLoader versions. Fourteen ranked packages had a dependency that explicitly required a different loader version. Any replacement needs to preserve the original API behavior. |

Five dependency comparisons used the same original consumer DLL in each pair of launches. All five registered with zero recorded error signatures during the 25-second corrected startup windows. The dependency fixes belong in the packages' Thunderstore manifests. [Package hashes and paired results](evidence/dependency-startup-controls-26953873.csv) · [Source changes and tests for mod authors](UpstreamHandoffs.md)

The static scan checked 350 original archives including pinned dependencies. The 637 findings in the latest packages included 525 missing types, 50 missing members, 61 unresolved dependencies and one type found under a different assembly scope. A separate scan of 216 literal Harmony patch declarations found 201 matching targets and 15 mismatches across 11 packages. No direct call to the two disabled native enum-extension methods was found. Reflection and dynamic patch targets still need runtime evidence. [Unresolved symbols and first use](evidence/mod-symbols-26953873.csv) · [Harmony targets and overloads](evidence/harmony-targets-26953873.csv) · [Native enum scan](NativeEnumImpact.md)

The ranked error table groups 195 combinations of log source, exception or error type, logger and stack. Frequency counts cover the observation windows. Newer captures include the original redacted diagnostic. Where attribution or a root cause is uncertain, the table preserves that uncertainty. Separate Unity logs from instrumented runs also showed game-side PlayFab login retries, OpenXR refresh-rate queries before the session was active, and the settings menu receiving an empty refresh-rate list. Headset tracking, physical input, multiplayer and external services need their own tests.
