using System.Reflection;
using System.Reflection.Emit;
using HarmonyLib;
using MelonLoader;
using HarmonyPatcher = HarmonyLib.Harmony;

namespace RumbleStartupCompatibility;

internal static class GrassEnablerSave
{
    internal static void Install(Assembly assembly, HarmonyPatcher harmony, Action<string> log)
    {
        var owner = assembly.GetType("GrassEnabler.Main", throwOnError: true)!;
        var save = AccessTools.DeclaredMethod(owner, "Save", Type.EmptyTypes);
        if (save == null || save.IsStatic || save.ReturnType != typeof(void)) throw new MissingMethodException(owner.FullName, "Save");
        var rewrite = AccessTools.DeclaredMethod(typeof(GrassEnablerSave), nameof(SkipAbsentFlatLandPreference));
        if (HarmonyPatcher.GetPatchInfo(save)?.Transpilers.Any(p => p.PatchMethod == rewrite) == true) return;
        harmony.Patch(save, transpiler: new HarmonyMethod(rewrite));
        log("Installed the optional FlatLand preference check for GrassEnabler 3.2.1.");
    }

    private static IEnumerable<CodeInstruction> SkipAbsentFlatLandPreference(IEnumerable<CodeInstruction> instructions, MethodBase original)
    {
        var prefs = original.Module.Assembly.GetType("GrassEnabler.Preferences", throwOnError: true)!;
        var optional = AccessTools.DeclaredField(prefs, "PrefFlatLandCount");
        var isChanged = AccessTools.DeclaredMethod(prefs, "IsPrefChanged", new[] { typeof(MelonPreferences_Entry) });
        var code = instructions.ToList();
        int index = code.FindIndex(op => op.opcode == OpCodes.Ldsfld && Equals(op.operand, optional));
        if (index < 0 || index + 2 >= code.Count || !code[index + 1].Calls(isChanged) ||
            (code[index + 2].opcode != OpCodes.Brfalse && code[index + 2].opcode != OpCodes.Brfalse_S) ||
            code[index + 2].operand is not Label unchanged)
            throw new InvalidOperationException("GrassEnabler's FlatLand preference comparison has changed.");

        // The original load carries branch labels. A null preference takes the same branch as an unchanged one.
        code.InsertRange(index + 1, new[] { new CodeInstruction(OpCodes.Brfalse, unchanged), new CodeInstruction(OpCodes.Ldsfld, optional) });
        return code;
    }
}
