using System.Diagnostics;
using AsmResolver;
using AsmResolver.DotNet;
using AsmResolver.DotNet.Code.Cil;
using AsmResolver.DotNet.Collections;
using AsmResolver.DotNet.Signatures;
using AsmResolver.PE.DotNet.Cil;
using AsmResolver.PE.DotNet.Metadata.Tables;
using Il2CppInterop.Generator.Contexts;
using Il2CppInterop.Generator.Passes;

namespace Il2CppInterop.Generator.Utils;

public static class UnstripTranslator
{
    public static bool TranslateMethod(MethodDefinition original, MethodDefinition target,
        TypeRewriteContext typeRewriteContext, RuntimeAssemblyReferences imports)
    {
        if (original.CilMethodBody is null)
            return true;

        target.CilMethodBody = new();

        // Expand first so all uses of a local identify the same CilLocalVariable.
        // The final write pass optimizes branches and local opcodes again.
        original.CilMethodBody.Instructions.ExpandMacros();
        var globalContext = typeRewriteContext.AssemblyContext.GlobalContext;
        var managedSpanCalls = new HashSet<CilInstruction>();
        var managedSpans = original.CilMethodBody.LocalVariables
            .Where(local => IsManagedStringSpan(original.CilMethodBody, local, managedSpanCalls)).ToHashSet();
        var nativeSpans = new NativeSpanPinning(original.CilMethodBody, target.CilMethodBody, managedSpanCalls, globalContext, imports);
        Dictionary<CilLocalVariable, CilLocalVariable> localVariableMap = new();
        foreach (var variableDefinition in original.CilMethodBody.LocalVariables)
        {
            var variableType = nativeSpans.IsNativePointer(variableDefinition)
                ? imports.Module.CorLibTypeFactory.IntPtr
                : managedSpans.Contains(variableDefinition)
                    ? imports.Module.DefaultImporter.ImportTypeSignature(variableDefinition.VariableType)
                    : Pass80UnstripMethods.ResolveTypeInNewAssemblies(globalContext, variableDefinition.VariableType, imports);
            if (variableType == null)
                return false;
            var newVariableDefinition = new CilLocalVariable(variableType);
            target.CilMethodBody.LocalVariables.Add(newVariableDefinition);
            localVariableMap.Add(variableDefinition, newVariableDefinition);
        }

        List<KeyValuePair<CilInstructionLabel, CilInstructionLabel>> labelMap = new();
        Dictionary<CilInstruction, CilInstruction> instructionMap = new();

        var targetBuilder = target.CilMethodBody.Instructions;
        foreach (var bodyInstruction in original.CilMethodBody.Instructions)
        {
            if (nativeSpans.Emit(bodyInstruction, target.CilMethodBody, localVariableMap, imports) is { } nativeAccess)
            {
                instructionMap.Add(bodyInstruction, nativeAccess);
                continue;
            }
            if (bodyInstruction.Operand is null)
            {
                CilInstruction newInstruction;
                switch (bodyInstruction.OpCode.Code)
                {
                    case CilCode.Ldlen:
                        //This is Il2CppArrayBase.Length
                        newInstruction = targetBuilder.Add(OpCodes.Callvirt,
                            imports.Module.DefaultImporter.ImportMethod(imports.Il2CppArrayBase_get_Length.Value));
                        break;

                    case CilCode.Ldelem_Ref:
                        //This is Il2CppReferenceArray<T>.get_Item but the T is not known because the operand is null.
                        return false;

                    case CilCode.Stelem_Ref:
                        //This is Il2CppReferenceArray<T>.set_Item but the T is not known because the operand is null.
                        return false;

                    case CilCode.Ldelem_I1:
                    case CilCode.Ldelem_I2:
                    case CilCode.Ldelem_I4:
                    case CilCode.Ldelem_U4:
                        //This is Il2CppArrayBase<T>.get_Item but the T could be either the cooresponding primitive or an enum.
                        return false;

                    case CilCode.Ldelem_U1:
                        //This is Il2CppArrayBase<T>.get_Item but the T could be either byte, bool, or an enum.
                        return false;

                    case CilCode.Ldelem_U2:
                        //This is Il2CppArrayBase<T>.get_Item but the T could be either ushort, char, or an enum.
                        return false;

                    case CilCode.Ldelem_I8:
                        //This is Il2CppArrayBase<T>.get_Item but the T could be either signed, unsigned, or an enum.
                        return false;

                    case CilCode.Ldelem_I:
                        //This is Il2CppArrayBase<T>.get_Item but the T could be either signed, unsigned, or a pointer.
                        return false;

                    case CilCode.Ldelem_R4:
                        {
                            var getMethod = imports.Il2CppArrayBase_get_Item.Get(imports.Module.CorLibTypeFactory.Single);
                            newInstruction = targetBuilder.Add(OpCodes.Callvirt, imports.Module.DefaultImporter.ImportMethod(getMethod));
                        }
                        break;

                    case CilCode.Ldelem_R8:
                        {
                            var getMethod = imports.Il2CppArrayBase_get_Item.Get(imports.Module.CorLibTypeFactory.Double);
                            newInstruction = targetBuilder.Add(OpCodes.Callvirt, imports.Module.DefaultImporter.ImportMethod(getMethod));
                        }
                        break;

                    case >= CilCode.Stelem_I and <= CilCode.Stelem_I8:
                        //This is Il2CppStructArray<T>.set_Item
                        return false;

                    case CilCode.Stelem_R4:
                        {
                            var setMethod = imports.Il2CppArrayBase_set_Item.Get(imports.Module.CorLibTypeFactory.Single);
                            newInstruction = targetBuilder.Add(OpCodes.Callvirt, imports.Module.DefaultImporter.ImportMethod(setMethod));
                        }
                        break;

                    case CilCode.Stelem_R8:
                        {
                            var setMethod = imports.Il2CppArrayBase_set_Item.Get(imports.Module.CorLibTypeFactory.Double);
                            newInstruction = targetBuilder.Add(OpCodes.Callvirt, imports.Module.DefaultImporter.ImportMethod(setMethod));
                        }
                        break;

                    case >= CilCode.Ldind_I1 and <= CilCode.Ldind_Ref:
                        //This is for by ref parameters
                        goto default;

                    case >= CilCode.Stind_Ref and <= CilCode.Stind_R8:
                        //This is for by ref parameters
                        goto default;

                    default:
                        //Noop, ldnull, ldarg_0, mul, add, etc.
                        newInstruction = targetBuilder.Add(bodyInstruction.OpCode);
                        break;
                }

                instructionMap.Add(bodyInstruction, newInstruction);
            }
            else if (bodyInstruction.OpCode.OperandType == CilOperandType.InlineField)
            {
                // This code doesn't handle fields in the corlib types well.
                // Static fields are fine, but references to instance fields can't be redirected.

                var fieldArg = (IFieldDescriptor)bodyInstruction.Operand;
                var useSystemCorlibType = fieldArg.Signature?.HasThis ?? true;
                var fieldDeclarer =
                    Pass80UnstripMethods.ResolveTypeInNewAssembliesRaw(globalContext, fieldArg.DeclaringType!.ToTypeSignature(), imports, useSystemCorlibType);
                if (fieldDeclarer == null)
                    return false;
                var fieldDeclarerDefinition = fieldDeclarer.Resolve();
                if (fieldDeclarerDefinition == null)
                    return false;

                var fieldDeclarerContext = globalContext.GetContextForNewType(fieldDeclarerDefinition);
                var propertyName = fieldDeclarerContext.Fields.SingleOrDefault(it => it.OriginalField.Name == fieldArg.Name)?.UnmangledName;

                var newField = fieldDeclarerDefinition.Fields.SingleOrDefault(it => it.Name == fieldArg.Name)
                    ?? fieldDeclarerDefinition.Fields.SingleOrDefault(it => it.Name == propertyName);
                if (newField != null)
                {
                    var newInstruction = targetBuilder.Add(bodyInstruction.OpCode, imports.Module.DefaultImporter.ImportField(newField));
                    instructionMap.Add(bodyInstruction, newInstruction);
                }
                else
                {
                    if (propertyName == null)
                    {
                        return false;
                    }
                    else if (bodyInstruction.OpCode == OpCodes.Ldfld || bodyInstruction.OpCode == OpCodes.Ldsfld)
                    {
                        var getterMethod = fieldDeclarerDefinition.Properties
                            .SingleOrDefault(it => it.Name == propertyName)?.GetMethod;
                        if (getterMethod == null)
                            return false;

                        var newInstruction = targetBuilder.Add(OpCodes.Call, imports.Module.DefaultImporter.ImportMethod(getterMethod));
                        instructionMap.Add(bodyInstruction, newInstruction);
                    }
                    else if (bodyInstruction.OpCode == OpCodes.Stfld || bodyInstruction.OpCode == OpCodes.Stsfld)
                    {
                        var setterMethod = fieldDeclarerDefinition.Properties
                            .SingleOrDefault(it => it.Name == propertyName)?.SetMethod;
                        if (setterMethod == null)
                            return false;

                        var newInstruction = targetBuilder.Add(OpCodes.Call, imports.Module.DefaultImporter.ImportMethod(setterMethod));
                        instructionMap.Add(bodyInstruction, newInstruction);
                    }
                    else
                    {
                        //Ldflda, Ldsflda
                        return false;
                    }
                }
            }
            else if (bodyInstruction.OpCode.OperandType == CilOperandType.InlineMethod)
            {
                // This code doesn't handle methods in the corlib types well.
                // Static methods are fine, but references to instance methods can't be redirected.

                var methodArg = (IMethodDescriptor)bodyInstruction.Operand;
                if (managedSpanCalls.Contains(bodyInstruction))
                {
                    var managedCall = imports.Module.DefaultImporter.ImportMethod(methodArg);
                    instructionMap.Add(bodyInstruction, targetBuilder.Add(bodyInstruction.OpCode, managedCall));
                    continue;
                }
                var useSystemCorlibType = methodArg.Signature?.HasThis ?? true;
                var methodDeclarer =
                    Pass80UnstripMethods.ResolveTypeInNewAssemblies(globalContext, methodArg.DeclaringType?.ToTypeSignature(), imports, useSystemCorlibType);
                if (methodDeclarer == null)
                    return false;

                var newReturnType =
                    Pass80UnstripMethods.ResolveTypeInNewAssemblies(globalContext, methodArg.Signature?.ReturnType, imports);
                if (newReturnType == null)
                    return false;

                var newMethodSignature = methodArg.Signature!.HasThis
                    ? MethodSignature.CreateInstance(newReturnType, methodArg.Signature.GenericParameterCount)
                    : MethodSignature.CreateStatic(newReturnType, methodArg.Signature.GenericParameterCount);
                foreach (var methodArgParameter in methodArg.Signature.ParameterTypes)
                {
                    var newParamType = Pass80UnstripMethods.ResolveTypeInNewAssemblies(globalContext,
                        methodArgParameter, imports);
                    if (newParamType == null)
                        return false;

                    newMethodSignature.ParameterTypes.Add(newParamType);
                }

                var memberReference = new MemberReference(methodDeclarer.ToTypeDefOrRef(), methodArg.Name, newMethodSignature);

                IMethodDescriptor newMethod;
                if (methodArg is MethodSpecification genericMethod)
                {
                    if (genericMethod.Signature is null)
                        return false;

                    TypeSignature[] typeArguments = new TypeSignature[genericMethod.Signature.TypeArguments.Count];
                    for (var i = 0; i < genericMethod.Signature.TypeArguments.Count; i++)
                    {
                        var newTypeArgument = Pass80UnstripMethods.ResolveTypeInNewAssemblies(globalContext, genericMethod.Signature.TypeArguments[i], imports);
                        if (newTypeArgument == null)
                            return false;

                        typeArguments[i] = newTypeArgument;
                    }

                    newMethod = memberReference.MakeGenericInstanceMethod(typeArguments);
                }
                else
                {
                    newMethod = memberReference;
                }

                var importedMethod = imports.Module.DefaultImporter.ImportMethod(newMethod);
                if (bodyInstruction.OpCode.Code is CilCode.Call or CilCode.Callvirt &&
                    targetBuilder.Count > 0 && targetBuilder[targetBuilder.Count - 1].OpCode.Code == CilCode.Ldstr &&
                    newMethodSignature.ParameterTypes.LastOrDefault() is { FullName: "Il2CppSystem.Object" } objectType)
                {
                    // The literal is a CLR string. Convert it on this fall-through path.
                    // A branch directly to the original call can already supply a native object.
                    var signature = MethodSignature.CreateStatic(objectType, imports.Module.CorLibTypeFactory.String);
                    var conversion = objectType.Resolve()?.Methods.FirstOrDefault(m => m.Name == "op_Implicit" &&
                        SignatureComparer.Default.Equals(m.Signature, signature));
                    if (conversion == null) return false;
                    targetBuilder.Add(OpCodes.Call, imports.Module.DefaultImporter.ImportMethod(conversion));
                }
                CilInstruction newInstruction;
                if (methodArg.FullName == "System.Boolean System.Enum::HasFlag(System.Enum)" &&
                    methodArg.DeclaringType?.Scope?.Name?.ToString() is "mscorlib" or "System.Runtime" or "netstandard" or "System.Private.CoreLib")
                {
                    // A constrained receiver is a managed pointer. Only ordinary object calls
                    // can use the two enum representations handled below.
                    if (bodyInstruction.OpCode.Code is not (CilCode.Call or CilCode.Callvirt) ||
                        targetBuilder.Count > 0 && targetBuilder[targetBuilder.Count - 1].OpCode.OpCodeType == CilOpCodeType.Prefix)
                        return false;

                    newInstruction = EmitEnumHasFlag(target.CilMethodBody, imports.Module, importedMethod);
                }
                else
                {
                    newInstruction = targetBuilder.Add(bodyInstruction.OpCode, importedMethod);
                }
                instructionMap.Add(bodyInstruction, newInstruction);
            }
            else if (bodyInstruction.OpCode.OperandType == CilOperandType.InlineType)
            {
                var targetType = Pass80UnstripMethods.ResolveTypeInNewAssemblies(globalContext, ((ITypeDefOrRef)bodyInstruction.Operand).ToTypeSignature(), imports);
                if (targetType == null)
                    return false;

                if ((bodyInstruction.OpCode == OpCodes.Castclass && !targetType.IsValueType) ||
                    (bodyInstruction.OpCode == OpCodes.Unbox_Any && targetType is GenericParameterSignature))
                {
                    // Compilers use unbox.any for casting to generic parameter types.
                    // Castclass is only used for reference types.
                    // Both can be translated to Il2CppObjectBase.Cast<T>().
                    var newInstruction = targetBuilder.Add(OpCodes.Call,
                        imports.Module.DefaultImporter.ImportMethod(imports.Il2CppObjectBase_Cast.Value.MakeGenericInstanceMethod(targetType)));
                    instructionMap.Add(bodyInstruction, newInstruction);
                }
                else if (bodyInstruction.OpCode == OpCodes.Isinst && !targetType.IsValueType)
                {
                    var newInstruction = targetBuilder.Add(OpCodes.Call,
                        imports.Module.DefaultImporter.ImportMethod(imports.Il2CppObjectBase_TryCast.Value.MakeGenericInstanceMethod(targetType)));
                    instructionMap.Add(bodyInstruction, newInstruction);
                }
                else if (bodyInstruction.OpCode == OpCodes.Newarr)
                {
                    var newInstruction = targetBuilder.Add(OpCodes.Conv_I8);

                    ITypeDefOrRef il2cppTypeArray;
                    if (targetType.IsValueType)
                    {
                        return false;
                    }
                    else if (targetType.FullName == "System.String")
                    {
                        il2cppTypeArray = imports.Il2CppStringArray.ToTypeDefOrRef();
                    }
                    else
                    {
                        il2cppTypeArray = imports.Il2CppReferenceArray.MakeGenericInstanceType(targetType).ToTypeDefOrRef();
                    }
                    targetBuilder.Add(OpCodes.Newobj, imports.Module.DefaultImporter.ImportMethod(
                        ReferenceCreator.CreateInstanceMethodReference(".ctor", imports.Module.Void(), il2cppTypeArray, imports.Module.Long())));
                    instructionMap.Add(bodyInstruction, newInstruction);
                }
                else if (bodyInstruction.OpCode == OpCodes.Ldelema)
                {
                    // Not implemented
                    return false;
                }
                else if (bodyInstruction.OpCode == OpCodes.Ldelem)
                {
                    var getMethod = imports.Il2CppArrayBase_get_Item.Get(targetType);
                    var newInstruction = targetBuilder.Add(OpCodes.Callvirt, imports.Module.DefaultImporter.ImportMethod(getMethod));
                    instructionMap.Add(bodyInstruction, newInstruction);
                }
                else if (bodyInstruction.OpCode == OpCodes.Stelem)
                {
                    var setMethod = imports.Il2CppArrayBase_set_Item.Get(targetType);
                    var newInstruction = targetBuilder.Add(OpCodes.Callvirt, imports.Module.DefaultImporter.ImportMethod(setMethod));
                    instructionMap.Add(bodyInstruction, newInstruction);
                }
                else
                {
                    var newInstruction = targetBuilder.Add(bodyInstruction.OpCode, targetType.ToTypeDefOrRef());
                    instructionMap.Add(bodyInstruction, newInstruction);
                }
            }
            else if (bodyInstruction.OpCode.OperandType == CilOperandType.InlineSig)
            {
                // todo: rewrite sig if this ever happens in unity types
                return false;
            }
            else if (bodyInstruction.OpCode.OperandType == CilOperandType.InlineTok)
            {
                Debug.Assert(bodyInstruction.OpCode.Code is CilCode.Ldtoken);
                switch (bodyInstruction.Operand)
                {
                    case ITypeDefOrRef typeDefOrRef:
                        {
                            var targetTok = Pass80UnstripMethods.ResolveTypeInNewAssemblies(globalContext, typeDefOrRef.ToTypeSignature(), imports);
                            if (targetTok == null)
                                return false;

                            var newInstruction = targetBuilder.Add(OpCodes.Call,
                                imports.Module.DefaultImporter.ImportMethod(imports.Il2CppSystemRuntimeTypeHandleGetRuntimeTypeHandle.Value.MakeGenericInstanceMethod(targetTok)));
                            instructionMap.Add(bodyInstruction, newInstruction);
                        }
                        break;
                    default:
                        // Ldtoken is also used for members, which is not implemented.
                        return false;
                }
            }
            else if (bodyInstruction.OpCode.OperandType is CilOperandType.InlineSwitch && bodyInstruction.Operand is IReadOnlyList<ICilLabel> labels)
            {
                List<ICilLabel> newLabels = new(labels.Count);
                for (var i = 0; i < labels.Count; i++)
                {
                    if (labels[i] is CilInstructionLabel oldLabel)
                    {
                        var newLabel = new CilInstructionLabel();
                        labelMap.Add(new(oldLabel, newLabel));
                        newLabels.Add(newLabel);
                    }
                    else
                    {
                        return false;
                    }
                }
                var newInstruction = targetBuilder.Add(bodyInstruction.OpCode, newLabels);
                instructionMap.Add(bodyInstruction, newInstruction);
            }
            else if (bodyInstruction.Operand is string or Utf8String
                || bodyInstruction.Operand.GetType().IsPrimitive)
            {
                var newInstruction = new CilInstruction(bodyInstruction.OpCode, bodyInstruction.Operand);
                targetBuilder.Add(newInstruction);
                instructionMap.Add(bodyInstruction, newInstruction);
            }
            else if (bodyInstruction.Operand is Parameter parameter)
            {
                var newInstruction = targetBuilder.Add(bodyInstruction.OpCode, target.Parameters.GetBySignatureIndex(parameter.MethodSignatureIndex));
                instructionMap.Add(bodyInstruction, newInstruction);
            }
            else if (bodyInstruction.Operand is CilLocalVariable localVariable)
            {
                var newInstruction = targetBuilder.Add(bodyInstruction.OpCode, localVariableMap[localVariable]);
                instructionMap.Add(bodyInstruction, newInstruction);
            }
            else if (bodyInstruction.Operand is CilInstructionLabel label)
            {
                var newLabel = new CilInstructionLabel();
                labelMap.Add(new(label, newLabel));
                var newInstruction = targetBuilder.Add(bodyInstruction.OpCode, newLabel);
                instructionMap.Add(bodyInstruction, newInstruction);
            }
            else
            {
                return false;
            }
        }

        foreach ((var oldLabel, var newLabel) in labelMap)
        {
            newLabel.Instruction = instructionMap[oldLabel.Instruction!];
        }

        // Copy exception handlers
        foreach (var exceptionHandler in original.CilMethodBody.ExceptionHandlers)
        {
            var newExceptionHandler = new CilExceptionHandler
            {
                HandlerType = exceptionHandler.HandlerType
            };

            switch (exceptionHandler.TryStart)
            {
                case null:
                    break;
                case CilInstructionLabel { Instruction: not null } tryStart:
                    newExceptionHandler.TryStart = new CilInstructionLabel(instructionMap[tryStart.Instruction]);
                    break;
                default:
                    return false;
            }

            switch (exceptionHandler.TryEnd)
            {
                case null:
                    break;
                case CilInstructionLabel { Instruction: not null } tryEnd:
                    newExceptionHandler.TryEnd = new CilInstructionLabel(instructionMap[tryEnd.Instruction]);
                    break;
                default:
                    return false;
            }

            switch (exceptionHandler.HandlerStart)
            {
                case null:
                    break;
                case CilInstructionLabel { Instruction: not null } handlerStart:
                    newExceptionHandler.HandlerStart = new CilInstructionLabel(instructionMap[handlerStart.Instruction]);
                    break;
                default:
                    return false;
            }

            switch (exceptionHandler.HandlerEnd)
            {
                case null:
                    break;
                case CilInstructionLabel { Instruction: not null } handlerEnd:
                    newExceptionHandler.HandlerEnd = new CilInstructionLabel(instructionMap[handlerEnd.Instruction]);
                    break;
                default:
                    return false;
            }

            switch (exceptionHandler.FilterStart)
            {
                case null:
                    break;
                case CilInstructionLabel { Instruction: not null } filterStart:
                    newExceptionHandler.FilterStart = new CilInstructionLabel(instructionMap[filterStart.Instruction]);
                    break;
                default:
                    return false;
            }

            switch (exceptionHandler.ExceptionType?.ToTypeSignature())
            {
                case null:
                    break;
                case CorLibTypeSignature { ElementType: ElementType.Object }:
                    newExceptionHandler.ExceptionType = imports.Module.CorLibTypeFactory.Object.ToTypeDefOrRef();
                    break;
                default:
                    // In the future, we will throw exact exceptions, but we don't right now,
                    // so attempting to catch a specific exception type will always fail.
                    return false;
            }

            target.CilMethodBody.ExceptionHandlers.Add(newExceptionHandler);
        }

        return true;
    }

