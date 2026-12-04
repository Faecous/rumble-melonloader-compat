# Steam records the edition in a separate app manifest for each installed game.
rumble_steam_game() {
    local library=$1 app=$2 manifest="$1/steamapps/appmanifest_$2.acf"
    local line id= dir= id_field='^[[:space:]]*"appid"[[:space:]]+"([0-9]+)"'
    local dir_field='^[[:space:]]*"installdir"[[:space:]]+"(([^"\\]|\\.)+)"'
    [[ -r $manifest ]] || return 1
    while IFS= read -r line || [[ -n $line ]]; do
        if [[ $line =~ $id_field ]]; then id=${BASH_REMATCH[1]}; fi
        if [[ $line =~ $dir_field ]]; then IFS= read dir <<< "${BASH_REMATCH[1]}"; fi
    done < "$manifest"
    [[ $id == "$app" && -n $dir && $dir != . && $dir != .. && $dir != */* && $dir != *\\* && $dir != *:* ]] || return 1
    [[ -f "$library/steamapps/common/$dir/RUMBLE.exe" ]] || return 1
    printf '%s\n' "$library/steamapps/common/$dir"
}

rumble_check_libraries() {
    local library=$1 client line path found_demo= path_field='^[[:space:]]*"path"[[:space:]]+"(([^"\\]|\\.)+)"'
    local -a libraries=() clients=()
    if [[ -n $library ]]; then
        libraries=("$library")
    else
        if [[ -n ${STEAM_DIR:-} ]]; then
            clients=("$STEAM_DIR")
        else
            clients=("$HOME/.steam/steam" "$HOME/.steam/root" "${XDG_DATA_HOME:-$HOME/.local/share}/Steam"
                     "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam" "$HOME/.var/app/com.valvesoftware.Steam/data/Steam")
        fi
        for client in "${clients[@]}"; do
            libraries+=("$client")
            [[ -r $client/steamapps/libraryfolders.vdf ]] || continue
            while IFS= read -r line || [[ -n $line ]]; do
                if [[ $line =~ $path_field ]]; then
                    # Steam quotes characters such as apostrophes and backslashes in VDF strings.
                    IFS= read path <<< "${BASH_REMATCH[1]}"
                    libraries+=("$path")
                fi
            done < "$client/steamapps/libraryfolders.vdf"
        done
    fi
    for library in "${libraries[@]}"; do
        if rumble_steam_game "$library" 890550 >/dev/null; then return 0; fi
        if rumble_steam_game "$library" 5408790 >/dev/null; then found_demo=1; fi
    done
    if [[ -n $found_demo ]]; then echo "$rumble_full_version_message" >&2; return 1; fi
    return 0
}

rumble_full_version_message='This patcher supports the full version of RUMBLE only.'
