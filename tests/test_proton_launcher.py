"""Exercise the native and Flatpak dispatch paths without editing a Steam installation."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / 'Compatibility' / 'Proton' / 'Install RUMBLE Patch.sh'
DATE = 'steam06-20261127-120000-a1b2c3d4'
STUB = '''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
log = Path(os.environ['QA_RUNS'])
args = sys.argv[1:]
if args and args[0] == 'info':
    sys.exit(0)
with log.open('a') as out:
    print(json.dumps([args, os.environ['RUMBLE_PATCH_KIT'], os.environ['RUMBLE_PATCH_RESTORE']]), file=out)
if '-c' in args:
    sys.exit(int(os.environ['QA_FIRST']) if len(log.read_text().splitlines()) == 1 else 0)
'''


class Launcher(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        t = Path(self.temp.name)
        self.kit = t / "RUMBLE tester's $(false) Kit"
        (self.kit / 'Compatibility/Proton').mkdir(parents=True)
        (self.kit / 'Compatibility/Proton/in-prefix.sh').touch()
        (self.kit / 'tools/PowerShell').mkdir(parents=True)
        (self.kit / 'tools/PowerShell/pwsh.dll').touch()
        self.entry = self.kit / SOURCE.name
        shutil.copyfile(SOURCE, self.entry)
        self.bin = t / 'bin'
        self.bin.mkdir()
        for command in ('bash', 'python3', 'dirname'):
            (self.bin / command).symlink_to(shutil.which(command))
        self.log = t / 'calls'
        self.env = dict(os.environ, PATH=str(self.bin), QA_FIRST='0', QA_RUNS=str(self.log))

    def runner(self, name):
        path = self.bin / name
        path.write_text(STUB)
        path.chmod(0o755)

    def launch(self, *args):
        return subprocess.run(['bash', str(self.entry), *args], env=self.env,
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_native_and_missing_runtime(self):
        self.runner('protontricks')
        self.env['QA_FIRST'] = '42'
        self.assertEqual(self.launch().returncode, 0)
        first, setup, second = self.calls()
        self.assertEqual(first, second)
        self.assertEqual(first[0], ['-c', 'exec bash "$RUMBLE_PATCH_KIT/Compatibility/Proton/in-prefix.sh"', '890550'])
        self.assertEqual(first[1:], [str(self.kit), ''])
        self.assertEqual(setup[0], ['890550', '-q', 'dotnetdesktop6'])

    def test_failure_is_returned(self):
        self.runner('protontricks')
        self.env['QA_FIRST'] = '17'
        self.assertEqual(self.launch().returncode, 17)
        self.assertEqual(len(self.calls()), 1)

    def test_flatpak_uses_scoped_library_and_backup(self):
        self.runner('flatpak')
        library = Path(self.temp.name) / "Steam's Library"
        (library / 'steamapps').mkdir(parents=True)
        (library / 'steamapps/appmanifest_890550.acf').touch()
        result = self.launch('--steam-library', str(library), '--restore', DATE)
        self.assertEqual(result.returncode, 0, result.stderr)
        (args, kit, restore), = self.calls()
        self.assertIn('--filesystem=' + str(library), args)
        self.assertIn('--filesystem=' + str(self.kit) + ':ro', args)
        self.assertEqual([kit, restore], [str(self.kit), DATE])

    def test_bad_restore_does_not_call_proton(self):
        self.runner('protontricks')
        self.assertEqual(self.launch('--restore', '../outside').returncode, 2)
        self.assertFalse(self.log.exists())

    def test_broken_proton_host_does_not_request_another_runtime_install(self):
        game = Path(self.temp.name) / 'RUMBLE'
        (game / 'MelonLoader/net6').mkdir(parents=True)
        for name in ('RUMBLE.exe', 'version.dll', 'MelonLoader/net6/MelonLoader.dll'):
            (game / name).touch()
        prefix = Path(self.temp.name) / 'prefix'
        dotnet = prefix / 'drive_c/Program Files/dotnet/dotnet.exe'
        dotnet.parent.mkdir(parents=True)
        env = dict(self.env, STEAM_APPID='890550', STEAM_APP_PATH=str(game),
                   WINEPREFIX=str(prefix), RUMBLE_PATCH_KIT=str(self.kit))
        args = ['bash', str(SOURCE.parent / 'in-prefix.sh')]
        self.assertEqual(subprocess.run(args, env=env, capture_output=True).returncode, 42)
        dotnet.touch()
        (self.bin / 'wine').write_text('#!/bin/sh\nexit 7\n')
        (self.bin / 'wine').chmod(0o755)
        result = subprocess.run(args, env=env, text=True, capture_output=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn('could not start the installed Windows dotnet.exe', result.stderr)

    def completed_restore(self, status, marker):
        game = Path(self.temp.name) / 'RUMBLE'
        game.mkdir()
        (game / 'RUMBLE.exe').touch()
        prefix = Path(self.temp.name) / 'prefix'
        dotnet = prefix / 'drive_c/Program Files/dotnet/dotnet.exe'
        dotnet.parent.mkdir(parents=True)
        dotnet.touch()
        for command in ('grep', 'mktemp', 'rm', 'rmdir', 'script'):
            (self.bin / command).symlink_to(shutil.which(command))
        wine = self.bin / 'wine'
        wine.write_text('''#!/usr/bin/env python3
import os, sys
from pathlib import Path, PureWindowsPath
args = sys.argv[1:]
assert Path.cwd() == Path(os.environ['RUMBLE_PATCH_KIT'])
if '--list-runtimes' in args:
    print('Microsoft.NETCore.App 6.0.36')
elif args[0] == 'winepath.exe':
    print(args[-1])
else:
    if os.environ['QA_MARKER']:
        result = PureWindowsPath(args[args.index('-ResultFile') + 1])
        path = Path(os.environ['WINEPREFIX'], 'drive_c', *result.parts[1:])
        path.write_text(os.environ['QA_MARKER'])
    sys.exit(int(os.environ['QA_HOST_EXIT']))
''')
        wine.chmod(0o755)
        env = dict(self.env, STEAM_APPID='890550', STEAM_APP_PATH=str(game),
                   WINEPREFIX=str(prefix), RUMBLE_PATCH_KIT=str(self.kit), RUMBLE_PATCH_RESTORE=DATE,
                   QA_HOST_EXIT=str(status), QA_MARKER=marker)
        result = subprocess.run(['bash', str(SOURCE.parent / 'in-prefix.sh')], env=env,
                                text=True, capture_output=True)
        self.assertFalse(list((prefix / 'drive_c').glob('.rumble-result.*')))
        return result

    def test_zero_wine_exit_requires_a_completed_receipt(self):
        result = self.completed_restore(0, '')
        self.assertEqual(result.returncode, 1)
        self.assertIn('without confirming completion', result.stderr)

    def test_host_status_is_reported_after_a_confirmed_restore(self):
        result = self.completed_restore(1, 'restored')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Windows host returned 1', result.stderr)
        self.assertIn('Restored the selected RUMBLE backup.', result.stdout)


if __name__ == '__main__':
    unittest.main()
