using System.Security.Cryptography;
using dnlib.DotNet;
using dnlib.DotNet.Emit;
using dnlib.DotNet.Writer;

internal static class Program
{
    private const string StockHash = "9604AA73250154B5A4E8943A7A823E48D315C7C76A175FA31B538A5616085E2C";
    private const string PatchedHash = "2D2611EC3B8736E70C21666E481A32DA423E814313FD697A1820E42015E977CE";

    // This identifies the tested stock-plus-compatibility image. Regenerated reference
    // assemblies can have different MVIDs while compiling identical compatibility IL.
    private static readonly Guid PatchedModuleId = new("cba5c325-47d0-45f0-8c68-4a96fe635aae");

    private static void Main(string[] args)
    {
        if (args.Length != 3)
        {
            throw new ArgumentException("Pass the stock UIFramework.dll, the source-built compatibility assembly, and a new output file.");
        }

        if (args[0] == "extract-bundle")
        {
            using var module = ModuleDefMD.Load(ReadStock(args[1]));
            var asset = module.Resources.OfType<EmbeddedResource>().Single(resource => resource.Name == "UIFramework.Assets.uiframework");
            using var resourceOutput = new FileStream(args[2], FileMode.CreateNew, FileAccess.Write, FileShare.None);
            resourceOutput.Write(asset.CreateReader().ToArray());
            return;
        }

        byte[] stockBytes = ReadStock(args[0]);
        if (File.Exists(args[2]))
        {
            throw new IOException("The output file already exists.");
        }

        using var stock = ModuleDefMD.Load(stockBytes);
        using var compiledSource = ModuleDefMD.Load(args[1]);
        var transform = new CompatibilityImport(stock, compiledSource);
        transform.Apply();

        stock.Mvid = PatchedModuleId;
        var options = new ModuleWriterOptions(stock);
        options.PEHeadersOptions.TimeDateStamp = 0;

        using var image = new MemoryStream();
        stock.Write(image, options);
        byte[] bytes = image.ToArray();
        string digest = Convert.ToHexString(SHA256.HashData(bytes));
        if (digest != PatchedHash)
        {
            throw new InvalidDataException($"The resulting module differs from the verified build. SHA-256 {digest}.");
        }

        using var output = new FileStream(args[2], FileMode.CreateNew, FileAccess.Write, FileShare.None);
        output.Write(bytes);
    }

    private static byte[] ReadStock(string path)
    {
        byte[] bytes = File.ReadAllBytes(path);
        if (Convert.ToHexString(SHA256.HashData(bytes)) != StockHash)
        {
            throw new InvalidDataException("The input is not the official UIFramework 0.10.3 binary.");
        }

        return bytes;
    }

}

internal sealed class CompatibilityImport
{
    // Preserve the original module. Import only these types and members from the patched source.
    private static readonly string[] AddedTypes =
    {
        "UIFramework.MenuScreenInput",
        "UIFramework.InputType",
        "UIFramework.Adapters.IChildable",
        "UIFramework.Adapters.PrefEntryAdapter",
        "UIFramework.Adapters.CurrentEntryDispatch",
        "UIFramework.Models.LegacyEntryCallbacks"
    };

    private static readonly Dictionary<string, string[]> UpdatedTypes = new()
    {
        ["UIFramework.Core"] = new[] { "OnUpdate" },
        ["UIFramework.Adapters.NumericEntryAdapter"] = new[] { "DisplayData" },
        ["UIFramework.UI"] = new[] { "GetPrefab" },
        ["UIFramework.Models.IHoldSubmodels"] = new[] { "AddSubmodel" },
        ["UIFramework.Models.IEntry"] = new[] { "get_OnUICreated", "set_OnUICreated" },
        ["UIFramework.Models.EntryModelBase"] = new[] { "get_OnUICreated", "set_OnUICreated" },
        ["UIFramework.Adapters.SubModelAdapter"] = new[] { "set_Model", "OnModelAssigned" },
        ["UIFramework.Adapters.PrefEntryAdapterBase"] = new[] { ".ctor", "DisplayLegacyContents" },
        ["UIFramework.Adapters.ListAreaAdapterBase"] = new[] { "BuildFromModelList" }
    };

    private readonly ModuleDef stock;
    private readonly ModuleDef compiledSource;
    private readonly MemberMap definitions;
    private Importer importer;

    private readonly List<(MethodDef Source, MethodDef Target)> methods = new();
    private readonly List<(MethodDef Source, MethodDef Target)> newMethods = new();
    private readonly List<(FieldDef Source, FieldDef Target)> newFields = new();
    private readonly List<(PropertyDef Source, PropertyDef Target)> newProperties = new();

