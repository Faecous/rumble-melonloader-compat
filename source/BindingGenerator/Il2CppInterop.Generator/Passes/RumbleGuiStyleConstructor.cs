using AsmResolver.DotNet;
using AsmResolver.DotNet.Code.Cil;
using AsmResolver.DotNet.Signatures;
using AsmResolver.PE.DotNet.Cil;
using Il2CppInterop.Generator.Contexts;

namespace Il2CppInterop.Generator.Passes;

internal static class RumbleGuiStyleConstructor
{
    internal static void Restore(RewriteGlobalContext context, AssemblyRewriteContext assembly)
    {
        if (assembly.NewAssembly.Name != "UnityEngine.IMGUIModule" || context.TryGetAssemblyByName("RUMBLE.Runtime") == null)
            return;

        var styleContext = assembly.TryGetTypeByName("UnityEngine.GUIStyle");
        var style = styleContext?.NewType;
        var module = assembly.NewAssembly.ManifestModule!;
        if (styleContext == null || style == null || style.IsValueType || style.GenericParameters.Count != 0)
            return;

        var types = module.CorLibTypeFactory;
        var styleSig = style.ToTypeSignature();
        var copySignature = MethodSignature.CreateInstance(types.Void, styleSig);
        if (Find(style, ".ctor", copySignature) != null) return;
        var reference = context.UnityAssemblies.GetTypeByName("UnityEngine.IMGUIModule", "UnityEngine.GUIStyle");
        var referenceConstructor = reference?.Methods.FirstOrDefault(m => m.Name == ".ctor" && !m.IsStatic
            && m.Parameters.Count == 1 && m.Parameters[0].ParameterType.FullName == style.FullName);
        var nullMessage = ReadReferenceConstructor(referenceConstructor);
        if (nullMessage == null) return;

        var nativePointer = types.IntPtr;
        var pointerConstructor = Find(style, ".ctor", MethodSignature.CreateInstance(types.Void, nativePointer));
        var nativeCopy = Find(style, "Internal_Copy", MethodSignature.CreateStatic(nativePointer, styleSig, styleSig));
        var setPointer = Find(style, "set_m_Ptr", MethodSignature.CreateInstance(types.Void, nativePointer));
        var skin = assembly.TryGetTypeByName("UnityEngine.GUISkin")?.NewType;
        var errorStyle = Find(skin, "get_error", MethodSignature.CreateStatic(styleSig));
        var obj = context.TryGetAssemblyByName("mscorlib")?.TryGetTypeByName("System.Object")?.NewType;
        var debug = context.TryGetAssemblyByName("UnityEngine.CoreModule")?.TryGetTypeByName("UnityEngine.Debug")?.NewType;
        if (obj == null) return;
        var objectSig = obj.ToTypeSignature();
        var boxString = Find(obj, "op_Implicit", MethodSignature.CreateStatic(objectSig, types.String));
        var logError = Find(debug, "LogError", MethodSignature.CreateStatic(types.Void, objectSig));
        if (pointerConstructor == null || nativeCopy == null || setPointer == null || errorStyle == null || boxString == null || logError == null)
            return;

        var ctor = new MethodDefinition(".ctor", pointerConstructor.Attributes, copySignature);
        style.Methods.Add(ctor);
        ctor.CilMethodBody = new();
        var il = ctor.CilMethodBody.Instructions;
        var assign = new CilInstructionLabel();
        // Allocate the IL2CPP wrapper without calling the default constructor, which would allocate a second native style.
        il.Add(OpCodes.Ldarg_0);
        il.Add(OpCodes.Ldsfld, styleContext.ClassPointerFieldRef);
        il.Add(OpCodes.Call, assembly.Imports.IL2CPP_il2cpp_object_new.Value);
        il.Add(OpCodes.Call, pointerConstructor);
        il.Add(OpCodes.Ldarg_1);
        il.Add(OpCodes.Brtrue, assign);
        il.Add(OpCodes.Ldstr, nullMessage);
        il.Add(OpCodes.Call, module.DefaultImporter.ImportMethod(boxString));
        il.Add(OpCodes.Call, module.DefaultImporter.ImportMethod(logError));
        il.Add(OpCodes.Call, errorStyle);
        il.Add(OpCodes.Starg, ctor.Parameters[0]);
        assign.Instruction = il.Add(OpCodes.Ldarg_0);
        il.Add(OpCodes.Ldarg_0);
        il.Add(OpCodes.Ldarg_1);
        il.Add(OpCodes.Call, nativeCopy);
        il.Add(OpCodes.Call, setPointer);
        il.Add(OpCodes.Ret);
    }

    private static MethodDefinition? Find(TypeDefinition? owner, string name, MethodSignature signature) =>
        owner?.Methods.FirstOrDefault(m => m.Name == name && m.GenericParameters.Count == 0 && SignatureComparer.Default.Equals(m.Signature, signature));

    // A different engine implementation can initialize extra fields or allocate its native style differently.
    private static string? ReadReferenceConstructor(MethodDefinition? ctor)
    {
        var code = ctor?.CilMethodBody?.Instructions.Where(i => i.OpCode != OpCodes.Nop).ToArray();
        if (code is not { Length: 14 } || code[0].OpCode != OpCodes.Ldarg_0
            || !Calls(code[1], "System.Void System.Object::.ctor()")) return null;

        // The null path logs the engine diagnostic and substitutes GUISkin.error for the source.
        if (code[2].OpCode != OpCodes.Ldarg_1 || (code[3].OpCode != OpCodes.Brtrue_S && code[3].OpCode != OpCodes.Brtrue)
            || code[3].Operand is not CilInstructionLabel label || label.Instruction != code[8]
            || code[4].OpCode != OpCodes.Ldstr || code[4].Operand is not string message
            || !Calls(code[5], "System.Void UnityEngine.Debug::LogError(System.Object)")
            || !Calls(code[6], "UnityEngine.GUIStyle UnityEngine.GUISkin::get_error()")
            || (code[7].OpCode != OpCodes.Starg_S && code[7].OpCode != OpCodes.Starg)
            || !Equals(code[7].Operand, ctor!.Parameters[0])) return null;

        // Both paths store the result of exactly one Internal_Copy call in this.m_Ptr.
        if (code[8].OpCode != OpCodes.Ldarg_0 || code[9].OpCode != OpCodes.Ldarg_0 || code[10].OpCode != OpCodes.Ldarg_1
            || !Calls(code[11], "System.IntPtr UnityEngine.GUIStyle::Internal_Copy(UnityEngine.GUIStyle, UnityEngine.GUIStyle)")
            || code[12].OpCode != OpCodes.Stfld || code[12].Operand is not IFieldDescriptor { FullName: "System.IntPtr UnityEngine.GUIStyle::m_Ptr" }
            || code[13].OpCode != OpCodes.Ret) return null;
        return message;
    }

    private static bool Calls(CilInstruction instruction, string method) =>
        instruction.OpCode == OpCodes.Call && instruction.Operand is IMethodDescriptor target && target.FullName == method;
}
