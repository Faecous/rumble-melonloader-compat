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
if [[ ! -f "$kit/Compatibility/Proton/in-prefix.sh" || ! -f "$kit/Compatibility/Proton/steam-edition.sh" || ! -f "$kit/tools/PowerShell/pwsh.dll" ]]; then
    echo 'Extract the entire Linux patch ZIP, then run the installer from the extracted folder.' >&2; exit 1
fi
. "$kit/Compatibility/Proton/steam-edition.sh"
if [[ -n $library ]]; then library=$(cd -- "$library" && pwd -P); fi
if [[ -z $restore ]]; then rumble_check_libraries "$library"; fi
if [[ -n $library ]]; then
    [[ -f "$library/steamapps/appmanifest_890550.acf" ]] || { echo "RUMBLE's Steam manifest is missing in $library/steamapps." >&2; exit 1; }
fi

export RUMBLE_PATCH_KIT="$kit" RUMBLE_PATCH_RESTORE="$restore"
# The Steam Linux Runtime may run Protontricks in another mount namespace.
mounts="$kit"
[[ -z $library ]] || mounts="$mounts:$library"
export STEAM_COMPAT_MOUNTS="${STEAM_COMPAT_MOUNTS:+$STEAM_COMPAT_MOUNTS:}$mounts"
echo 'Locating RUMBLE and its Proton prefix in Steam (app 890550)...'
# Select a working Protontricks before handing it any command that changes files.
# A distro package can still expect appinfo.vdf after Steam switched to appinfo/.
cache_error="FileNotFoundError: \\[Errno 2\\] No such file or directory: ['\"](/[^[:cntrl:]]*)/appcache/appinfo[.]vdf['\"]"
has_split_cache() {
    local file
    for file in "$1"/appcache/appinfo/appinfo_*.vdf; do
        if [[ -f $file && -r $file && -s $file ]]; then return 0; fi
    done
    return 1
}
cache_root=
runtime_status=
report_runtime_error() {
    runtime_status=$1
    printf '%s\n' "$2" >&2
    if [[ $2 == *"Can't find session bus"* ]]; then
        echo "Steam's runtime needs a D-Bus session. Run the installer in a terminal opened from your Linux desktop." >&2
    fi
}
requested_root=${STEAM_DIR:-}
if [[ -n $requested_root ]]; then
    if [[ ! -d $requested_root/steamapps || ! -d $requested_root/ubuntu12_32 ]]; then
        echo "STEAM_DIR must point to the Steam client folder containing steamapps and ubuntu12_32: $requested_root" >&2
        exit 1
    fi
    export STEAM_DIR
    STEAM_DIR=$(cd -- "$requested_root" && pwd -P)
fi
selected=
for candidate in native flatpak; do
    if [[ $candidate == native ]]; then
        command -v protontricks >/dev/null 2>&1 || continue
        runner=(protontricks)
    else
        command -v flatpak >/dev/null 2>&1 && flatpak info com.github.Matoking.protontricks >/dev/null 2>&1 || continue
        runner=(flatpak run "--filesystem=$kit:ro" "--env=RUMBLE_PATCH_KIT=$kit" "--env=RUMBLE_PATCH_RESTORE=$restore" "--env=STEAM_COMPAT_MOUNTS=$STEAM_COMPAT_MOUNTS")
        [[ -z $library ]] || runner+=("--filesystem=$library")
        [[ -z $requested_root ]] || runner+=("--filesystem=$STEAM_DIR")
        [[ -z ${STEAM_DIR:-} ]] || runner+=("--env=STEAM_DIR=$STEAM_DIR")
        [[ -z ${PROTON_VERSION:-} ]] || runner+=("--env=PROTON_VERSION=$PROTON_VERSION")
        runner+=(com.github.Matoking.protontricks)
    fi

    if version=$("${runner[@]}" --version 2>/dev/null) && [[ $version =~ ([0-9]+\.[0-9]+\.[0-9]+) ]]; then
        echo "Checking $candidate Protontricks ${BASH_REMATCH[1]}..."
    fi
    if discovery=$("${runner[@]}" -c ':' 890550 2>&1); then
        selected=$candidate
        break
    else
        status=$?
    fi
    if [[ ! $discovery =~ $cache_error ]]; then
        report_runtime_error "$status" "$discovery"
        [[ -n $cache_root ]] || exit "$status"
        break
    fi
    cache_root=${BASH_REMATCH[1]}
    # Keep a fallback on the same Steam client even if two installations exist.
    if [[ -z ${STEAM_DIR:-} ]]; then export STEAM_DIR="$cache_root"; fi
    echo "The $candidate Protontricks could not read Steam's app cache at $cache_root/appcache/appinfo.vdf." >&2
    portable="$kit/tools/protontricks"
    if has_split_cache "$cache_root" && [[ -r $portable/protontricks/steam.py ]]; then
        # Run the upstream reader with this installation's Python dependencies and Steam access.
        # This environment applies only to the child process and keeps the system package intact.
        if [[ $candidate == native ]]; then
            retry=(env "PYTHONPATH=$portable${PYTHONPATH:+:$PYTHONPATH}" PYTHONDONTWRITEBYTECODE=1 protontricks)
        else
            retry=("${runner[@]:0:${#runner[@]}-1}" "--env=STEAM_DIR=$cache_root" "--env=PYTHONPATH=$portable" --env=PYTHONDONTWRITEBYTECODE=1 com.github.Matoking.protontricks)
        fi
        if version=$("${retry[@]}" --version 2>/dev/null) && [[ $version =~ (^|[^0-9.])1\.15\.1([^0-9.]|$) ]]; then
            echo "Trying the kit's Protontricks 1.15.1 with the same Steam client..."
            if discovery=$("${retry[@]}" -c ':' 890550 2>&1); then
                runner=("${retry[@]}")
                selected="bundled Protontricks 1.15.1 through $candidate"
                break
            else
                status=$?
            fi
            if [[ ! $discovery =~ $cache_error ]]; then report_runtime_error "$status" "$discovery"; fi
        fi
    fi
done
if [[ -z $selected ]]; then
    [[ -z $runtime_status ]] || exit "$runtime_status"
    if [[ -z $cache_root ]]; then
        echo 'Install Protontricks using your distribution or Flathub, then run this again.' >&2
    elif has_split_cache "$cache_root"; then
        echo 'Steam uses the newer appcache/appinfo/ format here. Set PROTON_VERSION to the exact Proton name used by RUMBLE in Steam and rerun the installer, or update Protontricks to 1.15.1 or newer.' >&2
    else
        echo "Open the Steam client that owns RUMBLE, launch the game once with Proton, close the game, then rerun this installer. If Steam is elsewhere, set STEAM_DIR to its client folder." >&2
    fi
    exit 1
fi
if [[ $selected == bundled* ]]; then echo "Found RUMBLE using $selected."; else echo "Found RUMBLE using $selected Protontricks."; fi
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