    internal CompatibilityImport(ModuleDef stock, ModuleDef compiledSource)
    {
        this.stock = stock;
        this.compiledSource = compiledSource;
        definitions = new MemberMap(stock, compiledSource);
    }

    internal void Apply()
    {
        // Define every type first so members that reference each other bind to the output module.
        foreach (string name in AddedTypes)
        {
            TypeDef source = compiledSource.Find(name, false) ?? throw new InvalidDataException($"Missing source type {name}.");
            if (definitions.Types.ContainsKey(name))
            {
                throw new InvalidDataException($"Type already exists in the input module: {name}.");
            }

            var type = new TypeDefUser(source.Namespace, source.Name) { Attributes = source.Attributes };
            stock.Types.Add(type);
            definitions.Types.Add(name, type);
        }

        importer = new Importer(stock, ImporterOptions.TryToUseDefs, new GenericParamContext(), definitions);
        foreach (string name in AddedTypes.Concat(UpdatedTypes.Keys))
        {
            ImportTypeMembers(name);
        }

        foreach (string name in AddedTypes.Concat(new[] { "UIFramework.Models.IEntry", "UIFramework.Models.EntryModelBase" }))
        {
            ImportProperties(name);
        }

        ImportNewAttributes();
        foreach (var pair in methods.Where(pair => pair.Source.HasBody))
        {
            CopyBody(pair.Source, pair.Target);
        }

        Console.WriteLine($"Added {AddedTypes.Length} types and {newMethods.Count} methods. Replaced {methods.Count - newMethods.Count} original method bodies.");
    }

    private void ImportTypeMembers(string name)
    {
        TypeDef source = compiledSource.Find(name, false);
        TypeDef target = definitions.Types[name];
        bool isNewType = AddedTypes.Contains(name);
        if (isNewType || name == "UIFramework.Adapters.PrefEntryAdapterBase")
        {
            target.BaseType = source.BaseType == null ? null : importer.Import(source.BaseType);
        }

        if (isNewType)
        {
            foreach (InterfaceImpl contract in source.Interfaces)
            {
                target.Interfaces.Add(new InterfaceImplUser(importer.Import(contract.Interface)));
            }
        }

        foreach (FieldDef field in source.Fields)
        {
            bool isCallbackStorage = name == "UIFramework.Models.EntryModelBase" && field.Name == "<OnUICreated>k__BackingField";
            if (isNewType || isCallbackStorage)
            {
                ImportField(field, target);
            }
        }

        foreach (MethodDef method in source.Methods)
        {
            if (isNewType || UpdatedTypes[name].Contains(method.Name.String))
            {
                ImportMethod(method, target);
            }
        }
    }

    private void ImportField(FieldDef source, TypeDef owner)
    {
        var target = new FieldDefUser(source.Name, importer.Import(source.FieldSig), source.Attributes);
        if (source.HasConstant)
        {
            target.Constant = new ConstantUser(source.Constant.Value, source.Constant.Type);
        }

        owner.Fields.Add(target);
        definitions.Fields.Add(source.FullName, target);
        newFields.Add((source, target));
    }

    private void ImportMethod(MethodDef source, TypeDef owner)
    {
        if (!definitions.Methods.TryGetValue(source.FullName, out MethodDef target))
        {
            target = new MethodDefUser(source.Name, importer.Import(source.MethodSig), source.ImplAttributes, source.Attributes);
            foreach (ParamDef parameter in source.ParamDefs)
            {
                target.ParamDefs.Add(new ParamDefUser(parameter.Name, parameter.Sequence, parameter.Attributes));
            }

            owner.Methods.Add(target);
            definitions.Methods.Add(source.FullName, target);
            newMethods.Add((source, target));
        }

        methods.Add((source, target));
    }

    private void ImportProperties(string name)
    {
        TypeDef source = compiledSource.Find(name, false);
        TypeDef owner = definitions.Types[name];
        foreach (PropertyDef property in source.Properties)
        {
            if (!AddedTypes.Contains(name) && property.Name != "OnUICreated")
            {
                continue;
            }

            var target = new PropertyDefUser(property.Name, importer.Import(property.PropertySig), property.Attributes);
            if (property.GetMethod != null)
            {
                target.GetMethod = definitions.Methods[property.GetMethod.FullName];
            }
            if (property.SetMethod != null)
            {
                target.SetMethod = definitions.Methods[property.SetMethod.FullName];
            }

            owner.Properties.Add(target);
            newProperties.Add((property, target));
        }
    }

