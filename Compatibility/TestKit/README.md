# RUMBLE 0.6 Steam patch

Close RUMBLE, extract this ZIP and double-click **Install RUMBLE Patch.cmd**. When the installer says **Installed**, close it and play RUMBLE through Steam. The extracted folder can then be removed.

Keep installing mods as you do today. Steam uses the same game folder, and each mod continues to read and write its usual files.

Requires Windows x64, Steam RUMBLE on Unity `6000.6.6f1` with IL2CPP metadata `108`, MelonLoader `0.7.3` x64 and the .NET 6 x64 runtime. The installer uses Windows PowerShell already included with Windows.

If a mod fails to load, the console and `MelonLoader/Latest.log` name the component and the missing DLL or other cause. RUMBLE continues with the compatible mods.

The patch builds the game's bindings and repairs stale bindings on later launches. It also repairs the supported versions of UnityExplorer, UiF and RumbleModUI when installed. All rollback files live in **backups for rollback** inside your RUMBLE folder. [Files and rollback](docs/Installation.md) · [Source and credits](SOURCES.md)
