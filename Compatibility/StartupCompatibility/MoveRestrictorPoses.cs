using System.Reflection;
using System.Reflection.Emit;
using HarmonyLib;
using Il2CppRUMBLE.Players.Subsystems;
using MelonLoader;
using HarmonyPatcher = HarmonyLib.Harmony;

namespace RumbleStartupCompatibility;

internal static class MoveRestrictorPoses
{
    internal static void Install(Assembly assembly, HarmonyPatcher harmony, Action<string> log)
    {
        var owner = assembly.GetType("MoveRestrictor.Main", throwOnError: true)!;
        var apply = AccessTools.DeclaredMethod(owner, "ChangeAvailableMoveSets", new[] { typeof(PlayerPoseSystem) });
        if (apply == null || !apply.IsStatic || apply.ReturnType != typeof(void))
            throw new MissingMethodException(owner.FullName, "ChangeAvailableMoveSets");
        var rewrite = AccessTools.DeclaredMethod(typeof(MoveRestrictorPoses), nameof(ApplyAllSelections));
        if (HarmonyPatcher.GetPatchInfo(apply)?.Transpilers.Any(p => p.PatchMethod == rewrite) == true) return;
        harmony.Patch(apply, transpiler: new HarmonyMethod(rewrite));
        log("Installed MoveRestrictor 2.3.1 pose selection and restoration.");
    }

    private static IEnumerable<CodeInstruction> ApplyAllSelections(IEnumerable<CodeInstruction> instructions, MethodBase original, ILGenerator generator)
    {
        var code = instructions.ToList();
        var preferences = original.Module.Assembly.GetType("MoveRestrictor.Preferences", throwOnError: true)!;
        var enabled = AccessTools.DeclaredField(preferences, "PrefEnabled");
        var sprint = AccessTools.DeclaredField(preferences, "PrefSprintBlocked");
        var getValue = AccessTools.PropertyGetter(typeof(MelonPreferences_Entry<bool>), "Value");
        var getPoses = AccessTools.PropertyGetter(typeof(PlayerPoseSystem), "currentInputPoses");
        var contains = AccessTools.Method(typeof(List<string>), nameof(List<string>.Contains), new[] { typeof(string) });
        int start = code.FindIndex(i => i.LoadsField(sprint));
        int getList = code.FindIndex(i => i.Calls(getPoses));
        int[] membership = Enumerable.Range(0, code.Count).Where(i => code[i].Calls(contains)).ToArray();
        int[] removal = Enumerable.Range(0, code.Count).Where(i =>
            code[i].opcode == OpCodes.Callvirt && code[i].operand is MethodInfo m && m.Name == "RemoveAt"
            && m.GetParameters().Length == 1 && m.GetParameters()[0].ParameterType == typeof(int)).ToArray();
        if (enabled == null || enabled.FieldType != typeof(MelonPreferences_Entry<bool>) || start <= 0
            || !code[start + 1].Calls(getValue) || getList <= start || code[getList - 1].opcode != OpCodes.Ldarg_0
            || membership.Length != 2 || removal.Length != 2
            || !(getList < membership[0] && membership[0] < removal[0] && removal[0] < membership[1] && membership[1] < removal[1]))
            throw new InvalidOperationException("MoveRestrictor's restriction checks have changed.");

        foreach (int check in membership)
            if (code[check + 3].opcode != OpCodes.Brfalse && code[check + 3].opcode != OpCodes.Brfalse_S)
                throw new InvalidOperationException("MoveRestrictor's pose membership branch has changed.");
        foreach (int remove in removal)
            if (code[remove + 3].opcode != OpCodes.Ldc_I4_1 || code[remove + 4].opcode != OpCodes.Sub
                || (code[remove + 6].opcode != OpCodes.Br && code[remove + 6].opcode != OpCodes.Br_S))
                throw new InvalidOperationException("MoveRestrictor's pose loop has changed.");

        // A stored pose returns only when it no longer appears among the blocked pose names.
        code[membership[1] + 3].opcode = OpCodes.Brtrue;
        // Both loops already decrement their index after a removal. Let their normal increment and condition run.
        foreach (int remove in removal)
        {
            code[remove + 6].opcode = OpCodes.Nop;
            code[remove + 6].operand = null;
        }

        // Turning the mod off leaves its saved individual selections alone and restores every pose it holds.
        Label scan = generator.DefineLabel();
        code[getList - 1].labels.Add(scan);
        var readEnabled = new CodeInstruction(OpCodes.Ldsfld, enabled);
        readEnabled.labels.AddRange(code[start].labels);
        code[start].labels.Clear();
        code.InsertRange(start, new [] { readEnabled, new CodeInstruction(OpCodes.Callvirt, getValue), new CodeInstruction(OpCodes.Brfalse, scan) });
        return code;
    }
}

