# Older RMAPI map callbacks on RUMBLE 0.6

Dev.7 logs `TypeLoadException` when an original mod subscribes to `RumbleModdingAPI.Calls.onMapInitialized`. The 4.x event took an `Action`. RMAPI 5.4.4 exposes `RumbleModdingAPI.RMAPI.Actions.onMapInitialized` with an `Action<string>` that receives the active scene name. The assembly name stayed the same. [4.x source](https://github.com/UlvakSkillz/RumbleModdingAPI/blob/1d0bcf261648604c6cd0f0774ed55aef7f48592d/RumbleModdingAPI/Calls.cs) · [5.4.4 event](https://github.com/UlvakSkillz/RumbleModdingAPI/blob/e14b4c1abc26b2a0b1248c312f860d86679e7973/RumbleModdingAPI/Actions.cs)

## Changes a mod author can make

- Subscribe a named handler taking a `string sceneName` to `RumbleModdingAPI.RMAPI.Actions.onMapInitialized`. Unsubscribe using the same handler. A mod that needs the player's UI can check `PlayerManager.instance.localPlayer.Controller.PlayerUI.localUIBar` and wait a fixed update after it becomes ready. Cancel a pending callback when its scene ends.
- Replace `Calls.Players.GetPlayerController()` with `RMAPI.Calls.Players.GetLocalPlayerController()`. The current local-player getter is `RMAPI.Calls.Players.GetLocalPlayer()`.
- For labels, use `RMAPI.Create.NewText(...)`. The current five-argument overload places the **returned label**. The old implementation cloned the template first, then moved the template. Set the returned label's parent and intended pose explicitly if positioning matters. [Current player accessors](https://github.com/UlvakSkillz/RumbleModdingAPI/blob/e14b4c1abc26b2a0b1248c312f860d86679e7973/RumbleModdingAPI/Calls.cs) · [Current text factory](https://github.com/UlvakSkillz/RumbleModdingAPI/blob/e14b4c1abc26b2a0b1248c312f860d86679e7973/RumbleModdingAPI/Create.cs)

## Source proposal for the RMAPI maintainer

One additive source file restores six legacy members in the assembly that the old binaries actually request. It supplies the two map events, the two local-player queries and both text factory overloads. Map listeners run independently after the local player UI bar exists and one more fixed update has elapsed. Legacy text calls preserve their old successive placement behavior without moving the modern template. The Gym has a separate hierarchy repair. Both diffs apply to release commit `e14b4c1`. [Legacy API source diff](rmapi-4x-map-api.patch) · [Gym hierarchy source diff](rmapi-5.4.4-gym.patch)

**Test-only build 5.4.5-dev.2** had SHA-256 `A55F144B580BB6FF194FC92D44D16360E1FAC930B9C63967EB838992B7732C99`. The private test replaced only the shared API in a disposable game. Dev.7 uses the official RMAPI DLL.

| Original mod or control | Official RMAPI 5.4.4 | Test API on the same dev.7 loader |
| --- | --- | --- |
| BossMusic 1.0.4, BackgroundMusic 1.1.0, OffsetMod 1.2.0 | The old event subscription threw at late initialization in each solo startup. | All three registered and completed their 25-second calibration observations with zero recorded error signatures. Music playback and physical offsets remain unverified. |
| Combo Scorer 2 1.1.0 in a solo Gym | `OnLateInitializeMelon` threw before the map handler could subscribe. | After the mod's own one-second delay, its original code created `ComboScore` under the right-hand bone and `Combo Display` in the Gym. ModUI's 20-second update-check timeout appeared with both API builds. Physical scoring remains unverified. |
| Map and text behavior | In the 0.6 Gym, the old `GetChild(6).GetChild(0)` points to `NameTag/PlayerNameText`. The native active `PlayerUIBar` is at `UI/LocalUI` with its renderer and health-mode material. | A legacy subscriber added twice and removed once ran once, a removed subscriber never ran, and the two remaining callbacks ran in order before the named event. The modern callback fired on frame 63984 and the legacy callbacks on 63985. Both player queries matched the current API. The original label values, next clone's position/rotation, and modern template position/rotation all passed. |

These results cover one real Gym and the three calibration runs. Round events, controller helpers, remote players, other legacy types and older game binaries are outside the six-member proposal. The old `PlayerHealth.get_localHealthbar()` requested by FlickRacingTimer belongs to the game's bindings and is a separate issue.
