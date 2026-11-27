#if NET6_0_OR_GREATER
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.Loader;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using MelonLoader.Utils;
using Mono.Cecil;

namespace MelonLoader.Melons;

internal static class RumbleExplorerSelection
{
    private const string Explorer = "UnityExplorer.ML.IL2CPP.CoreCLR";
    private const string Library = "UniverseLib.ML.IL2CPP.Interop";
    private const string ExplorerHash = "900474FEF3A032210BB8C79E175818F240E75B8FB89FC73E51C7B699676AA916";
    private const string LibraryHash = "C7020555807FE90A4CD14262F32278E3B3559319632564AEC9486D2721372306";

    private static readonly StringComparer IgnoreCase = StringComparer.OrdinalIgnoreCase;
    private static readonly HashSet<string> ExplorerNames = new(IgnoreCase);
    private static readonly Dictionary<string, bool> Candidates = new(IgnoreCase);
    // Hold read handles until process exit so the bytes checked here are the ones the CLR opens.
    private static FileStream explorerFile, libraryFile;

    internal static void Configure(List<string> modDirs, List<string> libDirs)
    {
        if (!IgnoreCase.Equals(Path.GetFileNameWithoutExtension(MelonEnvironment.GameExecutablePath), "RUMBLE"))
            return;
        try
        {
            var explorerPaths = Find(modDirs, true);
            if (explorerPaths.Count == 0) return;
            ExplorerNames.Add(Explorer);
            var libraryPaths = Find(libDirs, false);
            string explorer = Choose(explorerPaths, MelonEnvironment.ModsDirectory, Explorer, ExplorerHash);
            string library = Choose(libraryPaths, MelonEnvironment.UserLibsDirectory, Library, LibraryHash);
            Candidates[library] = false;

            string key = Path.TrimEndingDirectorySeparator(Path.GetFullPath(MelonEnvironment.MelonBaseDirectory)).ToUpperInvariant();
            using var mutex = new Mutex(false, @"Local\RumbleModding-" + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(key))));
            bool acquired;
            try { acquired = mutex.WaitOne(TimeSpan.FromSeconds(2)); }
            catch (AbandonedMutexException) { acquired = true; }
            if (!acquired) throw new IOException("Another RUMBLE install or launch is updating the same files.");
            try
            {
                (explorer, library) = Repair(explorer, library);
                explorerFile = OpenVerified(explorer, ExplorerHash);
                libraryFile = OpenVerified(library, LibraryHash);
                Bind(libraryFile.Name);
                Bind(explorerFile.Name);
            }
            finally { mutex.ReleaseMutex(); }
            MelonLogger.Msg($"RUMBLE verified UnityExplorer and UniverseLib for this launch. Explorer: {explorer}. UniverseLib: {library}.");
        }
        catch (Exception ex) when (ModLoadFailure.Recoverable(ex))
        {
            ExplorerNames.Add(Explorer);
            explorerFile?.Dispose();
            libraryFile?.Dispose();
            explorerFile = libraryFile = null;
            MelonLogger.Error($"Disabled UnityExplorer for this launch. {ex.Message} Close RUMBLE and rerun the RUMBLE patch installer to restore the verified files.");
        }
    }

    private static List<string> Find(List<string> dirs, bool explorer)
    {
        var result = new List<string>();
        foreach (string dir in dirs.Distinct(IgnoreCase))
        {
            if (!Directory.Exists(dir)) continue;
            foreach (string path in Directory.EnumerateFiles(dir, "*.dll").OrderBy(p => p, IgnoreCase))
            {
                string name;
                try
                {
                    using var definition = AssemblyDefinition.ReadAssembly(path);
                    name = definition.Name.Name;
                    if (explorer)
                    {
                        if (!IgnoreCase.Equals(name, Explorer) && !definition.CustomAttributes.Any(a =>
                            a.AttributeType.FullName == typeof(MelonInfoAttribute).FullName &&
                            a.ConstructorArguments.Count > 1 && a.ConstructorArguments[1].Value as string == "UnityExplorer"))
                            continue;
                    }
                    else if (!IgnoreCase.Equals(name, Library)) continue;
                }
                catch (Exception ex) when (ModLoadFailure.Recoverable(ex))
                {
                    name = Path.GetFileNameWithoutExtension(path);
                    if (!IgnoreCase.Equals(name, explorer ? Explorer : Library)) continue;
                }

                if (explorer) ExplorerNames.Add(name);
                Candidates[path] = explorer;
                result.Add(path);
            }
        }
        return result;
    }

    private static string Choose(List<string> paths, string dir, string name, string hash)
    {
        string canonical = Path.Combine(dir, name + ".dll");
        // Reuse an already verified copy even if a stale copy also has the canonical filename.
        var ordered = paths.OrderBy(p => !IgnoreCase.Equals(p, canonical)).ToList();
        return ordered.FirstOrDefault(p => Digest(p) == hash) ?? ordered.FirstOrDefault() ?? canonical;
    }

    internal static bool SelectName(string name, out string path)
    {
        path = null;
        if (ExplorerNames.Contains(name)) { path = explorerFile?.Name; return true; }
        if (libraryFile == null || !IgnoreCase.Equals(name, Library)) return false;
        path = libraryFile.Name;
        return true;
    }

    internal static bool SelectFile(string candidate, out string path)
    {
        path = null;
        if (ExplorerNames.Count == 0) return false;
        if (Candidates.TryGetValue(candidate, out bool explorer))
        {
            if (!explorer && libraryFile == null) return false;
            path = (explorer ? explorerFile : libraryFile)?.Name;
            return true;
        }
        // Also handle a mod loaded through MelonHandler.LoadFromFile after the normal folder scan.
        try { return SelectName(AssemblyName.GetAssemblyName(candidate).Name, out path); }
        catch (Exception ex) when (ModLoadFailure.Recoverable(ex)) { return false; }
    }

    internal static bool SelectRaw(byte[] bytes, out string path)
    {
        path = null;
        if (ExplorerNames.Count == 0) return false;
        try
        {
            using var input = new MemoryStream(bytes, false);
            using var definition = AssemblyDefinition.ReadAssembly(input);
            return SelectName(definition.Name.Name, out path);
        }
        catch (Exception ex) when (ModLoadFailure.Recoverable(ex)) { return false; }
    }

    internal static Assembly Bind(string path)
    {
        var assembly = AssemblyLoadContext.Default.LoadFromAssemblyPath(path);
        if (!IgnoreCase.Equals(assembly.Location, path))
            throw new FileLoadException($"A different copy of '{assembly.GetName().Name}' was already loaded from '{assembly.Location}'.");
        return assembly;
    }

    private static string Digest(string path)
    {
        using var stream = File.OpenRead(path);
        using var sha = SHA256.Create();
        return Convert.ToHexString(sha.ComputeHash(stream));
    }

    private static FileStream OpenVerified(string path, string expected)
    {
        var stream = File.OpenRead(path);
        try
        {
            using var sha = SHA256.Create();
            if (Convert.ToHexString(sha.ComputeHash(stream)) != expected)
                throw new InvalidDataException($"Checksum mismatch for '{path}'.");
            stream.Position = 0;
            return stream;
        }
        catch { stream.Dispose(); throw; }
    }

    private static string LinkedPath(string path, string root)
    {
        for (string part = path; part != null && !IgnoreCase.Equals(part, root); part = Path.GetDirectoryName(part))
        {
            try
            {
                if ((File.GetAttributes(part) & FileAttributes.ReparsePoint) != 0) return part;
            }
            catch (FileNotFoundException) { }
            catch (DirectoryNotFoundException) { }
        }
        return null;
    }

    private static (string, string) Repair(string explorer, string library)
    {
        string root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(MelonEnvironment.MelonBaseDirectory));
        string cache = Path.Combine(MelonEnvironment.DependenciesDirectory, "RumbleExplorer");
        string backup = null;
        var rows = new List<Original>();
        var pair = new[] { (path: explorer, name: Explorer, hash: ExplorerHash), (path: library, name: Library, hash: LibraryHash) };
        foreach (var item in pair)
        {
            string before = File.Exists(item.path) ? Digest(item.path) : null;
            if (before == item.hash) continue;
            string relative = Path.GetRelativePath(root, item.path);
            if (Path.IsPathRooted(relative) || !new[] { "Mods", "UserLibs", "Plugins" }.Contains(relative.Split(Path.DirectorySeparatorChar)[0], IgnoreCase))
                throw new IOException($"Cannot repair Explorer outside the installed mod folders: {item.path}");
            using var source = OpenVerified(Path.Combine(cache, item.name + ".dll"), item.hash);
            string link = LinkedPath(item.path, root);
            if (link != null)
            {
                // The selected profile owns this link. Only redirect this component for this launch.
                if (item.name == Explorer) explorer = source.Name;
                else library = source.Name;
                MelonLogger.Msg($"RUMBLE found a linked mod path '{link}'. Using verified '{source.Name}' for '{item.path}' for this launch.");
                continue;
            }
            backup ??= Path.Combine(root, "backups for rollback", $"steam06-{DateTime.Now:yyyyMMdd-HHmmss}-{Guid.NewGuid().ToString("N").Substring(0,8)}");
            string originalFile = $"f{rows.Count:x8}.bak";
            Directory.CreateDirectory(Path.Combine(backup, "original"));
            if (before != null)
            {
                string saved = Path.Combine(backup, "original", originalFile);
                File.Copy(item.path, saved);
                if (Digest(saved) != before) throw new IOException($"File changed while backing up '{item.path}'.");
            }
            rows.Add(new Original(relative.Replace('\\','/'), before, item.hash, originalFile, item.name));
        }
        if (rows.Count == 0) return (explorer, library);
        var receipt = new { gameRoot = root, kind = "explorer-launch", files = rows };
        File.WriteAllText(Path.Combine(backup, "receipt.json"), JsonSerializer.Serialize(receipt));
        var applied = new List<Original>();
        try
        {
            foreach (var row in rows)
            {
                string dest = Path.Combine(root, row.path);
                if (LinkedPath(dest, root) != null || (File.Exists(dest) ? Digest(dest) : null) != row.before)
                    throw new IOException($"File changed since backup: '{dest}'.");
                Replace(Path.Combine(cache, row.component + ".dll"), dest, row.after);
                applied.Add(row);
            }
        }
        catch
        {
            foreach (var row in applied)
            {
                string dest = Path.Combine(root, row.path);
                if (LinkedPath(dest, root) != null || Digest(dest) != row.after) continue;
                if (row.before == null) File.Delete(dest);
                else Replace(Path.Combine(backup, "original", row.originalFile), dest, row.before);
            }
            throw;
        }
        MelonLogger.Msg($"Restored the verified Explorer files. Originals and receipt: {backup}");
        return (explorer, library);
    }

    private sealed record Original(string path, string before, string after, string originalFile, string component);

    private static void Replace(string source, string dest, string expected)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(dest));
        string temp = Path.Combine(Path.GetDirectoryName(dest), Path.GetRandomFileName());
        try
        {
            using (var input = OpenVerified(source, expected))
            using (var output = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                input.CopyTo(output);
            if (Digest(temp) != expected) throw new IOException($"Could not verify the staged copy of '{dest}'.");
            if (File.Exists(dest)) File.Replace(temp, dest, null);
            else File.Move(temp, dest);
        }
        finally { if (File.Exists(temp)) File.Delete(temp); }
    }
}
#endif
