using AsmResolver.DotNet;
using AsmResolver.DotNet.Code.Cil;
using AsmResolver.DotNet.Signatures;
using AsmResolver.PE.DotNet.Cil;
using Il2CppInterop.Generator.Contexts;
using Il2CppInterop.Generator.Passes;

namespace Il2CppInterop.Generator.Utils;

// Unity's fixed block over an incoming native span passes only a pointer and an element count
// to ManagedSpanWrapper. Keep the proxy alive, and pass its native buffer to the icall.
internal sealed class NativeSpanPinning
{
    private readonly Dictionary<CilInstruction, (IMethodDefOrRef Length, IMethodDefOrRef? Pointer,
        IMethodDefOrRef? Value, CilLocalVariable? Owner)> calls = new();
    private readonly Dictionary<CilLocalVariable, CilLocalVariable> owners = new();
    private readonly Dictionary<CilInstruction, CilLocalVariable> releases = new();

    public bool IsNativePointer(CilLocalVariable variable) => owners.ContainsKey(variable);

    public NativeSpanPinning(CilMethodBody source, CilMethodBody output, HashSet<CilInstruction> managedCalls,
        RewriteGlobalContext context, RuntimeAssemblyReferences imports)
    {
        var code = source.Instructions;
        if (!code.Any(i => i.Operand is IMethodDescriptor { Name: { } n } && n == "GetPinnableReference"))
            return;
        var corlib = context.TryGetAssemblyByName("mscorlib");

        for (int i = 1; i + 1 < code.Count; i++)
        {
            var call = code[i];
            if (managedCalls.Contains(call) || call.OpCode.Code != CilCode.Call ||
                call.Operand is not IMethodDescriptor member || member.Signature?.ParameterTypes.Count != 0 ||
                member.Name?.ToString() is not ("GetPinnableReference" or "get_Length") ||
                member.DeclaringType?.ToTypeSignature() is not GenericInstanceTypeSignature original ||
                original.GenericType.FullName is not ("System.ReadOnlySpan`1" or "System.Span`1") ||
                original.Scope?.Name?.ToString() is not ("netstandard" or "mscorlib" or "System.Runtime" or "System.Memory" or "System.Private.CoreLib") ||
                code[i - 1].OpCode.Code is not (CilCode.Ldloca or CilCode.Ldarga))
                continue;

            var proxy = Pass80UnstripMethods.ResolveTypeInNewAssemblies(context, original, imports) as GenericInstanceTypeSignature;
            if (proxy == null || proxy.IsValueType || corlib?.TryGetTypeByName(original.GenericType.FullName)?.NewType is not { } definition)
                continue;
            var length = definition.Methods.FirstOrDefault(m => m.Name == "get__length" && m.Signature?.ReturnType.FullName == "System.Int32");
            if (length == null) continue;
            var lengthRef = ImportGetter(proxy, length, imports);
            if (member.Name == "get_Length")
            {
                calls.Add(call, (lengthRef, null, null, null));
                continue;
            }

            if (code[i + 1].OpCode.Code != CilCode.Stloc || code[i + 1].Operand is not CilLocalVariable pin ||
                pin.VariableType is not PinnedTypeSignature { BaseType: ByReferenceTypeSignature } ||
                !IsPointerOnly(source, pin, original.FullName, managedCalls))
                continue;
            var pointer = definition.Methods.FirstOrDefault(m => m.Name == "get__pointer");
            if (pointer?.Signature?.ReturnType is not GenericInstanceTypeSignature pointerType ||
                pointerType.GenericType.FullName != "Il2CppSystem.ByReference`1" || corlib.TryGetTypeByName("System.ByReference`1")?.NewType is not { } reference)
                continue;
            var value = reference.Methods.FirstOrDefault(m => m.Name == "get__value" && m.Signature?.ReturnType.FullName == "System.IntPtr");
            if (value == null) continue;
            var pointerOwner = new GenericInstanceTypeSignature(pointerType.GenericType, pointerType.IsValueType, proxy.TypeArguments.ToArray());
            if (!owners.TryGetValue(pin, out var owner))
            {
                owner = new CilLocalVariable(imports.Module.CorLibTypeFactory.Object);
                output.LocalVariables.Add(owner);
                owners.Add(pin, owner);
                for (int j = 2; j < code.Count; j++)
                    if (code[j].Operand == pin && code[j].OpCode.Code == CilCode.Stloc && code[j-1].OpCode.Code == CilCode.Conv_U)
                        releases.Add(code[j], owner);
            }
            calls.Add(call, (lengthRef, ImportGetter(proxy, pointer, imports), ImportGetter(pointerOwner, value, imports), owner));
        }
    }

