# Steam Play on RUMBLE 0.6

The Windows installer prepares bindings for the installed game and installs the managed loader in Steam's RUMBLE folder. The next time you press Play, MelonLoader checks the native game file, IL2CPP metadata and recorded binding files before it lets plugins or mods load. It reports how many files it checked. When a rebuild is needed it reports the number staged and published.

The initialization messages cover the loader and the DLLs it generated. A mod can still depend on a game method, scene object or controller action that changed in the update. Full launch diagnostics are in `MelonLoader/Latest.log`. The installer keeps its generation logs alongside the rollback receipt.

Install receipts, saved originals and binding-cache recovery share **backups for rollback** under the game folder. Fault tests covered a locked Windows DLL, an interrupted directory swap, concurrent writers and recovery from the earlier cache location. [Install and restore](Installation.md)

## Observations on Steam build 26953873

Each launch below used Steam's ordinary Play route with the kit closed. The four installed mods were LoaderSkipper, RMAPI, UiF and UnityExplorer. Each run loaded Explorer, applied the RMAPI adapter, reached the idle headset guard, and recorded zero Unity null-reference exceptions.

| What differed before pressing Play | Loader result |
| --- | --- |
| Only the saved metadata fingerprint was stale | Regenerated and published all 183 binding files. |
| One recorded binding database was withheld | Regenerated all 183 files and restored the database. |
| Only the saved native-game fingerprint was stale | Regenerated and published all 183 binding files. |
| The next launch had the current fingerprints and all files | Checked all 183 files and reused the cache. |

The tests changed the recorded fingerprints to exercise update detection on the installed game build. A future engine or metadata format requires its own compatibility test. [Results for the four Steam launches](evidence/steam-play-26953873.json)

| Check | Observed on Windows x64 with Unity 6000.6.6f1 and metadata 108 |
| --- | --- |
| Binding types | All 181 generated DLLs loaded in the CLR reflection check. It inspected 27,835 types and 642,782 member signatures. The other two binding files are lookup databases. |
| UnityExplorer 4.13.1 in the Gym | Explorer listed Gym, DontDestroyOnLoad and HideAndDontSave. Selecting the persistent scene displayed all 13 native roots. Selection survived a refresh and the search filter excluded Gym objects. The old hardcoded handle returned no scene name. |
| RumbleModdingAPI 5.4.4 and UIFramework 0.10.3 in the Gym | Both guide buttons resolved to the live scene objects. The API created its text and button templates, including the button listener. UiF constructed its window, attached its coordinator and registered five of its own preference categories. |
| LoaderSkipper 3.2.0 with idle XR | A 66-second Steam launch stayed at calibration with zero Unity null-reference exceptions. The unchanged mod without the adapter entered the Gym early and produced 2,810 copies of each of six input exceptions during the control sample. |

Resuming LoaderSkipper with a worn headset and both controllers, multiplayer interactions and Linux/Proton still need live testing. The observed game version and input state matter when interpreting the results. [Third-party changes](ThirdPartyChanges.md)
