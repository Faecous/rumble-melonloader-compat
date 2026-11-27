using System.Reflection;

namespace HarmonyLib
{
    // Timing tests invoke the actual managed postfix directly. Real detours are covered separately.
    public class HarmonyMethod { public HarmonyMethod(MethodInfo method) { } }
    public class Patch { public MethodInfo? PatchMethod { get; set; } }
    public class Patches { public Patch[] Postfixes { get; set; } = Array.Empty<Patch>(); }
    public class Harmony
    {
        public static Patches? GetPatchInfo(MethodInfo method) => null;
        public void Patch(MethodInfo method, HarmonyMethod postfix) => throw new Exception("Unexpected patch request.");
    }
}
namespace UnityEngine.SceneManagement
{
    public record struct Scene(string name, int handle);
    public static class SceneManager { public static Scene Active = new("Loader", 7); public static Scene GetActiveScene() => Active; }
}
namespace UnityEngine.XR { public class XRInputSubsystem { public bool running { get; set; } } }
namespace UnityEngine.XR.Management
{
    public class XRGeneralSettings { public static XRGeneralSettings? Instance { get; set; } public XRManagerSettings? Manager { get; set; } }
    public class XRManagerSettings { public XRLoader? activeLoader { get; set; } }
    public class XRLoader { public UnityEngine.XR.XRInputSubsystem? Input { get; set; } public T? GetLoadedSubsystem<T>() where T : class => Input as T; }
}
namespace Il2CppRUMBLE.Input
{
    public class InputManager
    {
        public static InputManager? instance { get; set; }
        public object? WalkInputAction, TurnActionInput, LeftMeasureInputAction, RightMeasureInputAction,
            LeftInteractInputAction, RightInteractInputAction, TogglePoseGhostStickyModeInputAction,
            PushToTalkInputAction, MuteInputAction, LeftHandPresenceGripInputAction, RightHandPresenceGripInputAction,
            LeftHandPresenceThumbInputAction, RightHandPresenceThumbInputAction, LeftHandPresenceIndexInputAction,
            RightHandPresenceIndexInputAction, LeftHandPresenceIndexTouchedInputAction, RightHandPresenceIndexTouchedInputAction;
    }
}
