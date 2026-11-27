# Automatic binding rebuild on RUMBLE 0.6

MelonLoader 0.7.3 regenerated the bindings on launch with the public libraries on Windows x64. The game was Steam build `26953873`, Unity `6000.6.6f1`, IL2CPP metadata `108`. The dev.2 launcher pinned the two game-file hashes to this build. Dev.3 keeps the Unity and metadata requirements, uses the current game files on first setup and hands subsequent rebuilds to MelonLoader. A future build still needs a gameplay test. [Launcher](https://github.com/Faecous/rumble-melonloader-compat/blob/v0.7.3-rumble108.2-dev.3/Compatibility/TestKit/Start-RumbleTest.ps1) · [MelonLoader's hash check](https://github.com/LavaGang/MelonLoader/blob/v0.7.3/Dependencies/Il2CppAssemblyGenerator/Core.cs#L90-L104)

## Live tests on November 27, 2026

Each row is a separate Steam launch on the same PC. All three used the same unmodified MelonLoader assembly-generator module, Cpp2IL development build `1743`, matching reader plugin, native game files and Unity reference assemblies. The standalone CLI was idle throughout these launches.

| Il2CppInterop libraries | Starting binding cache | Old files the loader deleted | Files the loader generated and installed |
| --- | --- | ---: | ---: |
| Stock MelonLoader bundle, generator `1.5.1-ci.845` | Empty output folders, empty recorded hash | 0 | 181 DLLs + 2 databases |
| Released patch, generator `1.5.3` | Empty output folders, empty recorded hash | 0 | 181 DLLs + 2 databases |
| Stock MelonLoader bundle, generator `1.5.1-ci.845` | 172 files and the recorded hash from the previous native build | 172 | 181 DLLs + 2 databases |

For the empty cases, a create, overwrite and delete test succeeded in both the generator's temporary output folder and the final `MelonLoader/Il2CppAssemblies` folder. For the populated case, all 172 copied files could be opened for writing before launch. MelonLoader deleted every name on its old list. In every case the new cache contained the actual SHA-512 of the current game, and its 183 recorded filenames matched the files on disk and the names produced by the standalone CLI. [Test inputs and results](evidence/automatic-bindings-26953873.json)

The initial investigation recorded a `NullReferenceException` in `AssemblyRewriteContext.RewriteTypeRef` during pass 18. These runs did not reproduce it. In MelonLoader 0.7.3 the generator must return successfully before the loader removes old files from the final bindings folder. The original failure's cause is still unknown. These tests show that manual deletion was unnecessary for a writable prior cache on this PC. [MelonLoader's generation and cleanup order](https://github.com/LavaGang/MelonLoader/blob/v0.7.3/Dependencies/Il2CppAssemblyGenerator/Core.cs#L106-L131)

After generation, the stock runtime logged `No Support Module Loaded!` in both tests. The patched runtime loaded its IL2CPP support module. [Runtime change log](ThirdPartyChanges.md)

## Dev.3 launcher verification

The Windows launcher started Steam with a profile containing the previous 172 bindings and its old game hash. On that launch MelonLoader deleted 172 files, installed 183, and UnityExplorer 4.13.1 initialized in the Gym. On a second launch the same profile reached the Gym with zero files regenerated. In both sessions the four loaded patch DLLs matched the release hashes. [Recorded results](evidence/automatic-bindings-26953873.json)

An offline test changed the SHA-512 of a disposable copy of `GameAssembly.dll` by appending test bytes. This exercised a new fingerprint with known game code. The launcher generated 183 files, then refreshed the same profile when pointed back at the real game. Its mod folders, settings and logs retained their test files. Separate checks detected a changed metadata fingerprint and a missing wrapper with an unchanged native hash. A metadata header reporting version 109 was rejected before profile setup.
