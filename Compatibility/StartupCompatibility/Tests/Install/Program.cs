using System.Reflection;
using System.Runtime.Loader;

// Each invocation runs in a fresh process so a previous Harmony detour cannot satisfy this test.
if (args.Length != 7)
    throw new ArgumentException("Arguments: helper.dll, MelonLoader/net6, bindings, RMAPI.dll or -, LoaderSkipper.dll or -, expected RMAPI hook count, expected LoaderSkipper hook count.");

var helperPath = Path.GetFullPath(args[0]);
var directories = new[] { args[1], args[2] }.Select(Path.GetFullPath).ToArray();
AssemblyLoadContext.Default.Resolving += (ctx, name) => {
    foreach (string dir in directories)
    {
        string file = Path.Combine(dir, name.Name + ".dll");
        if (File.Exists(file)) return ctx.LoadFromAssemblyPath(file);
    }
    return null;
};
foreach (string path in args.Skip(3).Take(2))
    if (path != "-") AssemblyLoadContext.Default.LoadFromAssemblyPath(Path.GetFullPath(path));

var helper = AssemblyLoadContext.Default.LoadFromAssemblyPath(helperPath);
var type = helper.GetType("RumbleStartupCompatibility.StartupCompatibility", true)!;
var logger = Assembly.Load("MelonLoader").GetType("MelonLoader.MelonLogger+Instance", true)!;
var entry = type.GetMethod("Install", BindingFlags.Public | BindingFlags.Static, null, new[] { logger }, null);
if (entry?.ReturnType != typeof(void)) throw new Exception("The loader's public entry is missing.");
var install = type.GetMethod("InstallForVersion", BindingFlags.NonPublic | BindingFlags.Static)!;
var errors = new List<string>();
var harmony = Assembly.Load("0Harmony").GetType("HarmonyLib.Harmony", true)!;
var allPatched = harmony.GetMethod("GetAllPatchedMethods", BindingFlags.Public | BindingFlags.Static)!;
var patchInfo = harmony.GetMethod("GetPatchInfo", BindingFlags.Public | BindingFlags.Static)!;

var currentIl = harmony.Assembly.GetType("HarmonyLib.PatchProcessor", true)!.GetMethod("GetCurrentInstructions",
    new[] { typeof(MethodBase), typeof(int), typeof(System.Reflection.Emit.ILGenerator) })!;
var expectedNames = new Dictionary<string, string> {
    ["Worldtutorials"] = "World tutorials", ["Worldtutorials+ToolTips"] = "ToolTips",
    ["Worldtutorials+CombatCarvings"] = "Combat Carvings", ["Statictutorials"] = "World tutorials",
    ["Statictutorials+Measure"] = "Measure", ["RUMBLEStarterGuide"] = "RUMBLE Starter Guide",
    ["PreviousPageButton"] = "Previous Page Button", ["PreviousPageButton+ButtonRock"] = "Button Rock",
    ["PreviousPageButton+PreviousText"] = "Previous Text", ["PreviousPageButton+InteractionButton1"] = "InteractionButton (1)",
    ["NextPageButton"] = "Next Page Button", ["NextPageButton+ButtonRock"] = "Button Rock",
    ["NextPageButton+NextText"] = "Next Text", ["NextPageButton+InteractionButton"] = "InteractionButton"
};
void CheckLookup(MethodBase method)
{
    string type = method.DeclaringType!.FullName!;
    var expected = expectedNames.Single(pair => type.EndsWith("+" + pair.Key, StringComparison.Ordinal)).Value;
    var il = (System.Collections.IEnumerable)currentIl.Invoke(null, new object?[] { method, int.MaxValue, null })!;
    object?[] operands = il.Cast<object>().Select(i => i.GetType().GetField("operand")!.GetValue(i)).ToArray();
    var namedCalls = operands.Select((op, i) => (op, i)).Where(row => row.op is MethodInfo m &&
        m.Name == "FindRequired" && m.DeclaringType?.FullName == "RumbleStartupCompatibility.RmapiGymCompatibility").ToArray();
    if (namedCalls.Length != 1 || namedCalls[0].i == 0 || (operands[namedCalls[0].i - 1] as string) != expected ||
        operands.OfType<MethodInfo>().Any(m => m.Name == "GetChild" && m.DeclaringType?.FullName == "UnityEngine.Transform"))
        throw new Exception("Incorrect rewritten child lookup on " + type);
}
void Apply(string version) => install.Invoke(null, new object[] { version, (Action<string>)Console.WriteLine, (Action<string>)errors.Add });
void AssertCounts(int rmapi, int skipper)
{
    var methods = ((IEnumerable<MethodBase>)allPatched.Invoke(null, null)!).ToList();
    var rmapiMethods = methods.Where(m => m.DeclaringType?.Assembly.GetName().Name == "RumbleModdingAPI").ToList();
    var skipperMethods = methods.Where(m => m.DeclaringType?.Assembly.GetName().Name == "LoaderSkipper").ToList();
    if (rmapiMethods.Count != rmapi || skipperMethods.Count != skipper)
        throw new Exception($"Expected {rmapi}/{skipper} patched methods, got {rmapiMethods.Count}/{skipperMethods.Count}.");
    foreach (var method in rmapiMethods.Concat(skipperMethods))
    {
        bool isApi = rmapiMethods.Contains(method);
        var owner = "rumble.compatibility.loaderskipper.input";
        if (isApi && method.Name == "GetGameObject")
        {
            CheckLookup(method);
            owner = "rumble.compatibility.rmapi.gym";
        }
        else if (isApi && method.Name == "Initialize" && method.DeclaringType?.FullName == "RumbleModdingAPI.RMAPI.PhotonRPCs+PhotonRpcInjector")
        {
            owner = "rumble.compatibility.rmapi.rpc-discovery";
        }
        else if (isApi || method.Name != "StartGymLoad") throw new Exception("Unexpected patched method " + method);
        var info = patchInfo.Invoke(null, new object[] { method })!;
        var patches = (System.Collections.IEnumerable)info.GetType().GetField(isApi ? "Transpilers" : "Postfixes")!.GetValue(info)!;
        int count = patches.Cast<object>().Count(p => (string?)p.GetType().GetField("owner")!.GetValue(p) == owner);
        if (count != 1) throw new Exception($"Expected one owned patch on {method}, found {count}.");
    }
    if (errors.Count > 0) throw new Exception(string.Join(Environment.NewLine, errors));
}
Apply("0.5.1.8");
AssertCounts(0, 0);
Apply("0.60");
Apply("0.7");
AssertCounts(0, 0);
Apply("0.6.0.1"); // Steam build 26983328 reports this four-part version.
AssertCounts(int.Parse(args[5]), int.Parse(args[6]));
Apply("0.6.1");
AssertCounts(int.Parse(args[5]), int.Parse(args[6]));
Apply("0.6");
AssertCounts(int.Parse(args[5]), int.Parse(args[6]));
Apply("0.6");
AssertCounts(int.Parse(args[5]), int.Parse(args[6]));
Console.WriteLine($"PASS version selection and repeat registration on 0.6.0.1, 0.6.1 and 0.6: RMAPI={args[5]}, LoaderSkipper={args[6]}.");
