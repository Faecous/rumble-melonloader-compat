"""Check a MelonLoader log from the RUMBLE failure-isolation regression cases."""
import argparse
from pathlib import Path


def check(log, case):
    text = log.read_text(encoding="utf-8-sig", errors="replace")
    lines = text.splitlines()
    if "Failed to start MelonLoader" in text or "Healthy mod received a game frame." not in text:
        raise AssertionError("A healthy mod must receive a game frame after loader startup.")

    def diagnostic(dll, component, reason):
        entries = [line for line in lines if f"Disabled {dll} for this session." in line]
        if len(entries) != 1 or component not in entries[0] or reason not in entries[0]:
            raise AssertionError(f"Expected one diagnostic naming {dll}, {component} and {reason}: {entries}")
        return entries[0].split("[ERROR] ", 1)[-1]

    if case == "static-liv":
        return [diagnostic("StaticLIVCamera.dll", "StaticLIVCamera.CustomLIVCamera", "Missing DLL 'Il2CppLIV.dll'.")]
    if case == "arenas":
        return [
            diagnostic("RumbleModdingFramework.dll", "RumbleModdingFramework.GetPlayerRefScript", "Missing DLL 'RUMBLE.Runtime.dll'."),
            diagnostic("CustomArenas.dll", "Required mod 'RumbleModdingFramework.dll'", "Missing DLL 'RUMBLE.Runtime.dll'."),
        ]
    if case == "recovered":
        for message in ("Recovered plugin.", "Recovered initialization.", "Recovered late initialization.",
                        "Recovered update.", "Required consumer still running.", "Optional consumer still running."):
            if message not in text:
                raise AssertionError(message)
        if "Disabled " in "\n".join(line for line in lines if "[ERROR]" in line):
            raise AssertionError("A repaired mod was disabled.")
        return []

    missing = "Missing DLL 'FixtureMissingFeature.dll'."
    errors = []
    for name, phase in (("BadConstructor", "mod entry loading"), ("BadEarly", "OnEarlyInitializeMelon"),
                        ("BadPlugin", "OnPreModsLoaded"), ("BadInit", "OnInitializeMelon"),
                        ("BadLate", "OnLateInitializeMelon"), ("BadUpdate", "OnUpdate"),
                        ("BadGraph", "dependency discovery")):
        reason = {"BadEarly": "Unsupported test settings.", "BadGraph": "assembly name"}.get(name, missing)
        line = diagnostic(name + ".dll", name + ".Entry", reason)
        if phase not in line:
            raise AssertionError(line)
        errors.append(line)
    for name, component, reason in (
        ("RequiredConsumer", "Required mod 'BadInit.dll'", missing),
        ("MissingInterfaceField", "MissingInterfaceField.NativePart", missing),
        ("MissingNativeMethod", "RecoveryCheck.NativePart", missing),
        ("PlainNativeFailure", "PlainNativeFailure.WrongBase", "does not inherit"),
        ("InterfaceNativeFailure", "InterfaceNativeFailure.WrongBase", "interfaces cannot be empty"),
    ):
        errors.append(diagnostic(name + ".dll", component, reason))
    corrupt = [line for line in lines if "Skipped UnreadableMod.dll" in line]
    if len(corrupt) != 1 or "DLL headers" not in corrupt[0]:
        raise AssertionError(corrupt)
    errors.append(corrupt[0].split("[ERROR] ", 1)[-1])
    for message in ("Optional consumer still running.", "Registered mono type RecoveryCheck.NativePart in il2cpp domain"):
        if message not in text:
            raise AssertionError(message)
    if text.index("Registered mono type RecoveryCheck.NativePart") < text.index("Disabled MissingNativeMethod.dll"):
        raise AssertionError("The valid native component must register after its namesake failed.")
    if "Disabled OptionalConsumer.dll" in text or "Required consumer still running." in text:
        raise AssertionError("Required and optional consumers were handled incorrectly.")
    return errors


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=["static-liv", "arenas", "lifecycle", "recovered"])
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    observations = check(args.log, args.case)
    print(f"{args.case} passed with {len(observations)} expected diagnostics.")
