# Running the test kit

The patch targets Steam RUMBLE, Unity `6000.6.6f1`, metadata `108`, MelonLoader `0.7.3` x64 and the x64 .NET 6 runtime. Build `26953873` was tested in game. The small kit downloads the metadata reader on first setup. The larger kit includes the same reader. [MelonLoader 0.7.3](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) · [.NET 6 runtime](https://dotnet.microsoft.com/en-us/download/dotnet/6.0)

## Separate test profile

Extract the ZIP and run **Start RUMBLE Test.cmd**. It prepares the profile once and passes its location to Steam for that launch. The profile has its own `Mods`, `Plugins`, `UserData`, `UserLibs` and `MelonLoader/Latest.log`. The only mod it can copy on setup is the public RUMBLE UnityExplorer DLL, if already installed. RUMBLE's own saves and settings are shared. Launch normally through Steam to use your regular profile.

On a later update with the same Unity version and metadata format, the launcher checks the native game hash, metadata hash and recorded binding filenames. MelonLoader regenerates stale or missing bindings on launch. Existing dev.2 profiles are reused. A different Unity version or metadata format needs a new compatibility check. [Automatic rebuild tests](AutomaticBindings.md)

`Start RUMBLE Test.cmd -PrepareOnly` prepares current bindings without launching the game. If the profile already exists, it stages the refresh in a separate run and replaces its generated bindings in place. The active profile path stays the same. The staging run holds the previous binding directories under `previous-bindings`.

## Normal Steam installation

The patch also reached the Gym from the normal game directory. To use this route, close RUMBLE and run the following in PowerShell 7.2 or later from the extracted kit. Substitute your game path and the prepared profile path. The installer creates MelonLoader’s generator configuration on first use.

```powershell
.\Compatibility\Install-Rumble06Profile.ps1 -GameRoot 'D:\SteamLibrary\steamapps\common\RUMBLE' -ProfileRoot 'C:\path\to\profile'
```

This updates loader dependencies, configuration and generated bindings. In either mode, the kit installs the UniverseLib fix when the destination uses UnityExplorer or you pass `-IncludeUniverseLib`. For another UniverseLib-dependent mod, pass that switch both when preparing the profile and when installing it into the game. The in-place installer backs up files it replaces and prints the backup location. To undo it, close RUMBLE and run the same script with `-GameRoot` and `-RestoreBackup 'C:\path\to\backup'`. [Installer and file list](../Compatibility/Install-Rumble06Profile.ps1)

After an in-place install, a normal Steam launch uses MelonLoader’s `GameAssembly.dll` hash check. If an update changes only the metadata, preparing the profile again and applying it refreshes the normal installation too.

The tested platform is **Windows x64**. The launcher uses the Windows Steam registry and a Windows x64 Cpp2IL reader. Linux and Steam Proton still need a tested launch and dependency setup.