    private void ImportNewAttributes()
    {
        foreach (string name in AddedTypes)
        {
            CopyAttributes(compiledSource.Find(name, false), definitions.Types[name]);
        }
        foreach (var pair in newFields)
        {
            CopyAttributes(pair.Source, pair.Target);
        }
        foreach (var pair in newProperties)
        {
            CopyAttributes(pair.Source, pair.Target);
        }

        foreach (var pair in newMethods)
        {
            CopyAttributes(pair.Source, pair.Target);
            foreach (MethodOverride implementation in pair.Source.Overrides)
            {
                var body = (IMethodDefOrRef)importer.Import(implementation.MethodBody);
                var declaration = (IMethodDefOrRef)importer.Import(implementation.MethodDeclaration);
                pair.Target.Overrides.Add(new MethodOverride(body, declaration));
            }

            for (int i = 0; i < pair.Source.ParamDefs.Count; i++)
            {
                CopyAttributes(pair.Source.ParamDefs[i], pair.Target.ParamDefs[i]);
            }
        }
    }

    private void CopyAttributes(IHasCustomAttribute source, IHasCustomAttribute target)
    {
        foreach (CustomAttribute attribute in source.CustomAttributes)
        {
            var constructor = (ICustomAttributeType)importer.Import((IMethod)attribute.Constructor);
            var copy = new CustomAttribute(constructor);
            foreach (CAArgument argument in attribute.ConstructorArguments)
            {
                copy.ConstructorArguments.Add(CopyArgument(argument));
            }
            foreach (CANamedArgument argument in attribute.NamedArguments)
            {
                copy.NamedArguments.Add(new CANamedArgument(argument.IsField, importer.Import(argument.Type), argument.Name, CopyArgument(argument.Argument)));
            }
            target.CustomAttributes.Add(copy);
        }
    }

    private CAArgument CopyArgument(CAArgument argument)
    {
        object value = argument.Value switch
        {
            TypeSig type => importer.Import(type),
            IList<CAArgument> array => array.Select(CopyArgument).ToArray(),
            _ => argument.Value
        };
        return new CAArgument(importer.Import(argument.Type), value);
    }

    private void CopyBody(MethodDef source, MethodDef target)
    {
        CilBody original = source.Body;
        var body = new CilBody { InitLocals = original.InitLocals, MaxStack = original.MaxStack };
        target.Body = body;
        foreach (Local variable in original.Variables)
        {
            body.Variables.Add(new Local(importer.Import(variable.Type)));
        }

        var instructions = original.Instructions.ToDictionary(instruction => instruction, instruction => new Instruction(instruction.OpCode));
        Instruction BranchTarget(Instruction instruction) => instruction == null ? null : instructions[instruction];

        foreach (Instruction instruction in original.Instructions)
        {
            Instruction copy = instructions[instruction];
            copy.Operand = instruction.Operand switch
            {
                Instruction branch => BranchTarget(branch),
                IList<Instruction> branches => branches.Select(BranchTarget).ToArray(),
                Local variable => body.Variables[variable.Index],
                Parameter parameter => target.Parameters[parameter.Index],
                ITypeDefOrRef type => importer.Import(type),
                IMethod method when method.IsMethod => importer.Import(method),
                IField field => importer.Import(field),
                MethodSig signature => importer.Import(signature),
                _ => instruction.Operand
            };
            body.Instructions.Add(copy);
        }

        foreach (ExceptionHandler handler in original.ExceptionHandlers)
        {
            body.ExceptionHandlers.Add(new ExceptionHandler(handler.HandlerType)
            {
                TryStart = BranchTarget(handler.TryStart),
                TryEnd = BranchTarget(handler.TryEnd),
                HandlerStart = BranchTarget(handler.HandlerStart),
                HandlerEnd = BranchTarget(handler.HandlerEnd),
                FilterStart = BranchTarget(handler.FilterStart),
                CatchType = handler.CatchType == null ? null : importer.Import(handler.CatchType)
            });
        }
    }
}

// Resolve references from the compiled source to definitions in the stock module.
internal sealed class MemberMap : ImportMapper
{
    private readonly ModuleDef source;
    internal Dictionary<string, TypeDef> Types { get; }
    internal Dictionary<string, FieldDef> Fields { get; }
    internal Dictionary<string, MethodDef> Methods { get; }

    internal MemberMap(ModuleDef target, ModuleDef source)
    {
        this.source = source;
        Types = target.GetTypes().ToDictionary(type => type.FullName);
        Fields = target.GetTypes().SelectMany(type => type.Fields).ToDictionary(field => field.FullName);
        Methods = target.GetTypes().SelectMany(type => type.Methods).ToDictionary(method => method.FullName);
    }

    public override ITypeDefOrRef Map(ITypeDefOrRef type) =>
        type is TypeDef definition && definition.Module == source ? Types[definition.FullName] : null;

    public override IField Map(FieldDef field) =>
        field.Module == source ? Fields[field.FullName] : null;

    public override IMethod Map(MethodDef method) =>
        method.Module == source ? Methods[method.FullName] : null;
}