    private static bool IsManagedStringSpan(CilMethodBody body, CilLocalVariable local, HashSet<CilInstruction> managedCalls)
    {
        const string span = "System.ReadOnlySpan`1<System.Char>";
        if (local.VariableType.FullName != span)
            return false;

        // Unity pins a span over a CLR string before passing its pointer and length to an icall.
        // Keep the span, its producer and its consumers in that same runtime. A boxed IL2CPP
        // span cannot be addressed as a CLR value type, even if its method names match.
        var calls = new List<CilInstruction>();
        var instructions = body.Instructions;
        for (int i = 0; i < instructions.Count; i++)
        {
            var instruction = instructions[i];
            if (instruction.Operand != local)
                continue;

            bool store = instruction.OpCode.Code == CilCode.Stloc;
            if (!store && instruction.OpCode.Code != CilCode.Ldloca)
                return false;
            int adjacent = store ? i - 1 : i + 1;
            if (adjacent < 0 || adjacent >= instructions.Count)
                return false;
            var call = instructions[adjacent];
            if (call.OpCode.Code != CilCode.Call || call.Operand is not IMethodDescriptor method ||
                method.DeclaringType?.Scope?.Name?.ToString() is not ("netstandard" or "mscorlib" or "System.Runtime" or "System.Memory" or "System.Private.CoreLib"))
                return false;
            if (store
                ? method.FullName != span + " System.MemoryExtensions::AsSpan(System.String)"
                : method.DeclaringType.FullName != span || method.Signature?.ParameterTypes.Count != 0 ||
                  method.Name?.ToString() is not ("GetPinnableReference" or "get_Length" or "get_IsEmpty"))
                return false;

            // A jump into either pair could supply a value from another producer.
            var second = store ? instruction : call;
            if (instructions.Any(op => op.Operand is CilInstructionLabel label && label.Instruction == second ||
                    op.Operand is IReadOnlyList<ICilLabel> labels && labels.Any(l => l is CilInstructionLabel target && target.Instruction == second)))
                return false;
            calls.Add(call);
        }

        if (calls.Count == 0)
            return false;
        managedCalls.UnionWith(calls);
        return true;
    }

