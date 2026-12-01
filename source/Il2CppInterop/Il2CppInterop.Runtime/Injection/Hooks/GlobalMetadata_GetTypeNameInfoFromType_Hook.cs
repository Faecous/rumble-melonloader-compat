using System;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using Iced.Intel;
using Il2CppInterop.Common;
using Il2CppInterop.Common.XrefScans;
using Il2CppInterop.Runtime.Runtime;
using Microsoft.Extensions.Logging;
using TerraFX.Interop.Windows;
using NativeType = Il2CppInterop.Runtime.Injection.Hooks.Class_FromIl2CppType_Hook.Il2CppType;

namespace Il2CppInterop.Runtime.Injection.Hooks;

internal sealed unsafe class GlobalMetadata_GetTypeNameInfoFromType_Hook : Hook<GlobalMetadata_GetTypeNameInfoFromType_Hook.MethodDelegate>
{
    public override string TargetMethodName => "GlobalMetadata::GetTypeNameInfoFromType";
    public override MethodDelegate GetDetour() => GetTypeNameInfo;

    // Unity 6000.6 il2cpp-runtime-metadata.h. Windows x64 passes this result by address.
    [StructLayout(LayoutKind.Sequential)]
    internal struct Il2CppTypeNameInfo
    {
        internal IntPtr Image;
        internal IntPtr Namespace;
        internal IntPtr Name;
        internal IntPtr DeclaringType;
        internal IntPtr GenericContainerHandle;
        internal byte IsGeneric;
    }

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    internal delegate Il2CppTypeNameInfo* MethodDelegate(Il2CppTypeNameInfo* result, NativeType* type);

    private Il2CppTypeNameInfo* GetTypeNameInfo(Il2CppTypeNameInfo* result, NativeType* type)
    {
        if (type == null || (nint)type->data >= 0 ||
            type->type is not (Il2CppTypeEnum.IL2CPP_TYPE_CLASS or Il2CppTypeEnum.IL2CPP_TYPE_VALUETYPE) ||
            !InjectorHelpers.s_InjectedClasses.TryGetValue((nint)type->data, out var classPointer))
            return Original(result, type);

        var klass = UnityVersionHandler.Wrap((Il2CppClass*)classPointer);
        *result = default;
        result->Image = (IntPtr)klass.Image;
        result->Namespace = klass.Namespace;
        result->Name = klass.Name;
        if (klass.DeclaringType != null)
            result->DeclaringType = UnityVersionHandler.Wrap(klass.DeclaringType).ByValArg.Pointer;
        return result;
    }

    public override void TargetMethodNotFound() =>
        Logger.Instance.LogWarning("Could not verify {MethodName}. Type-name lookups on injected classes are unprotected.", TargetMethodName);

    public override IntPtr FindTargetMethod()
    {
        if (!OperatingSystem.IsWindowsVersionAtLeast(6, 1) || sizeof(Il2CppTypeNameInfo) != 48 ||
            !InjectorHelpers.TryGetIl2CppExport(nameof(IL2CPP.il2cpp_type_get_name), out var api))
            return IntPtr.Zero;

        const uint executableRead = PAGE.PAGE_EXECUTE_READ | PAGE.PAGE_EXECUTE_READWRITE | PAGE.PAGE_EXECUTE_WRITECOPY;
        var regions = MemoryUtils.GetModuleRegions(InjectorHelpers.Il2CppModule)
            .Where(r => r.State == MEM.MEM_COMMIT && (r.Protect & PAGE.PAGE_GUARD) == 0 && (r.Protect & executableRead) != 0)
            .ToArray();
        bool CanReadCode(nint address, int length) => regions.Any(r =>
            (nuint)length <= r.RegionSize && (nuint)(address - (nint)r.BaseAddress) <= r.RegionSize - (nuint)length);

        // JumpTargets reads at most 1000 bytes. Keep each walk inside readable GameAssembly code.
        const int walkLength = 1000;
        const int prologueLength = 96;
        if (!CanReadCode(api, walkLength)) return IntPtr.Zero;
        try
        {
            var getName = XrefScannerLowLevel.JumpTargets(api).FirstOrDefault();
            if (!CanReadCode(getName, walkLength)) return IntPtr.Zero;
            var formatter = XrefScannerLowLevel.JumpTargets(getName).SingleOrDefault();
            if (!CanReadCode(formatter, walkLength)) return IntPtr.Zero;
            return XrefScannerLowLevel.JumpTargets(formatter).Distinct()
                .Where(target => CanReadCode(target, prologueLength) && MatchesTypeNameInfo(target, prologueLength))
                .SingleOrDefault();
        }
        catch (InvalidOperationException) { return IntPtr.Zero; } // Ambiguous call chain or signature.
        catch (ArgumentOutOfRangeException) { return IntPtr.Zero; } // Unsupported branch encoding.
    }

    private static bool MatchesTypeNameInfo(nint target, int length)
    {
        using var bytes = new UnmanagedMemoryStream((byte*)target, length);
        var decoder = Decoder.Create(64, new StreamCodeReader(bytes));
        bool readsTypeKind = false, zeroedXmm0 = false;
        int clearedChunks = 0;
        for (int i = 0; i < 16; ++i)
        {
            decoder.Decode(out var op);
            if (op.IsInvalid || op.FlowControl != FlowControl.Next) break;
            if (op.Code == Code.Movsx_r32_rm8 && op.Op0Register == Register.EAX && op.Op1Kind == OpKind.Memory &&
                op.MemoryBase == Register.RDX && op.MemoryIndex == Register.None && op.MemoryDisplacement64 == 10)
                readsTypeKind = true;
            if (op.Code == Code.Xorps_xmm_xmmm128 && op.Op0Register == Register.XMM0 && op.Op1Register == Register.XMM0)
                zeroedXmm0 = true;
            if (zeroedXmm0 && op.Code == Code.Movups_xmmm128_xmm && op.Op0Kind == OpKind.Memory &&
                op.Op1Register == Register.XMM0 && op.MemoryBase == Register.RCX && op.MemoryIndex == Register.None)
                clearedChunks |= op.MemoryDisplacement64 switch { 0 => 1, 16 => 2, 32 => 4, _ => 0 };
            if (readsTypeKind && clearedChunks == 7) return true;
        }
        return false;
    }
}
