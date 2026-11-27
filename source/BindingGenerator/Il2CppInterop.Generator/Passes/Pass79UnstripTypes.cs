using AsmResolver.DotNet;
using AsmResolver.DotNet.Signatures;
using AsmResolver.PE.DotNet.Metadata.Tables;
using Il2CppInterop.Common;
using Il2CppInterop.Generator.Contexts;
using Il2CppInterop.Generator.Extensions;
using Il2CppInterop.Generator.Utils;
using Microsoft.Extensions.Logging;

namespace Il2CppInterop.Generator.Passes;

public static class Pass79UnstripTypes
{
    public static void DoPass(RewriteGlobalContext context)
    {
        var restored = new Dictionary<TypeDefinition, AssemblyRewriteContext>();

        foreach (var unityAssembly in context.UnityAssemblies.Assemblies)
        {
            var processedAssembly = context.TryGetAssemblyByName(unityAssembly.Name);
            if (processedAssembly == null)
            {
                var newAssembly = new AssemblyDefinition(unityAssembly.Name, unityAssembly.Version);
                newAssembly.Modules.Add(new ModuleDefinition(unityAssembly.ManifestModule!.Name));
                var newContext = new AssemblyRewriteContext(context, unityAssembly,
                    newAssembly);
                context.AddAssemblyContext(unityAssembly.Name!, newContext);
                processedAssembly = newContext;
            }

            var imports = processedAssembly.Imports;

            foreach (var unityType in unityAssembly.ManifestModule!.TopLevelTypes)
                ProcessType(processedAssembly, unityType, null, imports, restored);
        }

        RemoveUnusableRestorations(context, restored);
        Logger.Instance.LogTrace("Unstripped {UnstrippedTypeCount} types", restored.Count);
    }

    private static void ProcessType(AssemblyRewriteContext processedAssembly, TypeDefinition unityType,
        TypeDefinition? enclosingNewType, RuntimeAssemblyReferences imports, Dictionary<TypeDefinition, AssemblyRewriteContext> restored)
    {
        if (unityType.Name == "<Module>")
            return;

        // Don't unstrip delegates, the il2cpp runtime methods are stripped and we cannot recover them
        if (unityType.BaseType != null && unityType.BaseType.FullName == "System.MulticastDelegate")
            return;
        var newModule = processedAssembly.NewAssembly.ManifestModule!;
        var processedType = enclosingNewType == null
            ? processedAssembly.TryGetTypeByName(unityType.FullName)?.NewType
            : enclosingNewType.NestedTypes.SingleOrDefault(it => it.Name == unityType.Name);
        if (unityType.IsEnum)
        {
            if (processedType != null) return;

            var clonedType = CloneEnum(unityType, imports);
            if (enclosingNewType == null)
            {
                newModule.TopLevelTypes.Add(clonedType);
            }
            else
            {
                enclosingNewType.NestedTypes.Add(clonedType);
            }

            processedAssembly.RegisterTypeRewrite(new TypeRewriteContext(processedAssembly, null, clonedType));
            restored.Add(clonedType, processedAssembly);

            return;
        }

        if (processedType == null && !unityType.IsEnum && !HasNonBlittableFields(unityType) &&
            !unityType.HasGenericParameters()) // restore all types even if it would be not entirely correct
        {
            var clonedType = new TypeDefinition(unityType.Namespace, unityType.Name, ForcePublic(unityType.Attributes), unityType.BaseType == null ? null : newModule.DefaultImporter.ImportType(unityType.BaseType));
            if (enclosingNewType == null)
            {
                newModule.TopLevelTypes.Add(clonedType);
            }
            else
            {
                enclosingNewType.NestedTypes.Add(clonedType);
            }

            // Unity assemblies sometimes have struct layouts on classes.
            // This gets overlooked on mono but not on coreclr.
            if (!clonedType.IsValueType() && (clonedType.IsExplicitLayout || clonedType.IsSequentialLayout))
            {
                clonedType.IsExplicitLayout = clonedType.IsSequentialLayout = false;
                clonedType.IsAutoLayout = true;
            }

            processedAssembly.RegisterTypeRewrite(new TypeRewriteContext(processedAssembly, null, clonedType));
            restored.Add(clonedType, processedAssembly);
            processedType = clonedType;
        }

        // A stripped parent with no generated definition cannot own nested types.
        if (processedType == null)
            return;

        foreach (var nestedUnityType in unityType.NestedTypes)
            ProcessType(processedAssembly, nestedUnityType, processedType, imports, restored);
    }

    private static void RemoveUnusableRestorations(RewriteGlobalContext context,
        Dictionary<TypeDefinition, AssemblyRewriteContext> restored)
    {
        var definitions = context.Assemblies.ToDictionary(assembly => assembly.NewAssembly.Name!.Value,
            assembly => assembly.NewAssembly.ManifestModule!.GetAllTypes().ToDictionary(type => type.FullName));

        bool MissingFromGeneratedAssembly(ITypeDefOrRef type, out TypeDefinition? definition)
        {
            // A nested TypeRef is scoped to its enclosing type. Look up the assembly of the outer type.
            var outerType = type;
            while (outerType.DeclaringType is { } parent)
                outerType = parent;

            var scope = outerType.ToTypeSignature().Scope?.Name;
            if (scope?.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) == true)
                scope = scope.Substring(0, scope.Length - 4);

            definition = null;
            return scope != null && definitions.TryGetValue(scope, out var types) &&
                   !types.TryGetValue(type.FullName, out definition);
        }

