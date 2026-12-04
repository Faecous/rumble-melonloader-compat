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
FULL_ONLY = 'This patcher supports the full version of RUMBLE only.'
STUB = '''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
log = Path(os.environ['QA_RUNS'])
args = sys.argv[1:]
portable = any('tools/protontricks' in entry for entry in [os.getenv('PYTHONPATH', ''), *args])
if args and args[0] == 'info':
    sys.exit(0)
if args and args[-1] == '--version':
    print('protontricks (1.15.1)' if portable else 'protontricks (1.14.1)')
    sys.exit(0)
command = args[args.index('-c') + 1] if '-c' in args else None
runner = Path(sys.argv[0]).name
with log.open('a') as out:
    print(json.dumps([args, os.environ['RUMBLE_PATCH_KIT'], os.environ['RUMBLE_PATCH_RESTORE'],
                      runner, os.environ.get('STEAM_DIR')]), file=out)
if command == ':':
    failure = os.environ.get('QA_FAILURE_' + runner, '')
    if failure == 'cache' and portable:
        if os.getenv('QA_PORTABLE_FAILURE'):
            print(os.environ['QA_PORTABLE_FAILURE'], file=sys.stderr)
            sys.exit(69)
        sys.exit(0)
    if failure == 'cache':
        missing = str(Path(os.environ['QA_STEAM']) / 'appcache/appinfo.vdf')
        print(f'FileNotFoundError: [Errno 2] No such file or directory: {missing!r}', file=sys.stderr)
        sys.exit(1)
    if failure:
        print(failure, file=sys.stderr)
        sys.exit(23)
elif command:
    patch_calls = [line for line in log.read_text().splitlines() if 'exec bash' in line]
    sys.exit(int(os.environ['QA_FIRST']) if len(patch_calls) == 1 else 0)
'''


