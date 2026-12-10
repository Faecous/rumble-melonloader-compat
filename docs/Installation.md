# Install for Steam

Dev.18.1 removes the patcher’s XR input check from LoaderSkipper. To upgrade, close the game, extract the new kit into a fresh folder, run its installer once and relaunch. LoaderSkipper controls when it requests the Gym, including when the headset is disconnected. When a local hand has missing input bindings, the patcher skips its hand-presence read for that call.

The dev.18.1 installer supports the full Steam edition of RUMBLE on Unity 6000.6.6f1 and 6000.6.11f1. It checks the selected installation before preparing any files. If Steam has both editions installed, it selects the full game. For a manual selection, open the full game's **Manage → Browse local files** in Steam and use that folder.

Close RUMBLE. Extract the kit and double-click **Install RUMBLE Patch.cmd** once. Wait for **Installed**, then open RUMBLE with Steam's **Play** button or your usual Steam shortcut. You can remove the extracted kit. No Steam launch options are required.

Both kits install the same files. The larger ZIP includes the Cpp2IL reader. The small ZIP downloads it on first setup. Prerequisites are Windows x64, MelonLoader 0.7.3 x64 and the .NET 6 x64 runtime. This release targets Unity `6000.6.6f1` and IL2CPP metadata `108`. [Official MelonLoader](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) Â· [.NET 6 runtime](https://dotnet.microsoft.com/en-us/download/dotnet/6.0)

The installer finds RUMBLE in your Steam libraries, prepares the C# bindings in a temporary folder and installs them into the game. It updates the loader runtime, the assembly-generator module, its reader, reference assemblies and configuration. Steam then runs the installed generator inside the game process. It checks the native game hash, the metadata fingerprint and the recorded binding files on each launch.

Steam starts RUMBLE with its normal game directory. Each mod controls where it stores its own files, including paths it resolves relative to the game. Continue using the same mod manager, folders and preferences after installing the patch.

With Explorer installed, the patch uses Blank's RUMBLE fork and its matching UniverseLib. It checks the enabled Explorer and its library on startup. It backs up and repairs stale DLLs in ordinary folders. If a stale DLL belongs to a linked mod-manager folder, the loader selects its verified copy from `MelonLoader/Dependencies/RumbleExplorer` for that launch. The log prints both selected paths. The mod manager retains ownership of its files and whether Explorer is enabled.

A fresh or interrupted stock MelonLoader installation can leave a short generator `Config.cfg`. The installer fills in the binding fingerprints and file list from the game it just read. It preserves existing dumper settings and other configuration tables. The installation receipt records the original file for rollback.

UiF 0.10.3 and RumbleModUI 2.1.2 get their menu repairs when the installer recognizes their DLLs. If you install those versions later, run the installer again. [Exact changes and hashes](ThirdPartyChanges.md)

## When a mod fails to load

Look for the first `Disabled` or `Skipped` line in `MelonLoader/Latest.log`. It gives the mod DLL, the component or callback that failed, and the reason. For example, StaticLIVCamera 3.0.2 needs `Il2CppLIV.dll`, a capture assembly its original component expects. A dependent mod's message identifies its disabled provider. Installing an updated compatible mod or dependency lets the loader try again on the next launch. Debug logging includes the underlying exception stack.

## Rollback

If dev.9 stopped at **Checking installed loader and binding files** with a path error under **backups for rollback**, extract dev.10 and run its installer in the usual way. At that stage dev.9 was still saving originals. Dev.10 uses shorter temporary names. For especially deep folders, the backup receipt maps a short saved filename to its original game path.

Open **backups for rollback** inside your RUMBLE game folder. Each installation has a dated subfolder containing its receipt and original files. The loader uses the `binding-cache` subfolder for recovery when an update is interrupted. The installer collects earlier backups that its receipts identify as belonging to this game. To restore an installation, close RUMBLE and use the dated folder printed by the installer.

```powershell
$game = 'D:\SteamLibrary\steamapps\common\RUMBLE'
.\Compatibility\Install-Rumble06Profile.ps1 -GameRoot $game -RestoreBackup "$game\backups for rollback\<dated folder>"
```

Restore verifies each saved file and checks for changes made since installation. If it reports a conflict, its message names the file and the saved original remains in the backup.
