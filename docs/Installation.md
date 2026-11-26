# Running the test kit

Use Steam RUMBLE 0.6, build `26953873`, with MelonLoader 0.7.3 x64 and the x64 .NET 6 runtime. The small kit downloads the metadata reader on first setup. The larger kit includes the same reader. Both generate the bindings on your PC using the published NuGet generator and the matching Unity references. [MelonLoader 0.7.3](https://github.com/LavaGang/MelonLoader/releases/tag/v0.7.3) · [.NET 6 runtime](https://dotnet.microsoft.com/en-us/download/dotnet/6.0)

## Separate test profile

Extract the ZIP and run **Start RUMBLE Test.cmd**. It prepares the profile once and passes its location to Steam for that launch. The profile has its own `Mods`, `Plugins`, `UserData`, `UserLibs` and `MelonLoader/Latest.log`. The only mod it can copy on setup is the public RUMBLE UnityExplorer DLL, if already installed. RUMBLE's own saves and settings are shared. Launch normally through Steam to use your regular profile.

Run `Start RUMBLE Test.cmd -PrepareOnly` to prepare the files and print the profile path without starting the game.

## Normal Steam installation

The patch also reached the Gym from the normal game directory. To use this route, close RUMBLE and run the following in PowerShell 7.2 or later from the extracted kit. Substitute your game path and the profile path printed above. The target needs an initialized MelonLoader 0.7.3 generator configuration.

```powershell
.\Compatibility\Install-Rumble06Profile.ps1 -GameRoot 'D:\SteamLibrary\steamapps\common\RUMBLE' -ProfileRoot 'C:\path\to\profile'
```

This updates loader dependencies, configuration and generated bindings. In either mode, the kit installs the UniverseLib fix when the destination uses UnityExplorer or you pass `-IncludeUniverseLib`. For another UniverseLib-dependent mod, pass that switch both when preparing the profile and when installing it into the game. The in-place installer backs up files it replaces and prints the backup location. To undo it, close RUMBLE and run the same script with `-GameRoot` and `-RestoreBackup 'C:\path\to\backup'`. [Installer and file list](../Compatibility/Install-Rumble06Profile.ps1)

The tested platform is **Windows x64**. The launcher uses the Windows Steam registry and a Windows x64 Cpp2IL reader. Linux and Steam Proton still need a tested launch and dependency setup.