    private static IMethodDefOrRef ImportGetter(GenericInstanceTypeSignature owner, MethodDefinition getter, RuntimeAssemblyReferences imports) =>
        (IMethodDefOrRef)imports.Module.DefaultImporter.ImportMethod(new MemberReference(owner.ToTypeDefOrRef(), getter.Name, getter.Signature!));

    private static bool IsPointerOnly(CilMethodBody source, CilLocalVariable pin, string spanType, HashSet<CilInstruction> managedCalls)
    {
        bool cleared = false;
        var code = source.Instructions;
        for (int i = 0; i < code.Count; i++)
        {
            if (code[i].Operand != pin) continue;
            if (code[i].OpCode.Code == CilCode.Ldloc && i + 1 < code.Count && code[i + 1].OpCode.Code == CilCode.Conv_U)
                continue;
            if (code[i].OpCode.Code != CilCode.Stloc || i == 0) return false;
            if (i >= 2 && !managedCalls.Contains(code[i - 1]) && code[i - 2].OpCode.Code is (CilCode.Ldloca or CilCode.Ldarga) &&
                code[i - 1].OpCode.Code == CilCode.Call && code[i - 1].Operand is IMethodDescriptor { Name: { } name } method &&
                name == "GetPinnableReference" && method.DeclaringType?.FullName == spanType)
                continue;
            if (i < 2 || code[i - 1].OpCode.Code != CilCode.Conv_U || !code[i - 2].IsLdcI4() || code[i - 2].GetLdcI4Constant() != 0)
                return false;
            cleared = true;
        }
        return cleared;
    }

    public CilInstruction? Emit(CilInstruction original, CilMethodBody body, Dictionary<CilLocalVariable, CilLocalVariable> locals,
        RuntimeAssemblyReferences imports)
    {
        var il = body.Instructions;
        if (releases.TryGetValue(original, out var owner))
        {
            var first = il.Add(OpCodes.Stloc, locals[(CilLocalVariable)original.Operand!]);
            il.Add(OpCodes.Ldloc, owner);
            il.Add(OpCodes.Call, imports.Module.DefaultImporter.ImportMethod(typeof(GC).GetMethod(nameof(GC.KeepAlive))!));
            return first;
        }
        if (!calls.TryGetValue(original, out var access)) return null;
        var empty = new CilInstructionLabel();
        var done = new CilInstructionLabel();
        var start = il.Add(OpCodes.Ldind_Ref);
        if (access.Owner != null)
        {
            il.Add(OpCodes.Dup);
            il.Add(OpCodes.Stloc, access.Owner);
        }
        il.Add(OpCodes.Dup);
        il.Add(OpCodes.Brfalse, empty);
        if (access.Owner != null)
        {
            il.Add(OpCodes.Dup);
            il.Add(OpCodes.Callvirt, access.Length);
            il.Add(OpCodes.Brfalse, empty);
            il.Add(OpCodes.Callvirt, access.Pointer!);
            il.Add(OpCodes.Callvirt, access.Value!);
        }
        else
            il.Add(OpCodes.Callvirt, access.Length);
        il.Add(OpCodes.Br, done);
        empty.Instruction = il.Add(OpCodes.Pop);
        il.Add(OpCodes.Ldc_I4_0);
        if (access.Owner != null) il.Add(OpCodes.Conv_I);
        done.Instruction = il.Add(OpCodes.Nop);
        return start;
    }
}
