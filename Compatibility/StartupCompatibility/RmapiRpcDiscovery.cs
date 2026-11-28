using System.Reflection;
using System.Reflection.Emit;
using HarmonyLib;
using HarmonyPatcher = HarmonyLib.Harmony;

namespace RumbleStartupCompatibility;

internal static class RmapiRpcDiscovery
{
    internal static readonly Guid UpstreamModule = new("f9777481-9dde-4a5a-a3b9-4e8c6bf3789d");

    internal static void Install(Assembly assembly, HarmonyPatcher harmony, Action<string> log)
    {
        var type = assembly.GetType("RumbleModdingAPI.RMAPI.PhotonRPCs+PhotonRpcInjector", throwOnError: true)!;
        var scan = AccessTools.DeclaredMethod(type, "Initialize", Type.EmptyTypes);
        if (scan == null || !scan.IsStatic || scan.ReturnType != typeof(void))
            throw new MissingMethodException(type.FullName, "Initialize");
        var rewrite = AccessTools.DeclaredMethod(typeof(RmapiRpcDiscovery), nameof(UseAvailableTypes));
        if (HarmonyPatcher.GetPatchInfo(scan)?.Transpilers.Any(p => p.PatchMethod == rewrite) == true) return;
        harmony.Patch(scan, transpiler: new HarmonyMethod(rewrite));
        log("Installed partial type discovery for the RMAPI 5.5.0 RPC scan.");
    }

    private static IEnumerable<CodeInstruction> UseAvailableTypes(IEnumerable<CodeInstruction> instructions)
    {
        var code = instructions.ToList();
        var getTypes = AccessTools.Method(typeof(Assembly), nameof(Assembly.GetTypes), Type.EmptyTypes);
        var call = code.Single(op => op.Calls(getTypes));
        call.opcode = OpCodes.Call;
        call.operand = AccessTools.DeclaredMethod(typeof(RmapiRpcDiscovery), nameof(GetAvailableTypes));
        return code;
    }

    private static Type[] GetAvailableTypes(Assembly assembly)
    {
        try { return assembly.GetTypes(); }
        catch (ReflectionTypeLoadException ex) { return ex.Types.OfType<Type>().ToArray(); }
    }
}
