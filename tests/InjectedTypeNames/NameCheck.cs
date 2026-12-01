using System;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using Il2CppInterop.Runtime;
using Il2CppInterop.Runtime.Injection;
using MelonLoader;
using UnityEngine;

[assembly: MelonInfo(typeof(RumbleCompat.Tests.NameCheck), "Injected Type Name Check", "0.1.0-dev.1", "RUMBLE compat")]
[assembly: MelonGame("Buckethead Entertainment", "RUMBLE")]

namespace RumbleCompat.Tests;

public sealed class NameWitness : MonoBehaviour
{
    public NameWitness(IntPtr pointer) : base(pointer) { }
}

public sealed class NameCheck : MelonMod
{
    private bool ran;

    public override void OnUpdate()
    {
        if (ran) return;
        ran = true;
        try
        {
            ClassInjector.RegisterTypeInIl2Cpp<NameWitness>();
            var runtime = typeof(ClassInjector).Assembly;
            using var file = File.OpenRead(runtime.Location);
            using var hash = SHA256.Create();
            Melon<NameCheck>.Logger.Msg("Loaded Interop SHA-256 " + Convert.ToHexString(hash.ComputeHash(file)));

            // A skipped optional hook is a failed regression. Check before asking native reflection for names.
            var field = runtime.GetType("Il2CppInterop.Runtime.Injection.InjectorHelpers", true)
                .GetField("TypeNameInfoHook", BindingFlags.NonPublic | BindingFlags.Static);
            var lazy = field?.GetValue(null);
            if (lazy == null || !Equals(lazy.GetType().GetProperty("IsValueCreated").GetValue(lazy), true))
                throw new InvalidOperationException("The type-name hook was never initialized.");
            var hook = lazy.GetType().GetProperty("Value").GetValue(lazy);
            if (hook.GetType().GetProperty("Original").GetValue(hook) is not Delegate)
                throw new InvalidOperationException("The runtime skipped the type-name hook.");

            var injected = Il2CppType.Of<NameWitness>();
            CheckNames(injected, typeof(NameWitness).FullName, "InjectedMonoTypes");
            CheckNames(injected.MakeArrayType(), typeof(NameWitness[]).FullName, "InjectedMonoTypes");
            CheckNames(Il2CppType.Of<Transform>(), "UnityEngine.Transform", "UnityEngine.CoreModule");
            var list = Il2CppType.Of<Il2CppSystem.Collections.Generic.List<NameWitness>>();
            CheckNames(list, $"System.Collections.Generic.List`1[[{injected.AssemblyQualifiedName}]]", "mscorlib");
            var gameObject = new GameObject(nameof(NameWitness));
            try
            {
                var instance = gameObject.AddComponent<NameWitness>();
                if (instance == null || gameObject.GetComponent<NameWitness>()?.Pointer != instance.Pointer)
                    throw new InvalidOperationException("Injected component round trip failed.");
            }
            finally { UnityEngine.Object.Destroy(gameObject); }
            Melon<NameCheck>.Logger.Msg("PASS injected type names and component round trip");
        }
        catch (Exception ex) { Melon<NameCheck>.Logger.Error(ex.ToString()); }
    }

    private static void CheckNames(Il2CppSystem.Type type, string expectedName, string expectedAssembly)
    {
        var name = type.FullName;
        var qualified = type.AssemblyQualifiedName;
        Melon<NameCheck>.Logger.Msg($"FullName={name} | AssemblyQualifiedName={qualified}");
        if (name != expectedName || qualified == null || !qualified.StartsWith(name + ", ", StringComparison.Ordinal) ||
            new AssemblyName(qualified.Substring(name.Length + 2)).Name != expectedAssembly)
            throw new InvalidOperationException($"Expected {expectedName} in {expectedAssembly}.");
    }
}
