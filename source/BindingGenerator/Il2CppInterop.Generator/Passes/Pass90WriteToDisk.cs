using System.Runtime.Versioning;
using AsmResolver;
using AsmResolver.DotNet;
using AsmResolver.DotNet.Builder;
using AsmResolver.DotNet.Signatures;
using AsmResolver.PE.DotNet.Metadata.Tables;
using Il2CppInterop.Generator.Contexts;
using Il2CppInterop.Generator.Utils;

namespace Il2CppInterop.Generator.Passes;

public static class Pass90WriteToDisk
{
    public static void DoPass(RewriteGlobalContext context, GeneratorOptions options)
    {
        var targetAttributeConstructor = typeof(TargetFrameworkAttribute).GetConstructor([typeof(string)]);

        foreach (var asmContext in context.Assemblies)
        {
            var module = asmContext.NewAssembly.ManifestModule!;

            // Add TargetFrameworkAttribute to the assembly.
            {
                var importedConstructor = (ICustomAttributeType)module.DefaultImporter.ImportMethod(targetAttributeConstructor);

                CustomAttribute targetFrameworkAttribute = new(importedConstructor, new());

                CustomAttributeArgument fixedArgument = new(module.CorLibTypeFactory.String, module.OriginalTargetRuntime.ToString());
                targetFrameworkAttribute.Signature!.FixedArguments.Add(fixedArgument);

                CustomAttributeNamedArgument namedArgument = new(
                    CustomAttributeArgumentMemberType.Property,
                    nameof(TargetFrameworkAttribute.FrameworkDisplayName),
                    module.CorLibTypeFactory.String,
                    new(module.CorLibTypeFactory.String, CorlibReferences.TargetFrameworkName));
                targetFrameworkAttribute.Signature.NamedArguments.Add(namedArgument);

                asmContext.NewAssembly.CustomAttributes.Add(targetFrameworkAttribute);
            }

            // Rewrite corlib references.
            foreach (var reference in module.AssemblyReferences)
            {
                // System.Private.CoreLib needs rewriting because references can get created during the rewrite process.
                // Keep netstandard so its framework-wide type forwarders resolve outside System.Runtime.
                if (reference.Name?.Value is "System.Private.CoreLib" or "mscorlib")
                {
                    CorlibReferences.RewriteCorlibReference(reference);
                    continue;
                }
            }

            AddRumbleLegacyGetter(module);
            RumbleGuiStyleConstructor.Restore(context, asmContext);

            // Optimize macros in all methods and assign tokens.
            foreach (var type in module.GetAllTypes())
            {
                foreach (var method in type.Methods)
                {
                    method.CilMethodBody?.Instructions.OptimizeMacros();
                    module.TokenAllocator.AssignNextAvailableToken(method);
                }
            }
        }

        var assembliesToProcess = context.Assemblies
            .Where(it => !options.AdditionalAssembliesBlacklist.Contains(it.NewAssembly.Name!));

        void Processor(AssemblyRewriteContext assemblyContext)
        {
            assemblyContext.NewAssembly.Write(
                Path.Combine(options.OutputDir ?? ".", $"{assemblyContext.NewAssembly.Name}.dll"), new ManagedPEImageBuilder(ThrowErrorListener.Instance));
        }

        if (options.Parallel)
        {
            Parallel.ForEach(assembliesToProcess, Processor);
        }
        else
        {
            foreach (var assemblyRewriteContext in assembliesToProcess)
            {
                Processor(assemblyRewriteContext);
            }
        }
    }

    private static void AddRumbleLegacyGetter(ModuleDefinition module)
    {
        switch (module.Assembly?.Name?.Value)
        {
            case "Il2CppSmartLocalization":
                AddInstanceGetter(module, "Il2CppSmartLocalization.Editor.LocalizedTextTMPro", "textObject", "TextObject",
                    targetIsStatic: false, returnType => returnType is TypeDefOrRefSignature { IsValueType: false }
                        && returnType.FullName == "Il2CppTMPro.TMP_Text"
                        && returnType.Scope?.GetAssembly()?.Name == "Unity.TextMeshPro");
                break;

            case "Il2CppRUMBLE.Runtime":
                AddInstanceGetter(module, "Il2CppRUMBLE.Recording.LCK.LCKTabletUtility", "photosFolderName", "PhotosFolderName",
                    targetIsStatic: true, returnType => returnType is CorLibTypeSignature { ElementType: ElementType.String });
                break;
        }
    }

    private static void AddInstanceGetter(ModuleDefinition module, string typeName, string oldName, string currentName,
        bool targetIsStatic, Func<TypeSignature, bool> matchesReturnType)
    {
        var type = module.TopLevelTypes.FirstOrDefault(t => t.FullName == typeName);
        if (type == null || type.IsValueType || type.GenericParameters.Count != 0
            || type.Properties.Any(p => p.Name == oldName) || type.Methods.Any(m => m.Name == "get_" + oldName))
            return;

        var targets = type.Properties.Where(p => p.Name == currentName).ToArray();
        if (targets.Length != 1 || targets[0].GetMethod is not { IsPublic: true, IsSpecialName: true } target
            || target.DeclaringType != type || target.Name != "get_" + currentName || target.IsStatic != targetIsStatic
            || target.GenericParameters.Count != 0 || target.Signature is not { } signature || targets[0].Signature is not { } targetProperty
            || !matchesReturnType(signature.ReturnType) || !matchesReturnType(targetProperty.ReturnType))
            return;

        var returnType = signature.ReturnType;
        var targetSignature = targetIsStatic ? MethodSignature.CreateStatic(returnType) : MethodSignature.CreateInstance(returnType);
        var propertySignature = targetIsStatic ? PropertySignature.CreateStatic(returnType) : PropertySignature.CreateInstance(returnType);
        if (!SignatureComparer.Default.Equals(signature, targetSignature)
            || !SignatureComparer.Default.Equals(targetProperty, propertySignature))
            return;

        var getter = new MethodDefinition("get_" + oldName, MethodAttributes.Public | MethodAttributes.HideBySig | MethodAttributes.SpecialName,
            MethodSignature.CreateInstance(returnType));
        type.Methods.Add(getter);
        getter.CilMethodBody = new();
        var instructions = getter.CilMethodBody.Instructions;
        if (!targetIsStatic)
            instructions.Add(OpCodes.Ldarg_0);
        instructions.Add(OpCodes.Call, target);
        instructions.Add(OpCodes.Ret);

        var property = new PropertyDefinition(oldName, PropertyAttributes.None, PropertySignature.CreateInstance(returnType));
        type.Properties.Add(property);
        property.GetMethod = getter;
    }
}
