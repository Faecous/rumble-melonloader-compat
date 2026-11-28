"""Build disposable compatibility test DLLs. Run from an empty output directory outside the game."""
import argparse
import hashlib
import shutil
import subprocess
from pathlib import Path
from xml.etree import ElementTree as ET


def build(root, name, source, references):
    project = root / "projects" / name
    project.mkdir(parents=True)
    xml = ET.Element("Project", Sdk="Microsoft.NET.Sdk")
    properties = ET.SubElement(xml, "PropertyGroup")
    for key, value in {"TargetFramework": "net6.0", "DebugType": "none", "NuGetAudit": "false"}.items():
        ET.SubElement(properties, key).text = value
    group = ET.SubElement(xml, "ItemGroup")
    for reference in references:
        item = ET.SubElement(group, "Reference", Include=reference.stem)
        ET.SubElement(item, "HintPath").text = str(reference)
    ET.ElementTree(xml).write(project / (name + ".csproj"), encoding="utf-8")
    (project / "Component.cs").write_text(source, encoding="utf-8")
    result = subprocess.run(["dotnet", "build", "-c", "Release", "--nologo"], cwd=project,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if result.returncode:
        raise RuntimeError(result.stdout)
    return project / "bin" / "Release" / "net6.0" / (name + ".dll")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", type=Path, help="RUMBLE with the compatibility kit installed")
    parser.add_argument("output", type=Path, help="New or empty test directory")
    parser.add_argument("--rmapi", type=Path, help="Also build the optional-type RPC discovery fixture against this RMAPI DLL")
    args = parser.parse_args()
    game, root = args.game.resolve(), args.output.resolve()
    if root.is_relative_to(game) or (root.exists() and any(root.iterdir())):
        parser.error("Choose a new or empty directory outside the game.")
    net = game / "MelonLoader" / "net6"
    bindings = game / "MelonLoader" / "Il2CppAssemblies"
    loader = net / "MelonLoader.dll"
    shared = build(root, "FixtureMissingFeature", "public class MissingFeature { public static void Run() {} }", [])
    # Only published mod entries go into payload. The intentionally absent reference stays in projects.
    mods = root / "payload" / "Mods"
    plugins = root / "payload" / "Plugins"
    mods.mkdir(parents=True)
    plugins.mkdir()
    interop = [net / "Il2CppInterop.Runtime.dll", bindings / "UnityEngine.CoreModule.dll", bindings / "Il2Cppmscorlib.dll"]

    def entry(name, body="", components="", attributes="", references=(), plugin=False, extra_source=""):
        code = ("using System;\nusing MelonLoader;\n"
                f'[assembly: MelonInfo(typeof({name}.Entry), "{name}", "1.0.0", "Loader tests")]\n'
                f'{attributes}\nnamespace {name} {{\n'
                f'public class Entry : {"MelonPlugin" if plugin else "MelonMod"} {{ {body} }}\n'
                f'{components}\n}}\n{extra_source}\n')
        dll = build(root, name, code, [loader, *references])
        return Path(shutil.copy2(dll, plugins if plugin else mods))

    witness = entry("IsolationWitness", """
        bool seen;
        public override void OnInitializeMelon() {
            using var hash = System.Security.Cryptography.SHA256.Create();
            using var file = System.IO.File.OpenRead(typeof(MelonMod).Assembly.Location);
            LoggerInstance.Msg("Initialized on core " + Convert.ToHexString(hash.ComputeHash(file)));
        }
        public override void OnUpdate() {
            if (seen) return;
            seen = true;
            LoggerInstance.Msg("Healthy mod received a game frame.");
        }""")
    entry("BadConstructor", "public Entry() { MissingFeature.Run(); }", references=[shared])
    entry("BadEarly", 'public override void OnEarlyInitializeMelon() { throw new InvalidOperationException("Unsupported test settings."); }')
    broken = entry("BadInit", 'public override void OnInitializeMelon() { MissingFeature.Run(); LoggerInstance.Msg("Recovered initialization."); }', references=[shared])
    entry("BadLate", 'public override void OnLateInitializeMelon() { MissingFeature.Run(); LoggerInstance.Msg("Recovered late initialization."); }', references=[shared])
    entry("BadUpdate", '''bool seen; public override void OnUpdate() {
        if (seen) return; MissingFeature.Run(); seen = true; LoggerInstance.Msg("Recovered update."); }''', references=[shared])
    entry("BadPlugin", 'public override void OnPreModsLoaded() { MissingFeature.Run(); LoggerInstance.Msg("Recovered plugin."); }', references=[shared], plugin=True)
    entry("BadGraph", attributes='[assembly: MelonAdditionalDependencies("incomplete, Version=bad")]')
    entry("RequiredConsumer", 'public override void OnLateInitializeMelon() { LoggerInstance.Msg("Required consumer still running."); }',
          attributes='[assembly: MelonAdditionalDependencies("BadInit")]')
    entry("OptionalConsumer", 'public override void OnLateInitializeMelon() { LoggerInstance.Msg("Optional consumer still running."); }',
          "public static class OptionalCode { public static void Use(BadInit.Entry value) { MissingFeature.Run(); } }",
          '[assembly: MelonOptionalDependencies("BadInit", "FixtureMissingFeature")]', [broken, shared])
    # Optional references still order available providers first. Only required edges carry a conflict.
    provider = entry("ConflictProvider", 'public override void OnEarlyInitializeMelon() { LoggerInstance.Msg("Conflict provider ran."); }')
    entry("ConflictingMod", attributes='[assembly: MelonIncompatibleAssemblies("ConflictProvider")]')
    api = "public static class Integration { public static void Use(ConflictProvider.Entry value) {} }"
    entry("OptionalConflictConsumer", 'public override void OnLateInitializeMelon() { LoggerInstance.Msg("Optional conflict consumer ran."); }',
          api, '[assembly: MelonOptionalDependencies("ConflictProvider")]', [provider])
    entry("RequiredConflictConsumer", 'public override void OnEarlyInitializeMelon() { LoggerInstance.Msg("Required conflict consumer ran."); }',
          api, '[assembly: MelonOptionalDependencies("ConflictProvider")][assembly: MelonAdditionalDependencies("ConflictProvider")]', [provider])

    # Compile against a forward reference so both final DLLs can refer to one another.
    forward = build(root / "forward", "CycleSecond", "namespace CycleSecond { public class Entry {} }", [])
    first = entry("CycleFirst", 'public override void OnEarlyInitializeMelon() { LoggerInstance.Msg("Optional cycle first ran."); }',
                  "public class Integration { public void Use(CycleSecond.Entry value) {} }",
                  '[assembly: MelonOptionalDependencies("CycleSecond")]', [forward])
    entry("CycleSecond", 'public override void OnEarlyInitializeMelon() { LoggerInstance.Msg("Required cycle second ran."); }',
          "public class Integration { public void Use(CycleFirst.Entry value) {} }", references=[first])
    if args.rmapi:
        entry("OptionalRpcTypes", components="""
            public class OptionalAdapter : MissingFeature {}
            public class AvailableRpc {
                [RumbleModdingAPI.RMAPI.PhotonRPCs.PunRPC] public void OptionalDependencyRpcWitness() {}
            }""", attributes='[assembly: MelonOptionalDependencies("FixtureMissingFeature")]',
              references=[shared, args.rmapi.resolve()])
    entry("PlainNativeFailure", components="[RegisterTypeInIl2Cpp] public class WrongBase {}")
    entry("InterfaceNativeFailure", components="[RegisterTypeInIl2CppWithInterfaces] public class WrongBase {}")
    for name, attribute, member in (
        ("MissingInterfaceField", "RegisterTypeInIl2CppWithInterfaces", "public MissingFeature missing;"),
        ("MissingNativeMethod", "RegisterTypeInIl2Cpp", "public MissingFeature Needed() => null;"),
    ):
        component = (f"[{attribute}] public class NativePart : UnityEngine.MonoBehaviour {{ "
                     f"public NativePart(IntPtr pointer) : base(pointer) {{}} {member} }}")
        if name == "MissingNativeMethod":
            entry(name, references=[shared, *interop], extra_source="namespace RecoveryCheck { " + component + " }")
        else:
            entry(name, components=component, references=[shared, *interop])
    entry("ZZRecoveredType", references=interop, extra_source="""
        namespace RecoveryCheck {
            [RegisterTypeInIl2Cpp] public class NativePart : UnityEngine.MonoBehaviour {
                public NativePart(IntPtr pointer) : base(pointer) {}
            }
        }""")
    (mods / "UnreadableMod.dll").write_bytes(b"Incomplete DLL header for loader regression test")
    print(f"Built {len(list(mods.glob('*.dll')))} mod files and one plugin. Witness SHA-256 {hashlib.sha256(witness.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
