using System.Collections;
using System.Reflection;
using Il2CppRUMBLE.Input;

using RumbleStartupCompatibility;
using UnityEngine.SceneManagement;
using UnityEngine.XR;
using UnityEngine.XR.Management;

var hook = typeof(LoaderSkipperGuard).GetMethod("GuardStartup", BindingFlags.Static | BindingFlags.NonPublic)!;
var originalDelay = new object();
int calls = 0, disposals = 0;
var messages = new List<string>();
typeof(LoaderSkipperGuard).GetField("log", BindingFlags.Static | BindingFlags.NonPublic)!
    .SetValue(null, (Action<string>)messages.Add);
IEnumerator Skipper()
{
    try { yield return originalDelay; calls++; }
    finally { disposals++; }
}
IEnumerator Guard(IEnumerator original)
{
    object[] args = { original };
    hook.Invoke(null, args);
    return (IEnumerator)args[0];
}
void Check(bool condition, string message)
{
    if (!condition) throw new Exception(message);
}
void Wait(IEnumerator request)
{
    Check(request.MoveNext() && request.Current == null && calls == 0, "An unready state dispatched or lost a request.");
}
void Start(IEnumerator request)
{
    Check(request.MoveNext() && ReferenceEquals(request.Current, originalDelay), "Original wait was lost.");
}
var registered = new InputManager();
var fields = typeof(InputManager).GetFields(BindingFlags.Public | BindingFlags.Instance);
foreach (var field in fields) field.SetValue(registered, new object());
var subsystem = new XRInputSubsystem { running = true };
var xr = new XRGeneralSettings { Manager = new XRManagerSettings { activeLoader = new XRLoader { Input = subsystem } } };
Check(fields.Length == 17, "The input contract must exercise all 17 actions.");
var first = Guard(Skipper());
Start(first);
for (int i = 0; i < 100; i++) Wait(first);
InputManager.instance = registered;
Wait(first); // XRGeneralSettings absent
XRGeneralSettings.Instance = new();
Wait(first); // manager absent
XRGeneralSettings.Instance.Manager = new();
Wait(first); // active loader absent
XRGeneralSettings.Instance.Manager.activeLoader = new();
Wait(first); // input subsystem absent
XRGeneralSettings.Instance = xr;
subsystem.running = false;
Wait(first);
subsystem.running = true;
foreach (var field in fields)
{
    field.SetValue(registered, null);
    Wait(first);
    field.SetValue(registered, new object());
}
Check(!first.MoveNext() && !first.MoveNext() && calls == 1 && disposals == 1, "Held request did not release once.");
Check(messages.Count == 2, "Holding an idle request must log exactly twice after release.");
Console.WriteLine($"PASS original delay; 100 idle frames; absent runtime/manager/loader/subsystem; stopped subsystem; {fields.Length} individual missing actions; released exactly once");

var ready = Guard(Skipper());
Start(ready);
Check(!ready.MoveNext() && calls == 2 && disposals == 2 && messages.Count == 2, "Already-ready path changed.");
Console.WriteLine("PASS already ready at the original deadline");

calls = 0; InputManager.instance = null;
var stale = Guard(Skipper()); Start(stale); Wait(stale);
SceneManager.Active = new("Loader", 8); InputManager.instance = registered;
Check(!stale.MoveNext() && calls == 0 && disposals == 3, "Stale Loader instance dispatched.");
Console.WriteLine("PASS Loader replaced with a new scene instance while waiting");
var cancel = Guard(Skipper()); Start(cancel);
((IDisposable)cancel).Dispose();
Check(!cancel.MoveNext() && calls == 0 && disposals == 4, "Cancellation failed.");
SceneManager.Active = new("Gym", 9);
var direct = Skipper();
Check(ReferenceEquals(direct, Guard(direct)), "Unexpected interception outside Loader.");
Console.WriteLine("PASS cancel, unrelated scene passthrough");
