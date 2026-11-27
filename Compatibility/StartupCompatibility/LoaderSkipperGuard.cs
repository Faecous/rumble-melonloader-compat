using System.Collections;
using System.Reflection;
using HarmonyLib;
using HarmonyPatcher = HarmonyLib.Harmony;
using Il2CppRUMBLE.Input;
using UnityEngine.SceneManagement;
using UnityEngine.XR;
using UnityEngine.XR.Management;

namespace RumbleStartupCompatibility;

internal static class LoaderSkipperGuard
{
    private static Action<string> log = null!;

    internal static void Install(Assembly skipper, HarmonyPatcher harmony, Action<string> logger)
    {
        var start = skipper.GetType("LoaderSkipper.main")?.GetMethod("StartGymLoad",
            BindingFlags.Public | BindingFlags.Instance, null, Type.EmptyTypes, null);
        if (start?.ReturnType != typeof(IEnumerator))
            throw new MissingMethodException("LoaderSkipper.main", "StartGymLoad");

        log = logger;
        var postfix = typeof(LoaderSkipperGuard).GetMethod(nameof(GuardStartup), BindingFlags.Static | BindingFlags.NonPublic)!;
        if (HarmonyPatcher.GetPatchInfo(start)?.Postfixes.Any(p => p.PatchMethod == postfix) == true) return;
        harmony.Patch(start,
            postfix: new HarmonyMethod(postfix));
        log("Installed the LoaderSkipper 3.2.0 Gym input guard.");
    }

    private static void GuardStartup(ref IEnumerator __result)
    {
        var loaderScene = SceneManager.GetActiveScene();
        if (loaderScene.name != "Loader") return;
        __result = StartupRequest.WaitForInput(__result, () => SceneManager.GetActiveScene() == loaderScene, ActionsReady,
            () => log("Holding LoaderSkipper's Gym request until XR input is ready."),
            () => log("XR input is ready. Resuming LoaderSkipper's Gym request."));
    }

    private static bool ActionsReady()
    {
        var input = InputManager.instance;
        if (input == null || input.WalkInputAction == null) return false;
        var subsystem = XRGeneralSettings.Instance?.Manager?.activeLoader?.GetLoadedSubsystem<XRInputSubsystem>();
        return subsystem is { running: true }
            && input.TurnActionInput != null
            && input.LeftMeasureInputAction != null && input.RightMeasureInputAction != null
            && input.LeftInteractInputAction != null && input.RightInteractInputAction != null
            && input.TogglePoseGhostStickyModeInputAction != null
            && input.PushToTalkInputAction != null && input.MuteInputAction != null
            && input.LeftHandPresenceGripInputAction != null && input.RightHandPresenceGripInputAction != null
            && input.LeftHandPresenceThumbInputAction != null && input.RightHandPresenceThumbInputAction != null
            && input.LeftHandPresenceIndexInputAction != null && input.RightHandPresenceIndexInputAction != null
            && input.LeftHandPresenceIndexTouchedInputAction != null && input.RightHandPresenceIndexTouchedInputAction != null;
    }
}
