# RUMBLE 0.6 Steam patch

Dev.18.1 removes the patcher’s XR input check from LoaderSkipper. To upgrade, close the game, extract the new kit into a fresh folder, run its installer once and relaunch. LoaderSkipper controls when it requests the Gym, including when the headset is disconnected. When a local hand has missing input bindings, the patcher skips its hand-presence read for that call.

This patcher supports the full version of RUMBLE only. If Steam has both editions installed, the installer selects the full game. For a manual installation, choose the folder opened by **Manage → Browse local files** on the full game's Steam library entry.

Close RUMBLE, extract this ZIP and double-click **Install RUMBLE Patch.cmd**. When the installer says **Installed**, close it and play RUMBLE through Steam. The extracted folder can then be removed.

Keep installing mods as you do today. Steam uses the same game folder, and each mod continues to read and write its usual files.

Requires Windows x64, Steam RUMBLE on Unity `6000.6.6f1` or `6000.6.11f1` with IL2CPP metadata `108`, MelonLoader `0.7.3` x64 and the .NET 6 x64 runtime. The installer uses Windows PowerShell already included with Windows.

If a mod fails to load, the console and `MelonLoader/Latest.log` name the component and the missing DLL or other cause. RUMBLE continues with the compatible mods.

The patch builds the game's bindings and repairs stale bindings on later launches. When Explorer is enabled, the loader checks both Explorer and UniverseLib. If a mod manager links a folder containing an older copy, the loader uses its verified repair copy for that launch. The installer also repairs supported UiF 0.10.3 and RumbleModUI 2.1.2 builds. All rollback files live in **backups for rollback** inside your RUMBLE folder. [Files and rollback](docs/Installation.md) · [Source and credits](SOURCES.md)
