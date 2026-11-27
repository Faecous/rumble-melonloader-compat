#!/usr/bin/env bash
set -eu

usage() {
    echo 'Run this once with RUMBLE closed, then use Play in Steam.'
    echo '  bash "Install RUMBLE Patch.sh"'
    echo '  bash "Install RUMBLE Patch.sh" --restore DATED-BACKUP-FOLDER'
    echo '  Add --steam-library "/path/to/SteamLibrary" for an external Flatpak library.'
}
kit=$(cd -- "$(dirname -- "$0")" && pwd -P)
library=
restore=
while (($#)); do
    case "$1" in
        --help|-h) usage; exit 0 ;;
        --restore) [[ $# -ge 2 ]] || { usage >&2; exit 2; }; restore=$2; shift 2 ;;
        --steam-library) [[ $# -ge 2 ]] || { usage >&2; exit 2; }; library=$2; shift 2 ;;
        *) usage >&2; exit 2 ;;
    esac
done
if [[ -n $restore && ! $restore =~ ^steam06-[0-9]{8}-[0-9]{6}-[[:xdigit:]]{8}(-import-[[:xdigit:]]{32})?$ ]]; then
    echo 'Use the dated subfolder name from RUMBLE/backups for rollback.' >&2; exit 2
fi
if [[ ! -f "$kit/Compatibility/Proton/in-prefix.sh" || ! -f "$kit/tools/PowerShell/pwsh.dll" ]]; then
    echo 'Extract the entire Linux patch ZIP, then run the installer from the extracted folder.' >&2; exit 1
fi
if [[ -n $library ]]; then
    library=$(cd -- "$library" && pwd -P)
    [[ -f "$library/steamapps/appmanifest_890550.acf" ]] || { echo "RUMBLE's Steam manifest is missing in $library/steamapps." >&2; exit 1; }
fi

export RUMBLE_PATCH_KIT="$kit" RUMBLE_PATCH_RESTORE="$restore"
# The Steam Linux Runtime may run Protontricks in another mount namespace.
mounts="$kit"
[[ -z $library ]] || mounts="$mounts:$library"
export STEAM_COMPAT_MOUNTS="${STEAM_COMPAT_MOUNTS:+$STEAM_COMPAT_MOUNTS:}$mounts"
if command -v protontricks >/dev/null 2>&1; then
    runner=(protontricks)
elif command -v flatpak >/dev/null 2>&1 && flatpak info com.github.Matoking.protontricks >/dev/null 2>&1; then
    runner=(flatpak run "--filesystem=$kit:ro" "--env=RUMBLE_PATCH_KIT=$kit" "--env=RUMBLE_PATCH_RESTORE=$restore" "--env=STEAM_COMPAT_MOUNTS=$STEAM_COMPAT_MOUNTS")
    [[ -z $library ]] || runner+=("--filesystem=$library")
    runner+=(com.github.Matoking.protontricks)
else
    echo 'Install Protontricks using your distribution or Flathub, then run this again.' >&2; exit 1
fi

echo 'Locating RUMBLE and its Proton prefix in Steam (app 890550)...'
# Keep paths out of the shell command string passed to Protontricks.
inside='exec bash "$RUMBLE_PATCH_KIT/Compatibility/Proton/in-prefix.sh"'
status=0
"${runner[@]}" -c "$inside" 890550 || status=$?
if [[ $status == 42 ]]; then
    echo 'Installing the Windows .NET 6 desktop runtime in the RUMBLE prefix...'
    "${runner[@]}" 890550 -q dotnetdesktop6
    status=0
    "${runner[@]}" -c "$inside" 890550 || status=$?
    if [[ $status == 42 ]]; then echo 'Protontricks finished, but the Windows x64 .NET 6 runtime is still missing in RUMBLE.' >&2; fi
fi
exit "$status"
