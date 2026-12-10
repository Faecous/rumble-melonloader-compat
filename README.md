# RUMBLE 0.6 MelonLoader patch

This patch lets MelonLoader run C# mods on the Steam version of RUMBLE 0.6. It rebuilds the bindings that mods use to call the game after compatible updates and names missing dependencies in `MelonLoader/Latest.log`. It also repairs supported versions of UnityExplorer, UiF and RumbleModUI.

## Downloads

Dev.18.1 removes the unintended runtime wait that held LoaderSkipper at calibration without XR. LoaderSkipper can load the Gym with no active headset, controllers or input bindings. The patcher skips the local hand-presence read when the requested hand is missing its required input bindings. To update, close the game, extract the new kit into a fresh folder and rerun the installer.

Dev.18.1 supports the full Steam edition of RUMBLE on Unity 6000.6.6f1 and 6000.6.11f1. If both Steam editions are installed, it selects the full game.

| Platform | Installer ZIP | Setup and rollback |
| --- | --- | --- |
| Windows x64 | [Bundled installer](https://github.com/Faecous/rumble-melonloader-compat/releases/download/v0.7.3-rumble108.2-dev.18.1/RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.18.1-win-x64.zip) · [Small installer](https://github.com/Faecous/rumble-melonloader-compat/releases/download/v0.7.3-rumble108.2-dev.18.1/RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.18.1-win-x64-small.zip) | [Windows guide](docs/Installation.md) |
| Linux x86-64 with Steam Proton | [Download for Linux (Proton)](https://github.com/Faecous/rumble-melonloader-compat/releases/download/v0.7.3-rumble108.2-dev.18.1-linux.1/RUMBLE-MelonLoader-0.7.3-rumble108.2-dev.18.1-linux.1-proton-x64.zip) | [Linux guide](Compatibility/Proton/README.md) |

Both kits require the Windows x64 build of MelonLoader 0.7.3 in the RUMBLE folder. Close the game, extract your ZIP and run the installer once. Then press **Play** in Steam.

[Compatibility test history](docs/TestHistory.md)

Dev.16 fixes the Gym crash when ReplayMod 1.2.4 or DieHarder 2.0.17 hooks the object pool. It also fixes reflection on mod-injected component names in UnityExplorer and Photon. If you installed the privately shared dev.16, run the public installer once to pick up the pool fix. DieHarder 2.0.17 still disables its effects on RUMBLE 0.6.1 through its own version check. [Tests and changelog](docs/TestHistory.md)
