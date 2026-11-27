using System.Security.Cryptography;
using Mono.Cecil;
using Mono.Cecil.Cil;

if (args.Length != 3) throw new ArgumentException("Expected original ModUI.dll, compiled Overlay.dll and output path");
const string stockSha = "A331CEA6049D190C92CA6717536347F95BAF125B9D34D671798EEE6B06D3D01B";
if (Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(args[0]))) != stockSha) throw new InvalidDataException("Unsupported original ModUI.dll");
using var original = AssemblyDefinition.ReadAssembly(args[0]);
using var donor = AssemblyDefinition.ReadAssembly(args[1]);
var target = original.MainModule;
var ui = target.GetType("RumbleModUI.UI");
var init = ui.Methods.Single(m => m.Name == "InitUI");
var find = init.Body.Instructions.Single(i => i.Offset == 0x18 && i.OpCode == OpCodes.Call
    && i.Operand is MethodReference r && r.FullName == "UnityEngine.GameObject UnityEngine.GameObject::Find(System.String)");
if (find.Previous.Operand as string != "Game Instance/UI") throw new InvalidDataException("Unexpected scene lookup");
var source = donor.MainModule.GetType("ModUiOverlaySource");
var helper = new TypeDefinition("RumbleModUI.Compatibility", "ScreenOverlay", TypeAttributes.NotPublic | TypeAttributes.Abstract | TypeAttributes.Sealed | TypeAttributes.BeforeFieldInit, target.TypeSystem.Object);
target.Types.Add(helper);
var fields = new Dictionary<string,FieldDefinition>();
foreach (var f in source.Fields)
{
    var field = new FieldDefinition(f.Name,FieldAttributes.Private | FieldAttributes.Static,target.ImportReference(f.FieldType));
    helper.Fields.Add(field); fields.Add(f.FullName,field);
}
foreach (var sourceMethod in source.Methods)
{
    var method = new MethodDefinition(sourceMethod.Name, MethodAttributes.Assembly | MethodAttributes.Static | MethodAttributes.HideBySig, target.ImportReference(sourceMethod.ReturnType));
    helper.Methods.Add(method);
    foreach (var p in sourceMethod.Parameters) method.Parameters.Add(new ParameterDefinition(p.Name, p.Attributes,target.ImportReference(p.ParameterType)));
    var body = method.Body;
    body.InitLocals = sourceMethod.Body.InitLocals;
    body.MaxStackSize = sourceMethod.Body.MaxStackSize;
    foreach (var local in sourceMethod.Body.Variables) body.Variables.Add(new VariableDefinition(target.ImportReference(local.VariableType)));
    var map = new Dictionary<Instruction, Instruction>();
    foreach (var i in sourceMethod.Body.Instructions)
    {
        var copy = Instruction.Create(OpCodes.Nop);
        copy.OpCode = i.OpCode;
        map.Add(i, copy);
        body.Instructions.Add(copy);
    }
    foreach (var i in sourceMethod.Body.Instructions)
    {
        map[i].Operand = i.Operand switch
        {
            null => null,
            string or int => i.Operand,
            Instruction label => map[label],
            FieldReference f when fields.TryGetValue(f.FullName, out var member) => member,
            MethodReference member => target.ImportReference(member),
            TypeReference type => target.ImportReference(type),
            VariableDefinition v => body.Variables[v.Index],
            ParameterDefinition p => method.Parameters[p.Index],
            _ => throw new NotSupportedException(i.Operand.GetType().FullName)
        };
    }
    if (sourceMethod.Body.ExceptionHandlers.Count != 0) throw new NotSupportedException("Source contains exception handlers");
}
find.Operand = helper.Methods.Single(m => m.Name == "ResolveParent");
var tick = target.GetType("RumbleModUI.RumbleModUIClass").Methods.Single(m => m.Name == "OnUpdate" && m.Parameters.Count == 0);
tick.Body.GetILProcessor().InsertBefore(tick.Body.Instructions[0], Instruction.Create(OpCodes.Call, helper.Methods.Single(m => m.Name == "SyncInput")));
var seed = SHA256.HashData(File.ReadAllBytes(args[1]));
target.Mvid = new Guid(seed.AsSpan(0,16));
original.Write(args[2], new WriterParameters {Timestamp = 0});
Console.WriteLine(Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(args[2]))));