class Launcher(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        t = Path(self.temp.name)
        self.kit = t / "RUMBLE tester's $(false) Kit"
        (self.kit / 'Compatibility/Proton').mkdir(parents=True)
        (self.kit / 'Compatibility/Proton/in-prefix.sh').touch()
        shutil.copyfile(SOURCE.parent / 'steam-edition.sh', self.kit / 'Compatibility/Proton/steam-edition.sh')
        (self.kit / 'tools/PowerShell').mkdir(parents=True)
        (self.kit / 'tools/PowerShell/pwsh.dll').touch()
        self.entry = self.kit / SOURCE.name
        shutil.copyfile(SOURCE, self.entry)
        self.bin = t / 'bin'
        self.bin.mkdir()
        for command in ('bash', 'python3', 'dirname', 'env'):
            (self.bin / command).symlink_to(shutil.which(command))
        self.log = t / 'calls'
        self.steam = t / "Player's Steam"
        (self.steam / 'steamapps').mkdir(parents=True)
        (self.steam / 'ubuntu12_32').mkdir()
        self.env = dict(os.environ, PATH=str(self.bin), QA_FIRST='0', QA_RUNS=str(self.log),
                        QA_STEAM=str(self.steam))
        self.env.pop('STEAM_DIR', None)
        self.env.pop('PROTON_VERSION', None)

    def runner(self, name):
        path = self.bin / name
        path.write_text(STUB)
        path.chmod(0o755)

    def launch(self, *args):
        return subprocess.run(['bash', str(self.entry), *args], env=self.env,
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def steam_game(self, library, app, folder):
        game = library / 'steamapps/common' / folder
        game.mkdir(parents=True)
        (game / 'RUMBLE.exe').touch()
        (library / f'steamapps/appmanifest_{app}.acf').write_text(
            f'"AppState"\n{{\n\t"appid" "{app}"\n\t"installdir" "{folder}"\n}}\n')
        return game

    def test_demo_only_in_external_library_before_protontricks(self):
        external = Path(self.temp.name) / 'Second library'
        self.steam_game(external, '5408790', 'RUMBLE Demo')
        (self.steam / 'steamapps/libraryfolders.vdf').write_text(f'\t\t"path" "{external}"\n')
        self.env['STEAM_DIR'] = str(self.steam)
        for args in ((), ('--steam-library', str(external))):
            result = self.launch(*args)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(result.stderr.strip(), FULL_ONLY)
            self.assertFalse(self.log.exists())

    def test_both_editions_in_different_libraries(self):
        external = Path(self.temp.name) / "Player's full library"
        self.steam_game(self.steam, '5408790', 'First game')
        self.steam_game(external, '890550', 'Second game')
        encoded_path = str(external).replace("'", "\\'")
        (self.steam / 'steamapps/libraryfolders.vdf').write_text(f'\t\t"path" "{encoded_path}"\n')
        self.env['STEAM_DIR'] = str(self.steam)
        self.runner('protontricks')
        result = self.launch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(all(call[0][-1] == '890550' for call in self.calls()))
        result = self.launch('--steam-library', str(self.steam))
        self.assertEqual(result.stderr.strip(), FULL_ONLY)

    def test_demo_prefix_exits_before_runtime_or_cache_setup(self):
        demo = self.steam_game(self.steam, '5408790', 'RUMBLE Demo')
        self.steam_game(self.steam, '890550', 'RUMBLE')
        prefix = Path(self.temp.name) / 'prefix'
        (prefix / 'drive_c').mkdir(parents=True)
        for app in ('5408790', '890550'):
            env = dict(self.env, STEAM_APPID=app, STEAM_APP_PATH=str(demo), WINEPREFIX=str(prefix),
                       RUMBLE_PATCH_KIT=str(self.kit))
            result = subprocess.run(['bash', str(SOURCE.parent / 'in-prefix.sh')], env=env, text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(result.stderr.strip(), FULL_ONLY)
            self.assertEqual(list((prefix / 'drive_c').iterdir()), [])

    def test_native_and_missing_runtime(self):
        self.runner('protontricks')
        self.env['QA_FIRST'] = '42'
        self.assertEqual(self.launch().returncode, 0)
        discovery, first, setup, second = self.calls()
        self.assertEqual(discovery[0], ['-c', ':', '890550'])
        self.assertEqual(first, second)
        self.assertEqual(first[0], ['-c', 'exec bash "$RUMBLE_PATCH_KIT/Compatibility/Proton/in-prefix.sh"', '890550'])
        self.assertEqual(first[1:3], [str(self.kit), ''])
        self.assertEqual(setup[0], ['890550', '-q', 'dotnetdesktop6'])

    def test_failure_is_returned(self):
        self.runner('protontricks')
        self.runner('flatpak')
        self.env['QA_FIRST'] = '17'
        self.assertEqual(self.launch().returncode, 17)
        self.assertEqual([call[3] for call in self.calls()], ['protontricks', 'protontricks'])

    def test_flatpak_uses_scoped_library_and_backup(self):
        self.runner('flatpak')
        library = Path(self.temp.name) / "Steam's Library"
        (library / 'steamapps').mkdir(parents=True)
        (library / 'steamapps/appmanifest_890550.acf').touch()
        result = self.launch('--steam-library', str(library), '--restore', DATE)
        self.assertEqual(result.returncode, 0, result.stderr)
        discovery, (args, kit, restore, _, _) = self.calls()
        self.assertIn(':', discovery[0])
        self.assertIn('--filesystem=' + str(library), args)
        self.assertIn('--filesystem=' + str(self.kit) + ':ro', args)
        self.assertEqual([kit, restore], [str(self.kit), DATE])

    def test_split_cache_falls_back_on_same_client_before_install(self):
        self.runner('protontricks')
        self.runner('flatpak')
        (self.steam / 'appcache/appinfo').mkdir(parents=True)
        (self.steam / 'appcache/appinfo/appinfo_01.vdf').write_bytes(b'v42')
        self.env['QA_FAILURE_protontricks'] = 'cache'
        result = self.launch()
        self.assertEqual(result.returncode, 0, result.stderr)
        first, second, install = self.calls()
        self.assertEqual([c[3] for c in (first, second, install)], ['protontricks', 'flatpak', 'flatpak'])
        self.assertIn(':', first[0])
        self.assertIn(':', second[0])
        self.assertIn('--env=STEAM_DIR=' + str(self.steam), second[0])
        self.assertEqual(second[4], install[4])
        self.assertIn('exec bash', install[0][-2])

    def test_only_legacy_readers_get_the_split_cache_update_message(self):
        self.runner('protontricks')
        self.runner('flatpak')
        (self.steam / 'appcache/appinfo').mkdir(parents=True)
        (self.steam / 'appcache/appinfo/appinfo_01.vdf').write_bytes(b'v42')
        self.env.update(QA_FAILURE_protontricks='cache', QA_FAILURE_flatpak='cache')
        result = self.launch('--restore', DATE)
        self.assertEqual(result.returncode, 1)
        self.assertIn('PROTON_VERSION', result.stderr)
        self.assertIn('Checking native Protontricks 1.14.1', result.stdout)
        self.assertNotIn('FileNotFoundError', result.stderr)
        self.assertTrue(all(':' in c[0] for c in self.calls()))

    def test_bundled_reader_reports_runtime_failure_after_finding_cache(self):
        self.runner('protontricks')
        reader = self.kit / 'tools/protontricks/protontricks/steam.py'
        reader.parent.mkdir(parents=True)
        reader.touch()
        shards = self.steam / 'appcache/appinfo'
        shards.mkdir(parents=True)
        (shards / 'appinfo_01.vdf').write_bytes(b'v42')
        self.env.update(QA_FAILURE_protontricks='cache', QA_PORTABLE_FAILURE="Can't find session bus")
        result = self.launch()
        self.assertEqual(result.returncode, 69)
        self.assertIn('D-Bus session', result.stderr)
        self.assertNotIn('or update Protontricks', result.stderr)
        self.assertTrue(all(':' in call[0] for call in self.calls()))

    def test_missing_cache_reports_client_path_and_recovery(self):
        self.runner('protontricks')
        (self.steam / 'appcache/appinfo').mkdir(parents=True)
        self.env['QA_FAILURE_protontricks'] = 'cache'
        result = self.launch()
        self.assertEqual(result.returncode, 1)
        self.assertIn(str(self.steam), result.stderr)
        self.assertIn('Open the Steam client that owns RUMBLE', result.stderr)
        self.assertIn('STEAM_DIR', result.stderr)
        self.assertNotIn('Update Protontricks', result.stderr)
        self.assertEqual(len(self.calls()), 1)

    def test_bundled_reader_without_package_upgrade(self):
        reader = self.kit / 'tools/protontricks/protontricks/steam.py'
        reader.parent.mkdir(parents=True)
        reader.touch()
        shards = self.steam / 'appcache/appinfo'
        shards.mkdir(parents=True)
        (shards / 'appinfo_01.vdf').write_bytes(b'v42')
        for name in ('protontricks', 'flatpak'):
            with self.subTest(name=name):
                self.runner(name)
                self.env['QA_FAILURE_' + name] = 'cache'
                result = self.launch()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('Found RUMBLE using bundled Protontricks 1.15.1', result.stdout)
                first, retry, patch = self.calls()
                self.assertIn(':', first[0])
                self.assertIn(':', retry[0])
                self.assertIn('exec bash', patch[0][-2])
                self.log.unlink()
                (self.bin / name).unlink()

    def test_explicit_steam_client_and_proton_are_forwarded_to_flatpak(self):
        self.runner('flatpak')
        self.env.update(STEAM_DIR=str(self.steam), PROTON_VERSION='Proton Experimental')
        result = self.launch()
        self.assertEqual(result.returncode, 0, result.stderr)
        for args, *_ in self.calls():
            self.assertIn('--env=PROTON_VERSION=Proton Experimental', args)
            self.assertIn('--env=STEAM_DIR=' + str(self.steam), args)
            self.assertIn('--filesystem=' + str(self.steam), args)

    def test_unrelated_discovery_error_is_preserved(self):
        self.runner('protontricks')
        self.runner('flatpak')
        self.env['QA_FAILURE_protontricks'] = 'Steam runtime is incomplete'
        result = self.launch()
        self.assertEqual(result.returncode, 23)
        self.assertIn('Steam runtime is incomplete', result.stderr)
        self.assertEqual(len(self.calls()), 1)

    def test_bad_restore_does_not_call_proton(self):
        self.runner('protontricks')
        self.assertEqual(self.launch('--restore', '../outside').returncode, 2)
        self.assertFalse(self.log.exists())

    def test_broken_proton_host_does_not_request_another_runtime_install(self):
        game = self.steam_game(self.steam, '890550', 'RUMBLE')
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

    def test_killed_host_reports_memory_and_generator_logs(self):
        result = self.completed_restore(137, '')
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn('exit 137', result.stderr)
        self.assertIn('RAM and swap', result.stderr)
        self.assertIn('backups for rollback/install-logs', result.stderr)

    def test_host_status_is_reported_after_a_confirmed_restore(self):
        result = self.completed_restore(1, 'restored')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Windows host returned 1', result.stderr)
        self.assertIn('Restored the selected RUMBLE backup.', result.stdout)


if __name__ == '__main__':
    unittest.main()
