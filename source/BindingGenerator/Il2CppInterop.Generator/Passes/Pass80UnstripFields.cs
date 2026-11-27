using AsmResolver.DotNet;
using AsmResolver.DotNet.Signatures;
using AsmResolver.PE.DotNet.Metadata.Tables;
using Il2CppInterop.Common;
using Il2CppInterop.Generator.Contexts;
using Il2CppInterop.Generator.Extensions;
using Il2CppInterop.Generator.Utils;
using Microsoft.Extensions.Logging;

namespace Il2CppInterop.Generator.Passes;

public static class Pass80UnstripFields
{
    public static void DoPass(RewriteGlobalContext context)
    {
        var fieldsUnstripped = 0;
        var fieldsIgnored = 0;

        foreach (var unityAssembly in context.UnityAssemblies.Assemblies)
        {
            var processedAssembly = context.TryGetAssemblyByName(unityAssembly.Name);
            if (processedAssembly == null) continue;
            var imports = processedAssembly.Imports;

            foreach (var unityType in unityAssembly.ManifestModule!.TopLevelTypes)
            {
                var processedType = processedAssembly.TryGetTypeByName(unityType.FullName);
                if (processedType == null) continue;

                if (unityType.IsEnum)
                    continue;// Enum fields do not get stripped.

                foreach (var unityField in unityType.Fields)
                {
                    if (unityField.IsStatic && !unityField.HasConstant())
                        continue;// Non-constant static fields might require initialization, which we can't do.
                    if (unityField.IsInstance() && (processedType.OriginalType is not null || processedType.NewType.IsReferenceType()))
                        continue;// Instance fields are only supported on newly created value types.

                    var processedField = processedType.TryGetFieldByUnityAssemblyField(unityField);
                    if (processedField != null) continue;

                    var fieldType = RestoreFixedBuffer(unityField, processedType) ??
                        Pass80UnstripMethods.ResolveTypeInNewAssemblies(context, unityField.Signature!.FieldType, imports);
                    if (fieldType == null)
                    {
                        Logger.Instance.LogTrace("Field {UnityField} on type {UnityType} has unsupported type {UnityFieldType}, the type will be unusable", unityField.ToString(), unityType.FullName, unityField.Signature.FieldType.ToString());
                        fieldsIgnored++;
                        continue;
                    }

                    var newField = new FieldDefinition(unityField.Name!,
                        (unityField.Attributes & ~FieldAttributes.FieldAccessMask) | FieldAttributes.Public, fieldType);

                    if (unityField.HasConstant()) newField.Constant = unityField.Constant;
                    if (processedType.NewType.IsExplicitLayout) newField.FieldOffset = unityField.FieldOffset;

                    processedType.NewType.Fields.Add(newField);

                    fieldsUnstripped++;
                }
            }
        }

        Logger.Instance.LogInformation("Restored {FieldsUnstripped} fields", fieldsUnstripped);
        Logger.Instance.LogInformation("Failed to restore {FieldsIgnored} fields", fieldsIgnored);
    }

    private static TypeSignature? RestoreFixedBuffer(FieldDefinition field, TypeRewriteContext owner)
    {
        if (owner.OriginalType != null || field.IsStatic ||
            !field.CustomAttributes.Any(a => a.Constructor?.DeclaringType?.FullName == "System.Runtime.CompilerServices.FixedBufferAttribute"))
            return null;

        // The length and alignment of a C# fixed buffer live on its nested storage type.
        // Restoring only the containing type gives native getters the wrong output size.
        var source = field.DeclaringType!.NestedTypes.SingleOrDefault(t => t.FullName == field.Signature!.FieldType.FullName);
        if (source?.ClassLayout is not { ClassSize: > 0 } layout ||
            source.Fields.Count != 1 || source.Fields[0].Name != "FixedElementField" ||
            source.Fields[0].Signature?.FieldType is not CorLibTypeSignature element || !element.IsPrimitive())
            return null;

        var module = owner.AssemblyContext.Imports.Module;
        var storage = owner.NewType.NestedTypes.SingleOrDefault(t => t.Name == source.Name);
        if (storage == null)
        {
            storage = new TypeDefinition(source.Namespace, source.Name, source.Attributes, module.ValueType().ToTypeDefOrRef());
            owner.NewType.NestedTypes.Add(storage);
            owner.AssemblyContext.RegisterTypeRewrite(new TypeRewriteContext(owner.AssemblyContext, null, storage));
        }
        storage.ClassLayout = new ClassLayout(layout.PackingSize, layout.ClassSize);
        if (storage.Fields.Count == 0)
            storage.Fields.Add(new FieldDefinition("FixedElementField", FieldAttributes.Public,
                module.CorLibTypeFactory.FromElementType(element.ElementType)!));
        return storage.ToTypeSignature();
    }
}
