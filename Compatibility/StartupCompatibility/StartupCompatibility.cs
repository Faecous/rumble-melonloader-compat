using System.Reflection;
using System.Security.Cryptography;
using HarmonyLib;
using HarmonyPatcher = HarmonyLib.Harmony;
using MelonLoader;
using UnityEngine;

namespace RumbleStartupCompatibility;

public static class StartupCompatibility
{
    public static void Install(MelonLogger.Instance logger)
    {
        // The generator invokes this on the main thread, after the IL2CPP support module is ready.
        InstallForVersion(Application.version, message => logger.Msg($"[RumbleStartupCompatibility] {message}"),
            message => logger.Error($"[RumbleStartupCompatibility] {message}"), HandPresenceGuard.Install);
    }

    internal static void InstallForVersion(string gameVersion, Action<string> log, Action<string> error,
        Action<Action<string>> installGameGuard)
    {
        if (!Version.TryParse(gameVersion, out var version) || version.Major != 0 || version.Minor != 6)
        {
            log($"RUMBLE startup adapters skipped for game version '{gameVersion}'. This build supports the 0.6 series.");
            return;
        }

        try { installGameGuard(log); }
        catch (Exception ex) { error($"Could not install the hand-presence input guard. {ex}"); }

        foreach (var assembly in AppDomain.CurrentDomain.GetAssemblies())
        {
            switch (assembly.GetName().Name)
            {
                case "MoveRestrictor":
                    InstallKnown(assembly, new Guid("60e29394-95a8-4268-97d2-1ce1a19a9690"),
                        "E93F22E460543983110C6304F85EE67C7EC740D0BD42C62807821DF34381A522",
                        "rumble.compatibility.moverestrictor.poses", MoveRestrictorPoses.Install, log, error);
                    break;
                case "GrassEnabler":
                    InstallKnown(assembly, new Guid("6c59038c-b6c4-4159-b208-0555886a908c"),
                        "E9464F042E68BAB1725075427FE6B8E50CB58E54FC2B41C2F7C0AD3989AB186B",
                        "rumble.compatibility.grassenabler.optional-preference", GrassEnablerSave.Install, log, error);
                    break;
                case "RumbleModdingAPI" when assembly.ManifestModule.ModuleVersionId == RmapiRpcDiscovery.UpstreamModule:
                    InstallKnown(assembly, RmapiRpcDiscovery.UpstreamModule,
                        "2970B7B454B1EA8AC7AB2F3B83397B4ADB58B27C5F4BBC96C481FFAE9CE7EAB2",
                        "rumble.compatibility.rmapi.rpc-discovery", RmapiRpcDiscovery.Install, log, error);
                    break;
                case "RumbleModdingAPI":
                    InstallKnown(assembly, new Guid("71eba7bc-5568-4765-a96b-5e8a798cceb4"),
                        "3B3BC8805A234E9502F4F02B5C12856BD72E3D4C6E7D80CB3429EDEA40201101",
                        "rumble.compatibility.rmapi.gym", RmapiGymCompatibility.Install, log, error,
                        new Guid("f13de505-9178-4c39-a183-04adcad4a82c"),
                        "B063CA27D49B4E08DC2BD37AC0CF10C9E59682D0CCDE762190B5E3BDFA629F2E");
                    break;
            }
        }
    }

    private static void InstallKnown(Assembly assembly, Guid mvid, string sha256, string patchId,
        Action<Assembly, HarmonyPatcher, Action<string>> install, Action<string> log, Action<string> error,
        Guid? otherModule = null, string? otherHash = null)
    {
        try
        {
            Guid module = assembly.ManifestModule.ModuleVersionId;
            if ((module != mvid && module != otherModule) || string.IsNullOrEmpty(assembly.Location))
            {
                log($"Skipped startup compatibility for an unrecognized {assembly.GetName().Name} module.");
                return;
            }

            using (var file = File.OpenRead(assembly.Location))
            using (var digest = SHA256.Create())
            {
                string? expected = module == mvid ? sha256 : otherHash;
                if (Convert.ToHexString(digest.ComputeHash(file)) != expected)
                {
                    log($"Skipped startup compatibility for {assembly.GetName().Name} because its file hash differs from the supported release.");
                    return;
                }
            }

            install(assembly, new HarmonyPatcher(patchId), log);
        }
        catch (Exception ex)
        {
            error($"Could not install startup compatibility for {assembly.GetName().Name}. {ex}");
        }
    }
}
