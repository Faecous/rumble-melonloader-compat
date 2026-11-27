# RumbleModUI 2.1.2 on RUMBLE 0.6

Baumritter’s RumbleModUI provides a shared settings menu for its consumer mods. This optional repair applies to the official 2.1.2 DLL at `Mods/ModUI.dll`. [Upstream package](https://thunderstore.io/c/rumble/p/Baumritter/RumbleModUI/v/2.1.2/)

## Third-party change record

In RUMBLE 0.6 the persistent `Game Instance/UI` screen canvas is inactive when the local player spawns in the Gym. The stock provider calls `GameObject.Find("Game Instance/UI")` and then dereferences the missing result in `RumbleModUI.UI.InitUI` at IL_0184. The partially created window has no parent or RectTransform.

The repair replaces the lookup call at IL_0018. It retains the ordinary active-parent lookup. When the expected inactive screen-space overlay is present, it places ModUI’s windows on a dedicated overlay under the persistent game root. When the menu is visible and Unity has no active EventSystem, the provider’s existing update callback enables an input system for the menu. It disables that system when the menu closes or another active EventSystem appears. The game’s original UI stays inactive.

The transform adds one internal type, two methods and three fields. The two existing methods with modified instructions are `RumbleModUI.UI.InitUI` and `RumbleModUI.RumbleModUIClass.OnUpdate`. The provider retains its original assembly identity, 392 existing methods, Melon registration attributes and three embedded UI images. Original consumer binaries continue to call their existing ModUI APIs.

| File | SHA-256 |
|---|---|
| Public `ModUI.dll` 2.1.2 | `A331CEA6049D190C92CA6717536347F95BAF125B9D34D671798EEE6B06D3D01B` |
| Repaired `ModUI.dll` | `4C57596BA880B9B7CB29AE1D540FC9B6D45C892A7EDD91DA62FAB517F7B8D406` |
| Installer delta | `4635C37DEB34C162FFFF8D964EAF4DA96594707B311F0135AC244911F2668DAF` |

## Rebuild

The verified Windows build used .NET SDK 9.0.318, the current 0.6 generated wrappers (including Unity.InputSystem 1.20.1), and MelonLoader’s Mono.Cecil 0.11.6. An existing stock DLL can be supplied via `-StockModUI`; the default is the current game’s `Mods/ModUI.dll`. Use an empty output directory. The script verifies the exact stock and output hashes.

```powershell
.\Build-RumbleModUI.ps1 -GameRoot 'D:\Games\RUMBLE' -OutputDirectory 'D:\Build\ModUI'
py -3 ..\UiFramework\make-delta.py 'D:\Games\RUMBLE\Mods\ModUI.dll' 'D:\Build\ModUI\ModUI.dll' 'D:\Build\ModUI\ModUI-2.1.2-screen-overlay.delta.json'
```

## Verification

Independent source and output directories produced identical repaired bytes. In a native 0.6 Gym with the original RumblePhotoAlbum 1.3.2 consumer, the provider initialized and its nine-child menu opened. The original game UI stayed inactive. The ordinary mod dropdown showed three options including PhotoAlbum. An EventSystem with InputSystemUIInputModule returned three raycast hits at the selector. Dispatch through Unity’s pointer-click handler expanded the dropdown. Closing the window deactivated the fallback and restored the initial EventSystem state.

This exercise covered Gym menu construction, selection control interaction and closure. Physical VR controller input, multiplayer scene transitions and a competing input system appearing mid-session were outside this test. An independent network timeout occurred in the upstream update check under the test’s network fence.
