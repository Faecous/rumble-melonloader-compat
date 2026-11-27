# Install for Steam

Close RUMBLE. Extract the kit and double-click **Install RUMBLE Patch.cmd** once. Wait for **Installed**, then open RUMBLE with Steam's **Play** button or your usual Steam shortcut. You can remove the extracted kit. No Steam launch options are required.

Both kits install the same files. The larger ZIP includes the Cpp2IL reader. The small ZIP downloads it on first setup. Prerequisites are Windows x64, MelonLoader 0.7.3 x64 and the .NET 6 x64 runtime. This release targets Unity `6000.6.6f1` and IL2CPP metadata `108`. [Official MelonLoader](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) · [.NET 6 runtime](https://dotnet.microsoft.com/en-us/download/dotnet/6.0)

The installer finds RUMBLE in your Steam libraries, prepares the C# bindings in a temporary folder and installs them into the game. It updates the loader runtime, the assembly-generator module, its reader, reference assemblies and configuration. Steam then runs the installed generator inside the game process. It checks the native game hash, the metadata fingerprint and the recorded binding files on each launch.

Steam starts RUMBLE with its normal game directory. Each mod controls where it stores its own files, including paths it resolves relative to the game. Continue using the same mod manager, folders and preferences after installing the patch.

The installer recognizes three optional releases by SHA-256. It upgrades the official RUMBLE UnityExplorer 4.13.1 and known previous patch builds, including their matching UniverseLib. Dev.9 repairs the scene browser, component inspection and material preview. It also restores screen input, numeric editing and older custom controls in UiF 0.10.3 and repairs the Gym settings window in RumbleModUI 2.1.2. If you add or reinstall one of those original DLLs later, run the installer once to apply its repair. [Exact changes and hashes](ThirdPartyChanges.md)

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
