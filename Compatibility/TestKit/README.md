# RUMBLE 0.6 MelonLoader patch

Windows x64 · tested on Steam build `26953873` · MelonLoader `0.7.3` · test kit `0.7.3-rumble108.2-dev.3`

Extract the ZIP, close RUMBLE and double-click **Start RUMBLE Test.cmd**. You need stock MelonLoader 0.7.3 x64 and the x64 .NET 6 runtime. On first launch it reads metadata 108 with Cpp2IL `development.1743`, regenerates the C# bindings with Il2CppInterop `1.5.3` and enables the enum injection opt-out. If you use UnityExplorer, it also installs the UniverseLib scene-root fix.

For later RUMBLE updates using Unity `6000.6.6f1` and metadata `108`, the launcher keeps the same profile and lets MelonLoader rebuild stale or missing bindings. Test mods go in that profile’s `Mods` folder. A normal Steam launch uses your regular setup. The larger ZIP includes the metadata reader.

[Normal install and rollback](docs/Installation.md) · [Source and credits](SOURCES.md) · [Public repo and verification](https://github.com/Faecous/rumble-melonloader-compat)
