using System.Reflection;
using System.Runtime.CompilerServices;
using System.Runtime.Loader;
using Mono.Cecil;

if (args.Length != 1) throw new ArgumentException("Expected a RUMBLE game directory.");
var loader = Path.Combine(Path.GetFullPath(args[0]), "MelonLoader");
var bindings = Path.Combine(loader, "Il2CppAssemblies");
AssemblyLoadContext.Default.Resolving += (context, name) =>
{
    foreach (var dir in new[] { bindings, Path.Combine(loader, "net6") })
    {
        var file = Path.Combine(dir, name.Name + ".dll");
        if (File.Exists(file)) return context.LoadFromAssemblyPath(file);
    }
    return null;
};

void Verify(string assembly, string type, string method)
{
    var path = Path.Combine(bindings, assembly + ".dll");
    using var metadata = AssemblyDefinition.ReadAssembly(path);
    var target = metadata.MainModule.GetType(type).Methods.Single(m => m.Name == method && m.Parameters.Count == 1);
    var runtime = AssemblyLoadContext.Default.LoadFromAssemblyPath(path).ManifestModule;
    var calls = target.Body.Instructions.Select(i => i.Operand).OfType<MethodReference>().ToArray();
    MethodInfo Resolve(string owner, string name)
    {
        var reference = calls.Single(c => c.DeclaringType.GetElementType().FullName == owner && c.Name == name);
        return (MethodInfo)runtime.ResolveMethod(reference.MetadataToken.ToInt32())!;
    }

    if (!target.Body.Variables.Any(v => v.VariableType.FullName == "System.ReadOnlySpan`1<System.Char>") ||
        !target.Body.Variables.Any(v => v.IsPinned && v.VariableType.FullName == "System.Char&"))
        throw new InvalidDataException($"Missing CLR span or pinned char local in {type}.{method}.");

    var asSpan = Resolve("System.MemoryExtensions", "AsSpan").CreateDelegate<AsSpan>();
    var pin = Resolve("System.ReadOnlySpan`1", "GetPinnableReference").CreateDelegate<Pin>();
    var length = Resolve("System.ReadOnlySpan`1", "get_Length").CreateDelegate<Length>();
    RuntimeHelpers.PrepareMethod(runtime.ResolveMethod(target.MetadataToken.ToInt32())!.MethodHandle);
    foreach (var value in new[] { null, "", "Mouse X", "Mouse Y", "Grøn 🐭" })
    {
        var span = asSpan(value);
        int count = length(ref span);
        if (count != (value?.Length ?? 0)) throw new InvalidDataException("Span length differs.");
        unsafe
        {
            fixed (char* chars = &pin(ref span))
            {
                GC.Collect(2, GCCollectionMode.Forced, blocking: true, compacting: true);
                if (count == 0 ? chars != null : new string(chars, 0, count) != value)
                    throw new InvalidDataException("Pinned characters differ.");
            }
        }
    }
    Console.WriteLine($"PASS {type}.{method}");
}

Verify("UnityEngine.InputLegacyModule", "UnityEngine.Internal.InputUnsafeUtility", "GetAxis");
Verify("UnityEngine.InputLegacyModule", "UnityEngine.Internal.InputUnsafeUtility", "GetKeyDownString");
Verify("UnityEngine.AudioModule", "UnityEngine.Audio.AudioMixer", "FindSnapshot");

var marshalling = Path.Combine(bindings, "UnityEngine.MarshallingModule.dll");
using (var metadata = AssemblyDefinition.ReadAssembly(marshalling))
{
    var type = metadata.MainModule.GetType("UnityEngine.ValueTypeSpanTests");
    var runtime = AssemblyLoadContext.Default.LoadFromAssemblyPath(marshalling).ManifestModule;
    foreach (var name in new[] { "ParameterIntReadOnlySpan", "ParameterIntSpan" })
    {
        var target = type.Methods.Single(m => m.Name == name);
        var calls = target.Body.Instructions.Select(i => i.Operand).OfType<MethodReference>().ToArray();
        foreach (var getter in new[] { "get__length", "get__pointer", "get__value", "KeepAlive" })
            runtime.ResolveMethod(calls.First(m => m.Name == getter).MetadataToken.ToInt32());
        RuntimeHelpers.PrepareMethod(runtime.ResolveMethod(target.MetadataToken.ToInt32())!.MethodHandle);
        Console.WriteLine($"PASS {type.FullName}.{name}");
    }
}

foreach (var file in Directory.EnumerateFiles(bindings, "Unity*.dll"))
{
    using var metadata = AssemblyDefinition.ReadAssembly(file);
    var broken = metadata.MainModule.GetMemberReferences().OfType<MethodReference>().FirstOrDefault(m =>
        m.Name == "GetPinnableReference" && m.DeclaringType.GetElementType().FullName is
            ("Il2CppSystem.ReadOnlySpan`1" or "Il2CppSystem.Span`1"));
    if (broken != null) throw new InvalidDataException($"{Path.GetFileName(file)} still pins through {broken.FullName}.");
}
Console.WriteLine("PASS Unity modules use the correct span representation.");

delegate ReadOnlySpan<char> AsSpan(string value);
delegate ref readonly char Pin(ref ReadOnlySpan<char> span);
delegate int Length(ref ReadOnlySpan<char> span);
