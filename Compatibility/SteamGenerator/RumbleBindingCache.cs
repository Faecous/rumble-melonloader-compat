using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;

namespace MelonLoader.Il2CppAssemblyGenerator;

internal static class RumbleBindingCache
{
    internal static string ReadMetadataHash(string gameRoot, string il2CppData)
    {
        var player = Path.Combine(gameRoot, "UnityPlayer.dll");
        var unity = FileVersionInfo.GetVersionInfo(player).ProductVersion?.Split(' ')[0];
        if (unity is not ("6000.6.6f1" or "6000.6.11f1"))
            throw new InvalidDataException($"The RUMBLE compatibility patch supports Unity 6000.6.6f1 and 6000.6.11f1. Found {unity}.");

        using var file = File.OpenRead(Path.Combine(il2CppData, "Metadata", "global-metadata.dat"));
        using var reader = new BinaryReader(file);
        if (file.Length < 8 || reader.ReadUInt32() != 0xFAB11BAF || reader.ReadInt32() != 108)
            throw new InvalidDataException("The RUMBLE compatibility patch requires IL2CPP metadata version 108.");
        file.Position = 0;
        using var sha = SHA256.Create();
        return Convert.ToHexString(sha.ComputeHash(file));
    }

    internal static string FindMissingBinding(string directory, List<string> oldFiles,
        Action<int, int> progress = null, Action<string> detail = null)
    {
        string missing = null;
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        int checkedFiles = 0;
        int milestone = 1;
        foreach (var name in oldFiles)
        {
            if (string.IsNullOrWhiteSpace(name) || Path.GetFileName(name) != name ||
                name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ||
                !(name.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) || name.EndsWith(".db", StringComparison.OrdinalIgnoreCase)))
                throw new InvalidDataException("Invalid binding filename in Il2CppAssemblyGenerator/Config.cfg.");
            names.Add(name);
            bool present = File.Exists(Path.Combine(directory, name));
            if (!present && missing == null)
                missing = name;
            detail?.Invoke((present ? "Verified " : "Missing ") + name);
            checkedFiles++;
            if (checkedFiles * 4 >= milestone * oldFiles.Count)
            {
                progress?.Invoke(checkedFiles, oldFiles.Count);
                milestone++;
            }
        }

        foreach (var name in new[] { "Il2CppRUMBLE.Runtime.dll", "Il2Cppmscorlib.dll", "UnityEngine.CoreModule.dll",
                                    "MethodAddressToToken.db", "MethodXrefScanCache.db" })
            if (!names.Contains(name))
                return name;
        return missing;
    }
}
