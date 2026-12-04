#!/usr/bin/env bash
set -euo pipefail

die() { echo "$*" >&2; exit 1; }
kit=${RUMBLE_PATCH_KIT:?Run the installer in the extracted kit}
. "$kit/Compatibility/Proton/steam-edition.sh"
if [[ ${STEAM_APPID:-} == 5408790 && -z ${RUMBLE_PATCH_RESTORE:-} ]]; then die "$rumble_full_version_message"; fi
[[ ${STEAM_APPID:-} == 890550 && -n ${WINEPREFIX:-} && -d $WINEPREFIX/drive_c ]] || die 'Open RUMBLE once through Steam with Proton, close it, then run the Linux installer.'
game=${STEAM_APP_PATH:?Protontricks did not provide the game directory}
[[ -f "$game/RUMBLE.exe" ]] || die 'RUMBLE.exe is missing. For an external Flatpak library, pass --steam-library with its path.'
if [[ -z ${RUMBLE_PATCH_RESTORE:-} ]]; then
    library="$game/../../.."
    demo=$(rumble_steam_game "$library" 5408790) || demo=
    full=$(rumble_steam_game "$library" 890550) || full=
    [[ ! $game -ef $demo && $game -ef $full ]] || die "$rumble_full_version_message"
fi
if [[ -z ${RUMBLE_PATCH_RESTORE:-} && (! -f "$game/version.dll" || ! -f "$game/MelonLoader/net6/MelonLoader.dll") ]]; then
    die 'Extract the official MelonLoader 0.7.3 Windows x64 release into your RUMBLE game folder first (MelonLoader and version.dll).'
fi
[[ -r "$kit/tools/PowerShell/pwsh.dll" ]] || die 'Protontricks cannot read the extracted Linux kit. Extract it in your Downloads folder and run it again.'
# Give Windows setup processes a consistent working directory when called from a game or mod folder.
cd -- "$kit"

dotnet="$WINEPREFIX/drive_c/Program Files/dotnet/dotnet.exe"
if [[ ! -f "$dotnet" ]]; then exit 42; fi
if ! runtimes=$(wine "$dotnet" --list-runtimes); then
    die 'Proton could not start the installed Windows dotnet.exe. Check the Wine error above and confirm this game can start through Steam.'
fi
if ! grep -q '^Microsoft[.]NETCore[.]App 6[.]' <<<"$runtimes"; then exit 42; fi

# Use Proton's own winepath.exe. A separate system Wine installation is optional.
convert_path() { local path; path=$(wine winepath.exe "$1" "$2") || return; printf '%s' "${path%$'\r'}"; }
kit_windows=$(convert_path -w "$kit")
script="$kit_windows\\Compatibility\\Proton\\Run-Patch.ps1"
game_windows=$(convert_path -w "$game")
result_dir=$(mktemp -d "$WINEPREFIX/drive_c/.rumble-result.XXXXXXXX")
scratch=
cleanup() {
    if [[ -n $scratch ]]; then rm -f -- "$scratch"; fi
    rm -f -- "$result_dir/status"
    rmdir -- "$result_dir"
}
trap cleanup EXIT
args=(-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "$script" -GameRoot "$game_windows" -ResultFile "C:\\${result_dir##*/}\\status")
if [[ -n ${RUMBLE_PATCH_RESTORE:-} ]]; then
    args+=(-RestoreName "$RUMBLE_PATCH_RESTORE")
    expected=restored
else
    expected=installed
    cache="$WINEPREFIX/drive_c/users/steamuser/AppData/Local/RumbleModding/Downloads"
    cache_windows='C:\users\steamuser\AppData\Local\RumbleModding\Downloads'
    # Use the Windows account's actual local app-data path when it differs from Proton's default.
    appdata=$(wine cmd /d /c 'echo %LOCALAPPDATA%' | tr -d '\r')
    if [[ -n $appdata && $appdata != '%LOCALAPPDATA%' ]]; then
        local_dir=$(convert_path -u "$appdata")
        cache="$local_dir/RumbleModding/Downloads"
        cache_windows="$appdata\\RumbleModding\\Downloads"
    fi
    mkdir -p -- "$cache"
    while IFS=$'\t' read -r name checksum url; do
        [[ $name =~ ^[a-zA-Z0-9._-]+$ && $checksum =~ ^[a-f0-9]{64}$ && $url == https://* ]] || die 'Invalid dependency manifest in the Linux kit.'
        if [[ -f "$cache/$name" ]] && [[ $(sha256sum <"$cache/$name") == "$checksum  -" ]]; then continue; fi
        echo "Downloading $name..."
        scratch=$(mktemp "$cache/.download.XXXXXXXX")
        curl --fail --location --silent --show-error --retry 2 --proto '=https' --output "$scratch" "$url"
        [[ $(sha256sum <"$scratch") == "$checksum  -" ]] || die "Downloaded file failed its SHA-256 check: $name"
        mv -f -- "$scratch" "$cache/$name"
        scratch=
    done < "$kit/Compatibility/Proton/downloads.tsv"
    args+=(-DownloadCache "$cache_windows")
fi
export POWERSHELL_TELEMETRY_OPTOUT=1 POWERSHELL_UPDATECHECK=Off DOTNET_CLI_TELEMETRY_OPTOUT=1
pwsh_windows="$kit_windows\\tools\\PowerShell\\pwsh.dll"
command_args=(wine "$dotnet" "$pwsh_windows" "${args[@]}")
host_status=0
if [[ -t 0 && -t 1 && -t 2 ]]; then
    "${command_args[@]}" || host_status=$?
else
    # PowerShell's Windows console host can exit 0 before running a script when
    # Wine inherits redirected handles. Give it a terminal even when logging to a pipe.
    command -v script >/dev/null || die 'Run the installer in a terminal, or install the util-linux script command.'
    printf -v quoted_command ' %q' "${command_args[@]}"
    SHELL=/bin/bash script -qefc "exec$quoted_command" /dev/null || host_status=$?
fi
if [[ ! -f "$result_dir/status" || $(<"$result_dir/status") != "$expected" ]]; then
    if ((host_status == 137)); then
        die 'Setup was killed (exit 137). If this happened during binding generation, check available RAM and swap, then retry. The generator logs are under RUMBLE/backups for rollback/install-logs.'
    fi
    die "The Windows installer exited without confirming completion in this Proton prefix (exit $host_status). Check the output and the RUMBLE backups folder."
fi
if ((host_status != 0)); then
    echo "The Windows host returned $host_status after the installer verified the $expected result." >&2
fi
if [[ $expected == installed ]]; then
    cmp -s -- "$kit/payload/MelonLoader.dll" "$game/MelonLoader/net6/MelonLoader.dll" || die 'The installed MelonLoader DLL differs from this Linux kit.'
    echo 'Ready. Start RUMBLE with Play in Steam.'
else
    echo 'Restored the selected RUMBLE backup.'
fi
