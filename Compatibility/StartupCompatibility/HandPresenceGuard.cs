using HarmonyLib;
using Il2CppRUMBLE.Input;
using Il2CppRUMBLE.Players;
using Il2CppRUMBLE.Players.Subsystems;
using Hand = Il2CppRUMBLE.Input.InputManager.Hand;
using HandPresenceInput = Il2CppRUMBLE.Players.Subsystems.PlayerHandPresence.HandPresenceInput;

namespace RumbleStartupCompatibility;

internal static class HandPresenceGuard
{
    internal static void Install(Action<string> log)
    {
        var read = AccessTools.DeclaredMethod(typeof(PlayerHandPresence),
            nameof(PlayerHandPresence.GetHandPresenceInputForHand), new[] { typeof(Hand), typeof(bool) });
        var prefix = AccessTools.DeclaredMethod(typeof(HandPresenceGuard), nameof(BeforeRead));
        if (HarmonyLib.Harmony.GetPatchInfo(read)?.Prefixes.Any(p => p.PatchMethod == prefix) == true) return;
        new HarmonyLib.Harmony("rumble.compatibility.handpresence.input").Patch(read, prefix: new HarmonyMethod(prefix));
        log("Installed the local hand-presence check for missing input bindings.");
    }

    private static bool BeforeRead(PlayerHandPresence __instance, Hand __0, ref HandPresenceInput __result)
    {
        // Remote hands read replicated poses. Only the local path dereferences input actions.
        var player = __instance.ParentController;
        if (player == null || player.ControllerType != ControllerType.Local) return true;
        if (__0 != Hand.Left && __0 != Hand.Right) return true;

        var input = InputManager.instance;
        if (input != null && input.xrInputActionsMapAsset != null)
        {
            bool bound = __0 == Hand.Left
                ? input.LeftHandPresenceGripInputAction != null && input.LeftHandPresenceIndexInputAction != null
                    && input.LeftHandPresenceThumbInputAction != null
                : input.RightHandPresenceGripInputAction != null && input.RightHandPresenceIndexInputAction != null
                    && input.RightHandPresenceThumbInputAction != null;
            if (bound) return true;
        }

        __result = default;
        return false;
    }
}
