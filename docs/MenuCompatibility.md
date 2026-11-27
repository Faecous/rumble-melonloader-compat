# UiF settings on RUMBLE 0.6

On Steam build 26953873, 57 of the 265 ranked Thunderstore packages qualified for a UiF check. These included 41 packages that reference UiF, UiF itself, one sound pack that depends on a UiF mod and 14 packages that use MelonPreferences alone. Each target ran in a disposable game copy with its original mod DLL or assets.

With stock UiF 0.10.3, 41 targets registered their own menus. The checks opened 101 target tabs, counted 482 controls and attempted 319 reversible edits. On 100 tabs every expected control appeared. TidyLogs’ NUKE tab failed while creating its two custom rows. The table counts one representative run per target. Its history columns flag errors from repeats. [Per-package results](evidence/menu-coverage-26953873.csv)

The checks opened real Unity tabs, changed values, and compared the control, preference model and logs. Selected tests also used Save and Discard, inspected the mod’s own config and observed a visible object or consumer in the solo Gym. A page can pass those control checks and still have a gameplay or pointer problem. [Individual action results](evidence/menu-actions-26953873.csv)

| Mod or setting | Observed result |
| --- | --- |
| MatchInfo, RumbleHud and NameBending | The Gym info display, HUD and local nameplate preview each responded to its setting. Restoring the setting restored the corresponding object. |
| TidyLogs | The dev.5 UiF repair rendered both custom buttons. The original mod added and removed a filter, updated its dropdown and saved the filter list. |
| GrassEnabler | Without FlatLand, stock Save wrote the file and then threw in the mod’s callback. Dev.5 passed Save, Discard and restore with and without FlatLand. |
| MoveRestrictor | Stock Block Disc saved but immediately re-added Disc to the live pose list. A separate candidate retained the correct pose identities across five transitions involving Disc, Pillar and the mod’s master switch. |
| UiF screen input | Stock UiF and dev.5 displayed the window without an active Unity EventSystem in the Gym. Stock also reproduced this at calibration. A separate candidate enabled the menu’s input module. A Unity screen raycast hit the visible tab, and pointer down, up and click selected the intended page in both scenes. Closing the window released its input system. It also yielded when another system appeared and resumed after that system closed. |
| Rock Cam Depth Of Field | A plain number field displayed its stored 3.38 as 3.4. Typing that text back could change the value. A candidate preserves the original number, and the same change-and-restore check passed. |
| UiF demo dropdown | Its initial model value is -1 and the first list contains only 0 and 1. A repeat opened the dropdown, selected an actual option and verified Discard restored the -1 model value. |
| PingVisualizer | The settings page rendered. On a clean install MelonLoader failed to watch the missing preferences folder. A separate core candidate deferred the watcher and created the ordinary folder on Save. Starting with and without the folder produced the same four sections and 13 keys. |
| TextDisplayMod | The settings page rendered while the original OnGUI threw each frame on a missing GUIStyle copy constructor. A candidate made an independent native style copy and the original mod drew its label. |

The follow-up candidates in the table were exercised separately. The tagged dev.5 installer contains the fixes listed in its [third-party change record](https://github.com/Faecous/rumble-melonloader-compat/blob/v0.7.3-rumble108.2-dev.5/docs/ThirdPartyChanges.md). Screen-pointer tests used Unity’s event handlers. Physical keyboard, mouse and headset input, a second player and external devices still need separate checks.
