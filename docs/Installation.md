# Install for Steam

Close RUMBLE. Extract the kit and double-click **Install RUMBLE Patch.cmd** once. Wait for **Installed**, then open RUMBLE with Steam's **Play** button or your usual Steam shortcut. You can remove the extracted kit. No Steam launch options are required.

Both kits install the same files. The larger ZIP includes the Cpp2IL reader. The small ZIP downloads it on first setup. Prerequisites are Windows x64, MelonLoader 0.7.3 x64 and the .NET 6 x64 runtime. This release targets Unity `6000.6.6f1` and IL2CPP metadata `108`. [Official MelonLoader](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) · [.NET 6 runtime](https://dotnet.microsoft.com/en-us/download/dotnet/6.0)

The installer finds RUMBLE in your Steam libraries, prepares the C# bindings in a temporary folder and installs them into the game. It updates the loader runtime, the assembly-generator module, its reader, reference assemblies and configuration. Steam then runs the installed generator inside the game process. It checks the native game hash, the metadata fingerprint and the recorded binding files on each launch.

Steam starts RUMBLE with its normal game directory. Each mod controls where it stores its own files, including paths it resolves relative to the game. Continue using the same mod manager, folders and preferences after installing the patch.

Player mods, plugins, settings and logs stay in their regular game folders. The optional Explorer repair recognizes the upstream RUMBLE 4.13.1 DLL by SHA-256. It updates that DLL and adds or updates its matching UniverseLib dependency. The default install keeps custom Explorer and UniverseLib builds. [Exact changes and hashes](ThirdPartyChanges.md)

## Rollback

Open **backups for rollback** inside your RUMBLE game folder. Each installation has a dated subfolder containing its receipt and original files. The loader uses the `binding-cache` subfolder for recovery when an update is interrupted. The installer collects earlier backups that its receipts identify as belonging to this game. To restore an installation, close RUMBLE and use the dated folder printed by the installer.

```powershell
$game = 'D:\SteamLibrary\steamapps\common\RUMBLE'
.\Compatibility\Install-Rumble06Profile.ps1 -GameRoot $game -RestoreBackup "$game\backups for rollback\<dated folder>"
```

Restore verifies each saved file and checks for changes made since installation. If it reports a conflict, its message names the file and the saved original remains in the backup.
