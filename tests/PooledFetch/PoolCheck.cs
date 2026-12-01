using System;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using HarmonyLib;
using Il2CppRUMBLE.Pools;
using MelonLoader;
using ReplayMod.Replay.Serialization;
using Replay = ReplayMod.Core.Main;
using UnityEngine;
using UnityEngine.SceneManagement;
using UnityEngine.VFX;

[assembly: MelonInfo(typeof(RumbleCompat.Tests.PoolCheck), "Pooled Fetch Check", "0.1.0-dev.1", "RUMBLE compat")]
[assembly: MelonGame("Buckethead Entertainment", "RUMBLE")]

namespace RumbleCompat.Tests;

public sealed class PoolCheck : MelonMod
{
    internal static int EmptyCalls, PlacedCalls;
    internal static IntPtr ObservedPool, EmptyResult, PlacedResult;
    internal static Vector3 ObservedPosition;
    internal static Quaternion ObservedRotation;
    private bool ran;

    public override void OnUpdate()
    {
        if (ran) return;
        var scene = SceneManager.GetActiveScene().name;
        var offlineLoader = scene == "Loader" && Environment.GetEnvironmentVariable("RUMBLE_COMPAT_POOL_TEST_SCENE") == "Loader";
        if (!offlineLoader && (scene != "Gym" || GameObject.Find("MatchConsole") == null ||
                               Replay.currentScene != "Gym" || Replay.instance?.UIInitialized != true)) return;
        ran = true;
        try
        {
            Melon<PoolCheck>.Logger.Msg($"Running pool regression in {scene}");
            Run(checkRecording: !offlineLoader);
        }
        catch (Exception ex) { Melon<PoolCheck>.Logger.Error(ex.ToString()); }
    }

    private static void Run(bool checkRecording)
    {
        foreach (var assembly in AppDomain.CurrentDomain.GetAssemblies().Where(a => a.GetName().Name is
                     "Il2CppInterop.Runtime" or "Il2CppInterop.HarmonySupport" or "ReplayMod" or "DieHarder"))
        {
            using var file = File.OpenRead(assembly.Location);
            using var hash = SHA256.Create();
            Melon<PoolCheck>.Logger.Msg($"{assembly.GetName().Name} SHA256 {Convert.ToHexString(hash.ComputeHash(file))}");
        }
        var fetch = typeof(Pool<PooledMonoBehaviour>).GetMethod("FetchFromPool", Type.EmptyTypes);
        var placed = typeof(Pool<PooledMonoBehaviour>).GetMethod("FetchFromPool", new[] { typeof(Vector3), typeof(Quaternion) });
        string[] PostfixAssemblies(System.Reflection.MethodInfo m) => HarmonyLib.Harmony.GetPatchInfo(m).Postfixes
            .Select(p => p.PatchMethod.DeclaringType.Assembly.GetName().Name).ToArray();
        var emptyPostfixes = PostfixAssemblies(fetch);
        var placedPostfixes = PostfixAssemblies(placed);
        Require(emptyPostfixes.Contains("ReplayMod") && placedPostfixes.Contains("ReplayMod") &&
                placedPostfixes.Contains("DieHarder"), "Expected both released mods' pool patches");
        Melon<PoolCheck>.Logger.Msg($"Calls before fixture: FetchFromPool()={EmptyCalls}, FetchFromPool(position, rotation)={PlacedCalls}");

        var root = new GameObject("RumbleCompat pool check");
        try
        {
            var prefab = new GameObject("RumbleCompat pool item");
            prefab.transform.SetParent(root.transform);
            prefab.AddComponent<VisualEffect>();
            var item = prefab.AddComponent<PooledMonoBehaviour>();
            var pool = new Pool<PooledMonoBehaviour>(1, item, root.transform);
            var expected = pool.PooledObjects[0];
            ObservedPool = pool.Pointer;
            var effect = expected.GetComponent<VisualEffect>();
            effect.playRate = 0.25f;
            Require(Math.Abs(effect.playRate - 0.25f) < 0.001f, "Could not set the initial VFX speed");
            var first = pool.FetchFromPool();
            Require(first != null && first.Pointer == expected.Pointer && EmptyResult == first.Pointer, "Parameterless fetch returned the wrong pooled object");
            Require(Math.Abs(effect.playRate - 1f) < 0.001f, "ReplayMod did not reset VFX playback speed");
            pool.MoveToPool(first);

            var position = new Vector3(1.25f, 2.5f, -3.75f);
            var rotation = Quaternion.Euler(19f, 37f, 71f);
            expected.gameObject.name = "Ricochet_VFX";
            var events = checkRecording ? Replay.Recording.Events : null;
            var previousCount = events?.Count ?? 0;
            var second = pool.FetchFromPool(position, rotation);
            Require(second != null && second.Pointer == expected.Pointer && PlacedResult == second.Pointer, "Positioned fetch returned the wrong pooled object");
            Require(Vector3.Distance(ObservedPosition, position) < 0.001f && Quaternion.Angle(ObservedRotation, rotation) < 0.1f,
                "Position or rotation changed on the way to the postfix");
            Require(Vector3.Distance(second.transform.position, position) < 0.001f && Quaternion.Angle(second.transform.rotation, rotation) < 0.1f,
                "Native pool did not place the returned object");
            if (checkRecording)
            {
                Require(events.Count == previousCount + 1, "ReplayMod did not record exactly one ricochet");
                var recorded = events[previousCount];
                Require(recorded.type == EventType.OneShotFX && recorded.fxType == FXOneShotType.Ricochet &&
                        Vector3.Distance(recorded.position, position) < 0.001f && Quaternion.Angle(recorded.rotation, rotation) < 0.1f,
                    "ReplayMod recorded the wrong effect or pose");
                Melon<PoolCheck>.Logger.Msg("PASS ReplayMod recorded one positioned ricochet with the supplied rotation");
            }
            pool.MoveToPool(second);
            Melon<PoolCheck>.Logger.Msg("PASS both pool overloads, native result identity, pose and ReplayMod VFX playback speed");
        }
        finally
        {
            ObservedPool = IntPtr.Zero;
            UnityEngine.Object.Destroy(root);
        }
    }

    private static void Require(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }
}

// Mirror the two forms used by the published mods, including by-reference position and result.
[HarmonyPatch(typeof(Pool<PooledMonoBehaviour>), nameof(Pool<PooledMonoBehaviour>.FetchFromPool))]
[HarmonyPatch(new Type[] { })]
internal static class EmptyFetch
{
    [HarmonyPriority(Priority.Last)]
    private static void Postfix(Pool<PooledMonoBehaviour> __instance, PooledMonoBehaviour __result)
    {
        PoolCheck.EmptyCalls++;
        if (__instance.Pointer == PoolCheck.ObservedPool) PoolCheck.EmptyResult = __result?.Pointer ?? IntPtr.Zero;
    }
}

[HarmonyPatch(typeof(Pool<PooledMonoBehaviour>), nameof(Pool<PooledMonoBehaviour>.FetchFromPool), new[] { typeof(Vector3), typeof(Quaternion) })]
internal static class PlacedFetch
{
    [HarmonyPriority(Priority.Last)]
    private static void Postfix(Pool<PooledMonoBehaviour> __instance, ref PooledMonoBehaviour __result, ref Vector3 position, Quaternion rotation)
    {
        PoolCheck.PlacedCalls++;
        if (__instance.Pointer != PoolCheck.ObservedPool) return;
        PoolCheck.PlacedResult = __result?.Pointer ?? IntPtr.Zero;
        PoolCheck.ObservedPosition = position;
        PoolCheck.ObservedRotation = rotation;
    }
}