        bool InvalidBaseSignature(TypeSignature signature)
        {
            if (signature is TypeDefOrRefSignature plain)
                return MissingFromGeneratedAssembly(plain.Type, out var target) ||
                       (target != null && signature.IsValueType != target.IsValueType());
            if (signature is not GenericInstanceTypeSignature generic)
                return false;
            if (MissingFromGeneratedAssembly(generic.GenericType, out var definition) ||
                generic.TypeArguments.Any(InvalidBaseSignature))
                return true;
            if (definition == null)
                return false;
            if (definition.GenericParameters.Count != generic.TypeArguments.Count)
                return true;

            for (var index = 0; index < definition.GenericParameters.Count; index++)
            {
                if (!definition.GenericParameters[index].HasDefaultConstructorConstraint ||
                    generic.TypeArguments[index] is not TypeDefOrRefSignature argument || argument.IsValueType)
                    continue;

                MissingFromGeneratedAssembly(argument.Type, out var argumentType);
                if (argumentType != null && !argumentType.Methods.Any(method =>
                    method.IsPublic && method.IsConstructor && !method.IsStatic && method.Parameters.Count == 0))
                    return true;
            }

            return false;
        }

        static bool RequiresFrameworkOverrides(TypeDefinition type)
        {
            if (type.IsAbstract || type.BaseType?.ToTypeSignature() is not TypeDefOrRefSignature baseType ||
                baseType.Scope?.Name != "netstandard")
                return false;

            // Restored classes have no native method table to implement abstract CLR framework slots.
            var frameworkBase = Type.GetType(baseType.FullName + ", netstandard", throwOnError: false);
            if (frameworkBase?.IsAbstract != true)
                return false;

            const System.Reflection.BindingFlags instanceMethods = System.Reflection.BindingFlags.Public |
                System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance;
            return frameworkBase.GetMethods(instanceMethods).Any(method => method.IsAbstract);
        }

        void RemoveRestoredType(TypeDefinition type)
        {
            var assembly = restored[type];
            foreach (var nested in type.NestedTypes.ToArray())
                RemoveRestoredType(nested);

            definitions[assembly.NewAssembly.Name!.Value].Remove(type.FullName);
            assembly.ForgetUnstrippedType(type);
            restored.Remove(type);

            if (type.DeclaringType != null)
                type.DeclaringType.NestedTypes.Remove(type);
            else
                assembly.NewAssembly.ManifestModule!.TopLevelTypes.Remove(type);
        }

        // Check after processing every Unity assembly. Dropping a base can invalidate descendants in another module.
        while (true)
        {
            var rejected = restored.Keys.Where(type => type.BaseType != null &&
                (InvalidBaseSignature(type.BaseType.ToTypeSignature()) || RequiresFrameworkOverrides(type))).ToArray();
            if (rejected.Length == 0)
                return;

            foreach (var type in rejected)
                if (restored.ContainsKey(type))
                    RemoveRestoredType(type);
        }
    }

    private static TypeDefinition CloneEnum(TypeDefinition sourceEnum, RuntimeAssemblyReferences imports)
    {
        var newType = new TypeDefinition(sourceEnum.Namespace, sourceEnum.Name, ForcePublic(sourceEnum.Attributes),
            imports.Module.Enum().ToTypeDefOrRef());
        foreach (var sourceEnumField in sourceEnum.Fields)
        {
            TypeSignature fieldType = sourceEnumField.Name == "value__"
                ? imports.Module.ImportCorlibReference(sourceEnumField.Signature!.FieldType.FullName)
                : newType.ToTypeSignature();
            var newField = new FieldDefinition(sourceEnumField.Name, sourceEnumField.Attributes, new FieldSignature(fieldType));
            newField.Constant = sourceEnumField.Constant;
            newType.Fields.Add(newField);
        }

        return newType;
    }

    private static bool HasNonBlittableFields(TypeDefinition type)
    {
        if (!type.IsValueType()) return false;

        var typeSignature = type.ToTypeSignature();
        foreach (var fieldDefinition in type.Fields)
        {
            if (fieldDefinition.IsStatic || SignatureComparer.Default.Equals(fieldDefinition.Signature?.FieldType, typeSignature))
                continue;

            if (!fieldDefinition.Signature!.FieldType.IsValueType())
                return true;

            if (fieldDefinition.Signature.FieldType.Namespace?.StartsWith("System") ?? false &&
                HasNonBlittableFields(fieldDefinition.Signature.FieldType.Resolve()))
                return true;
        }

        return false;
    }

    private static TypeAttributes ForcePublic(TypeAttributes typeAttributes)
    {
        var visibility = typeAttributes & TypeAttributes.VisibilityMask;
        if (visibility == 0 || visibility == TypeAttributes.Public)
            return typeAttributes | TypeAttributes.Public;

        return (typeAttributes & ~TypeAttributes.VisibilityMask) | TypeAttributes.NestedPublic;
    }
}
