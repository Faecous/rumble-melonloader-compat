"""Build or verify the RUMBLE Proton kit. Python 3.8+; standard library only."""
import argparse
import hashlib
import io
from pathlib import Path, PurePosixPath
import re
import stat
import urllib.request
import zipfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
VERSION = '0.7.3-rumble108.2-dev.18.1-linux.1'
NAME = 'RUMBLE-MelonLoader-' + VERSION + '-proton-x64.zip'
WINDOWS_SHA = 'd46bb80333804ae28efe68c137274a801e3f095c6d61d9f8c9e813d2002b1bce'
RUNNER_SHA = '7fa9bc9ca4ee7ee255c4b23a3832b33d0e991ccd69f3a55dc5b3cfe028869692'
PROTONTRICKS_SHA = 'dbf393dcd647811ee1ff96582daee1606470afe65e48e1ba3fba36ab65b0d61c'
PROTONTRICKS_URL = ('https://files.pythonhosted.org/packages/88/5a/'
                    'df6061e8b976426f696f3e9e1c3a74aa6f53292a7395f89bb154eb66cffb/'
                    'protontricks-1.15.1-py3-none-any.whl')
ENTRY = 'Install RUMBLE Patch.sh'
MANIFEST = 'SHA256SUMS.txt'
RECEIPTS = REPO / 'manifests' / VERSION
SOURCES = {ENTRY: HERE / ENTRY, 'README.md': HERE / 'README.md',
           'Compatibility/RumblePatch.ps1': HERE.parent / 'RumblePatch.ps1',
           'Compatibility/Proton/Run-Patch.ps1': HERE / 'Run-Patch.ps1',
           'Compatibility/Proton/steam-edition.sh': HERE / 'steam-edition.sh',
           'Compatibility/Proton/in-prefix.sh': HERE / 'in-prefix.sh'}
DOWNLOADS = {'unity-6000.6.6-managed.zip', 'unity-6000.6.11-managed.zip', 'il2cppinterop.cli.1.5.3.nupkg',
             'terrafx.interop.windows.10.0.22621.2.nupkg'}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def ensure(condition, message):
    if not condition:
        raise ValueError(message)


def members(archive):
    entries = {}
    folded = set()
    for item in archive.infolist():
        if item.is_dir():
            continue
        name = item.filename
        path = PurePosixPath(name)
        ensure(not path.is_absolute() and '..' not in path.parts and path.as_posix() == name
               and '\\' not in name and ':' not in name and name.casefold() not in folded,
               'Invalid or duplicate archive member: ' + name)
        folded.add(name.casefold())
        entries[name] = item
    return entries


def downloads(script):
    lines = []
    for name, url, checksum in re.findall(r"Get-PinnedFile '([^']+)' '(https://[^']+)' '([A-F0-9]{64})'", script):
        if name in DOWNLOADS:
            lines.append((name, checksum.lower(), url))
    names = {line[0] for line in lines}
    ensure(DOWNLOADS == names and len(lines) == len(names),
           'Windows dependency declarations have changed')
    return (''.join('\t'.join(row) + '\n' for row in sorted(lines))).encode()


def build(windows, runner, output, wheel=None):
    for file, expected in ((windows, WINDOWS_SHA), (runner, RUNNER_SHA)):
        ensure(digest(file.read_bytes()) == expected, 'Unexpected archive SHA-256: ' + str(file))
    with zipfile.ZipFile(windows) as win, zipfile.ZipFile(runner) as microsoft:
        content = {name: win.read(name) for name in members(win)
                   if name not in ('Install RUMBLE Patch.cmd', MANIFEST, 'README.md')}
        content.update({'tools/PowerShell/' + name: microsoft.read(name) for name in members(microsoft)})
    if wheel:
        reader = wheel.read_bytes()
    else:
        with urllib.request.urlopen(PROTONTRICKS_URL, timeout=60) as response:
            reader = response.read()
    ensure(digest(reader) == PROTONTRICKS_SHA, 'Unexpected Protontricks wheel SHA-256')
    with zipfile.ZipFile(io.BytesIO(reader)) as upstream:
        content.update({'tools/protontricks/' + name: upstream.read(name) for name in members(upstream)})
    content.update({name: path.read_bytes() for name, path in SOURCES.items()})
    content['Compatibility/Proton/downloads.tsv'] = downloads(content['Compatibility/Prepare-RumbleBindings.ps1'].decode('utf-8-sig'))
    ensure('tools/PowerShell/pwsh.dll' in content and 'tools/PowerShell/LICENSE.txt' in content,
           'Microsoft runner or license missing')
    content[MANIFEST] = ''.join(digest(content[name]) + '  ' + name + '\n' for name in sorted(content)).encode()
    with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
        for name, data in sorted(content.items()):
            entry = zipfile.ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = (stat.S_IFREG | (0o755 if name == ENTRY else 0o644)) << 16
            entry.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(entry, data)


def verify(kit, record=False):
    total = (digest(kit.read_bytes()) + '  ' + NAME + '\n').encode()
    with zipfile.ZipFile(kit) as archive:
        files = members(archive)
        expected = ''.join(digest(archive.read(name)) + '  ' + name + '\n'
                           for name in sorted(files) if name != MANIFEST).encode()
        ensure(expected == archive.read(MANIFEST), 'Kit checksum manifest mismatch')
        ensure(files[ENTRY].external_attr >> 16 & 0o111, 'Linux installer is not executable')
        for name, source in SOURCES.items():
            ensure(archive.read(name) == source.read_bytes(), 'Source differs: ' + name)
        for name in files:
            ensure(not re.search(r'rumbleprobe|volleyballcourt|localinspectorcheck|healthywitness', name, re.I),
                   'Unexpected developer file: ' + name)
        ensure(not any(n != ENTRY and '/' not in n and PurePosixPath(n).suffix in
                       ('.cmd', '.bat', '.exe', '.ps1', '.sh') for n in files), 'Unexpected root launcher')
    receipts = {MANIFEST: total, 'contents-linux.txt': expected}
    if record:
        RECEIPTS.mkdir(parents=True, exist_ok=True)
        for name, data in receipts.items():
            (RECEIPTS / name).write_bytes(data)
    else:
        for name, data in receipts.items():
            ensure(data == (RECEIPTS / name).read_bytes(), 'Published release receipt differs: ' + name)
    print(total.decode().strip(), f'({len(files)} verified files)')


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    subs = cli.add_subparsers(dest='action', required=True)
    new = subs.add_parser('build')
    new.add_argument('windows_kit', type=Path)
    new.add_argument('powershell_zip', type=Path)
    new.add_argument('--protontricks-wheel', type=Path, help='Use the pinned upstream 1.15.1 wheel offline')
    new.add_argument('--output', type=Path, default=REPO / 'Compatibility' / NAME)
    new.add_argument('--record', action='store_true', help='Write release checksums after building')
    check = subs.add_parser('verify')
    check.add_argument('kit', type=Path)
    args = cli.parse_args()
    if args.action == 'build':
        build(args.windows_kit, args.powershell_zip, args.output, args.protontricks_wheel)
        verify(args.output, args.record)
    else:
        verify(args.kit)