    private static CilInstruction EmitEnumHasFlag(CilMethodBody body, ModuleDefinition module, IMethodDescriptor nativeHasFlag)
    {
        // "box" produces a real CLR enum even in a generated Unity assembly. An enum
        // returned as Il2CppSystem.Enum is a native object wrapper. Check both operands
        // before either implementation can read them.
        var managedEnum = module.Enum();
        var managedType = managedEnum.ToTypeDefOrRef();
        var managedHasFlag = new MemberReference(managedType, "HasFlag",
            MethodSignature.CreateInstance(module.CorLibTypeFactory.Boolean, managedEnum));
        var nativeType = nativeHasFlag.DeclaringType!.ToTypeDefOrRef();
        var flag = new CilLocalVariable(module.CorLibTypeFactory.Object);
        body.LocalVariables.Add(flag);

        var il = body.Instructions;
        var native = new CilInstructionLabel();
        var done = new CilInstructionLabel();
        var first = il.Add(OpCodes.Stloc, flag);
        il.Add(OpCodes.Dup);
        il.Add(OpCodes.Isinst, managedType);
        il.Add(OpCodes.Brfalse, native);
        il.Add(OpCodes.Castclass, managedType);
        il.Add(OpCodes.Ldloc, flag);
        il.Add(OpCodes.Castclass, managedType);
        il.Add(OpCodes.Callvirt, managedHasFlag);
        il.Add(OpCodes.Br, done);
        native.Instruction = il.Add(OpCodes.Castclass, nativeType);
        il.Add(OpCodes.Ldloc, flag);
        il.Add(OpCodes.Castclass, nativeType);
        il.Add(OpCodes.Callvirt, nativeHasFlag);
        done.Instruction = il.Add(OpCodes.Nop);
        return first;
    }

    public static void ReplaceBodyWithException(MethodDefinition newMethod, RuntimeAssemblyReferences imports,
        string message = "Method unstripping failed")
    {
        newMethod.CilMethodBody = new();
        var processor = newMethod.CilMethodBody.Instructions;

        processor.Add(OpCodes.Ldstr, message);
        processor.Add(OpCodes.Newobj, imports.Module.NotSupportedExceptionCtor());
        processor.Add(OpCodes.Throw);
        processor.Add(OpCodes.Ret);
    }

    //Required for deconstruction on net472
    private static void Deconstruct(this KeyValuePair<CilInstructionLabel, CilInstructionLabel> pair, out CilInstructionLabel key, out CilInstructionLabel value)
    {
        key = pair.Key;
        value = pair.Value;
    }
}
