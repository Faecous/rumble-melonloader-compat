using System;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Reflection.Emit;
using HarmonyLib;
using HarmonyPatcher = HarmonyLib.Harmony;
using UnityEngine;

namespace RumbleStartupCompatibility;

internal static class RmapiGymCompatibility
{
    private const string Tutorial = "RumbleModdingAPI.RMAPI.GameObjects+Gym+TUTORIAL+";
    private const string World = Tutorial + "Worldtutorials";
    private const string Static = Tutorial + "Statictutorials";
    private const string Guide = Static + "+RUMBLEStarterGuide";
    private const string Previous = Guide + "+PreviousPageButton";
    private const string Next = Guide + "+NextPageButton";

    // Each row describes one stock GetGameObject call to Transform.GetChild.
    private static readonly Dictionary<string, (int Index, string Name)> Children = new()
    {
        [World] = (0, "World tutorials"),
        [World + "+ToolTips"] = (0, "ToolTips"),
        [World + "+CombatCarvings"] = (1, "Combat Carvings"),
        [Static] = (1, "World tutorials"),
        [Static + "+Measure"] = (0, "Measure"),
        [Guide] = (1, "RUMBLE Starter Guide"),
        [Previous] = (0, "Previous Page Button"),
        [Previous + "+ButtonRock"] = (0, "Button Rock"),
        [Previous + "+PreviousText"] = (1, "Previous Text"),
        [Previous + "+InteractionButton1"] = (2, "InteractionButton (1)"),
        [Next] = (1, "Next Page Button"),
        [Next + "+ButtonRock"] = (0, "Button Rock"),
        [Next + "+NextText"] = (1, "Next Text"),
        [Next + "+InteractionButton"] = (2, "InteractionButton")
    };

    internal static void Install(Assembly assembly, HarmonyPatcher harmony, Action<string> log)
    {
        var rewrite = typeof(RmapiGymCompatibility).GetMethod(nameof(Rewrite), BindingFlags.Static | BindingFlags.NonPublic)!;
        var added = new List<MethodInfo>();
        try
        {
            foreach (string typeName in Children.Keys)
            {
                var getter = assembly.GetType(typeName, true)!.GetMethod("GetGameObject",
                    BindingFlags.Public | BindingFlags.Static | BindingFlags.DeclaredOnly, null, Type.EmptyTypes, null);
                if (getter?.ReturnType != typeof(GameObject)) throw new MissingMethodException(typeName, "GetGameObject");
                if (HarmonyPatcher.GetPatchInfo(getter)?.Transpilers.Any(p => p.PatchMethod == rewrite) == true) continue;
                added.Add(getter);
                harmony.Patch(getter, transpiler: new HarmonyMethod(rewrite));
            }
        }
        catch
        {
            foreach (var getter in added) harmony.Unpatch(getter, rewrite);
            throw;
        }
        if (added.Count != 0)
        {
            string? version = assembly.GetCustomAttribute<MelonLoader.MelonInfoAttribute>()?.Version;
            log($"Installed {added.Count} named Gym lookups for RMAPI {version}.");
        }
    }

    private static IEnumerable<CodeInstruction> Rewrite(IEnumerable<CodeInstruction> instructions, MethodBase original)
    {
        var code = instructions.ToList();
        var target = Children[original.DeclaringType!.FullName!];
        var getChild = typeof(Transform).GetMethod(nameof(Transform.GetChild), new[] { typeof(int) })!;
        var calls = code.Select((instruction, index) => (instruction, index))
            .Where(item => item.instruction.Calls(getChild)).ToArray();
        if (calls.Length != 1 || calls[0].index == 0 || !code[calls[0].index - 1].LoadsConstant(target.Index))
            throw new InvalidOperationException($"Unexpected child lookup in {original.DeclaringType.FullName}.");

        // Mutate the existing instruction objects so their labels and exception boundaries survive.
        var indexArgument = code[calls[0].index - 1];
        indexArgument.opcode = OpCodes.Ldstr;
        indexArgument.operand = target.Name;
        var call = calls[0].instruction;
        call.opcode = OpCodes.Call;
        call.operand = typeof(RmapiGymCompatibility).GetMethod(nameof(FindRequired), BindingFlags.Static | BindingFlags.NonPublic);
        return code;
    }

    private static Transform FindRequired(Transform parent, string name)
    {
        // Transform.Find checks direct children, including inactive scene objects.
        var child = parent.Find(name);
        if (child) return child;
        throw new InvalidOperationException($"RMAPI: '{parent.name}' has no child named '{name}'.");
    }
}
