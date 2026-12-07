# shellcheck shell=bash
# PATH management: add-path / remove-path / show-path.
# Source this file from ~/.bashrc. Works with bash 3.2+ (macOS) and Linux.
#
# Scopes (bash equivalents of the Windows User / Machine / Process PATH):
#   User     entries stored one per line in $ENVPATH_USER_FILE
#   Machine  entries stored one per line in $ENVPATH_MACHINE_FILE (needs sudo)
#   Process  the PATH of the current shell only
#
# On load, Machine then User entries are appended to PATH (duplicates skipped),
# so every shell that sources this file picks up the persisted entries.

: "${ENVPATH_USER_FILE:=${XDG_CONFIG_HOME:-$HOME/.config}/env-path/paths}"
: "${ENVPATH_MACHINE_FILE:=/etc/env-path/paths}"

# ---------------------------------------------------------------- helpers ---

_envpath_err() { printf '%s\n' "$*" >&2; }

_envpath_plural() { if [[ $1 -eq 1 ]]; then printf 'entry'; else printf 'entries'; fi; }

_envpath_file() {
    case $1 in
        User)    printf '%s' "$ENVPATH_USER_FILE" ;;
        Machine) printf '%s' "$ENVPATH_MACHINE_FILE" ;;
    esac
}

# Prints the absolute, symlink-free form of an existing path; fails otherwise.
_envpath_resolve() {
    local p=$1 dir
    if [[ -d $p ]]; then
        (cd -P -- "$p" && pwd -P)
    elif [[ -e $p ]]; then
        dir=$(cd -P -- "$(dirname -- "$p")" && pwd -P) || return 1
        printf '%s/%s\n' "${dir%/}" "$(basename -- "$p")"
    else
        return 1
    fi
}

# Reads the entries of a scope into the global array _envpath_entries.
_envpath_read() {
    local scope=$1 line rest file
    _envpath_entries=()
    case $scope in
        Process)
            rest=$PATH:
            while [[ -n $rest ]]; do
                line=${rest%%:*}
                rest=${rest#*:}
                [[ -n $line ]] && _envpath_entries+=("$line")
            done
            ;;
        User|Machine)
            file=$(_envpath_file "$scope")
            [[ -r $file ]] || return 0
            while IFS= read -r line || [[ -n $line ]]; do
                [[ -z ${line//[[:space:]]/} || $line == \#* ]] && continue
                _envpath_entries+=("$line")
            done < "$file"
            ;;
    esac
}

# Writes the given entries to a scope: _envpath_write <scope> [entries...]
_envpath_write() {
    local scope=$1 file dir
    shift
    if [[ $scope == Process ]]; then
        local IFS=:
        PATH="$*"
        export PATH
        return 0
    fi

    file=$(_envpath_file "$scope")
    dir=$(dirname -- "$file")

    if [[ $scope == Machine && $EUID -ne 0 ]]; then
        if ! command -v sudo >/dev/null 2>&1; then
            _envpath_err "Machine scope requires root and sudo is not available."
            return 1
        fi
        sudo mkdir -p -- "$dir" &&
            { if (( $# )); then printf '%s\n' "$@"; fi; } | sudo tee -- "$file" >/dev/null
    else
        mkdir -p -- "$dir" &&
            { if (( $# )); then printf '%s\n' "$@"; fi; } > "$file"
    fi
}

_envpath_contains() { # <needle> [haystack...]
    local needle=$1 e
    shift
    for e in "$@"; do [[ $e == "$needle" ]] && return 0; done
    return 1
}

# Parses the shared flags. Sets _ep_path, _ep_help, _ep_scopes (deduplicated),
# _ep_scope_flag (1 if any scope flag given). First arg: 1 if a path is allowed.
_envpath_parse() {
    local allow_path=$1 name
    shift
    _ep_path='' _ep_help=0 _ep_scope_flag=0 _ep_scopes=()
    local raw=()

    while (( $# )); do
        case $1 in
            -h|--help)    _ep_help=1 ;;
            -u|--user)    raw+=(User) ;;
            -g|--global)  raw+=(Machine) ;;
            -r|--process) raw+=(Process) ;;
            -s|--setting|--setting=*)
                if [[ $1 == --setting=* ]]; then
                    name=${1#*=}
                elif (( $# >= 2 )); then
                    name=$2
                    shift
                else
                    _envpath_err "Option $1 requires a value: User, Machine or Process."
                    return 2
                fi
                case $(printf '%s' "$name" | tr '[:upper:]' '[:lower:]') in
                    user)    raw+=(User) ;;
                    machine) raw+=(Machine) ;;
                    process) raw+=(Process) ;;
                    *) _envpath_err "Invalid setting '$name'. Use User, Machine or Process."
                       return 2 ;;
                esac
                ;;
            -p|--path|--path=*)
                if (( ! allow_path )); then
                    _envpath_err "Unknown option: $1"
                    return 2
                fi
                if [[ $1 == --path=* ]]; then
                    _ep_path=${1#*=}
                elif (( $# >= 2 )); then
                    _ep_path=$2
                    shift
                else
                    _envpath_err "Option $1 requires a value."
                    return 2
                fi
                ;;
            -*)
                _envpath_err "Unknown option: $1"
                return 2
                ;;
            *)
                if (( allow_path )) && [[ -z $_ep_path ]]; then
                    _ep_path=$1
                else
                    _envpath_err "Unexpected argument: $1"
                    return 2
                fi
                ;;
        esac
        shift
    done

    (( ${#raw[@]} )) && _ep_scope_flag=1
    (( ${#raw[@]} )) || raw=(Machine)

    for name in "${raw[@]}"; do
        _envpath_contains "$name" "${_ep_scopes[@]}" || _ep_scopes+=("$name")
    done
}

# --------------------------------------------------------------- add-path ---

add-path() {
    local help_text
    help_text=$(cat <<'EOF'
add-path, Add-Path, ap

Adds a directory to PATH.

Usage:
  add-path -p     <path> [-u]     [-g]       [-r]        [-s        User|Machine|Process]
  add-path --path <path> [--user] [--global] [--process] [--setting User|Machine|Process]
  add-path -h

Flags:
  -p, --path      Path to add. Can be relative; will be resolved to a full path.
                  The path may also be given as a plain argument.
  -u, --user      Add to the current user's PATH (persisted).
  -g, --global    Add to the machine PATH (persisted, requires sudo).
  -r, --process   Add to the current shell's PATH only.
  -s, --setting   Explicitly specify User, Machine, or Process.
  -h, --help      Show this help text.

Rules:
  - If no arguments are provided, help is shown.
  - If any scope flag is provided, path is mandatory.
  - If no scope is specified, Machine is used by default.
  - Multiple scopes may be used together.
  - Duplicate PATH entries are not added.
  - Machine scope requires root (sudo is used automatically).

Examples:
  add-path -h
  add-path -p ./bin -u
  add-path --path /opt/tools/bin --global
  add-path -p ../scripts -u -r
  add-path -p ~/mytool -s User -s Process
EOF
)
    if (( $# == 0 )); then
        printf '%s\n' "$help_text"
        return 0
    fi

    _envpath_parse 1 "$@" || return
    if (( _ep_help )); then
        printf '%s\n' "$help_text"
        return 0
    fi
    if [[ -z ${_ep_path//[[:space:]]/} ]]; then
        if (( _ep_scope_flag )); then
            _envpath_err "Path is mandatory when any scope flag is used."
            return 1
        fi
        printf '%s\n' "$help_text"
        return 0
    fi

    local resolved scope
    if ! resolved=$(_envpath_resolve "$_ep_path"); then
        _envpath_err "Could not resolve path '$_ep_path'. The path must already exist."
        return 1
    fi

    for scope in "${_ep_scopes[@]}"; do
        _envpath_read "$scope"
        if _envpath_contains "$resolved" "${_envpath_entries[@]}"; then
            echo "[$scope] Already present: $resolved"
            continue
        fi
        if ! _envpath_write "$scope" "${_envpath_entries[@]}" "$resolved"; then
            _envpath_err "Failed to update PATH for scope '$scope'."
            return 1
        fi
        echo "[$scope] Added: $resolved"
    done

    # Persistent change only: reflect it in the current shell as well.
    if ! _envpath_contains Process "${_ep_scopes[@]}"; then
        _envpath_read Process
        _envpath_contains "$resolved" "${_envpath_entries[@]}" ||
            _envpath_write Process "${_envpath_entries[@]}" "$resolved"
    fi
}

# ------------------------------------------------------------ remove-path ---

remove-path() {
    local help_text
    help_text=$(cat <<'EOF'
remove-path, Remove-Path, Delete-Path, rp

Removes a directory from PATH.

Usage:
  remove-path -p <path> [-u] [-g] [-r] [-s User|Machine|Process]
  remove-path -h

Flags:
  -p, --path      Path to remove. Can be relative; will be resolved to a full path.
                  If it no longer exists, it is matched literally.
  -u, --user      Remove from the current user's PATH (persisted).
  -g, --global    Remove from the machine PATH (persisted, requires sudo).
  -r, --process   Remove from the current shell's PATH only.
  -s, --setting   Explicitly specify User, Machine, or Process.
  -h, --help      Show this help text.

Rules:
  - If no arguments are provided, help is shown.
  - If any scope flag is provided, path is mandatory.
  - Multiple scopes may be used together.
  - If no scope is specified, Machine is used by default.
  - All matching duplicates are removed.
  - Remaining entries are de-duplicated.
EOF
)
    if (( $# == 0 )); then
        printf '%s\n' "$help_text"
        return 0
    fi

    _envpath_parse 1 "$@" || return
    if (( _ep_help )); then
        printf '%s\n' "$help_text"
        return 0
    fi
    if [[ -z ${_ep_path//[[:space:]]/} ]]; then
        if (( _ep_scope_flag )); then
            _envpath_err "Path is mandatory when any scope flag is used."
            return 1
        fi
        printf '%s\n' "$help_text"
        return 0
    fi

    local target scope entry removed duplicates kept
    if ! target=$(_envpath_resolve "$_ep_path"); then
        target=$_ep_path
        [[ $target != / ]] && target=${target%/}
    fi

    for scope in "${_ep_scopes[@]}"; do
        _envpath_read "$scope"
        kept=() removed=0 duplicates=0
        for entry in "${_envpath_entries[@]}"; do
            if [[ $entry == "$target" ]]; then
                removed=$((removed + 1))
            elif _envpath_contains "$entry" "${kept[@]}"; then
                duplicates=$((duplicates + 1))
            else
                kept+=("$entry")
            fi
        done

        if (( removed == 0 && duplicates == 0 )); then
            echo "[$scope] Not found: $target"
            continue
        fi
        if ! _envpath_write "$scope" "${kept[@]}"; then
            _envpath_err "Failed to update PATH for scope '$scope'."
            return 1
        fi
        echo "[$scope] Removed $removed matching $(_envpath_plural "$removed"): $target"
        if (( duplicates > 0 )); then
            echo "[$scope] Removed $duplicates duplicate $(_envpath_plural "$duplicates")."
        fi
    done

    # Persistent change only: reflect it in the current shell as well.
    if ! _envpath_contains Process "${_ep_scopes[@]}"; then
        _envpath_read Process
        kept=()
        for entry in "${_envpath_entries[@]}"; do
            [[ $entry == "$target" ]] || kept+=("$entry")
        done
        _envpath_write Process "${kept[@]}"
    fi
}

# -------------------------------------------------------------- show-path ---

show-path() {
    local help_text
    help_text=$(cat <<'EOF'
show-path, Show-Path, Print-Path, sp

Prints PATH entries line by line for the selected scope(s).

Usage:
  show-path [-u] [-g] [-r] [-s User|Machine|Process]
  show-path -h

Rules:
  - If no scope is specified, Machine is used by default.
  - Multiple scopes may be used together.
  - Entries equal to current working directory are green.
  - Duplicate entries are red.
EOF
)
    _envpath_parse 0 "$@" || return
    if (( _ep_help )); then
        printf '%s\n' "$help_text"
        return 0
    fi

    local red='' green='' reset=''
    if [[ -t 1 ]]; then
        red=$'\e[31m' green=$'\e[32m' reset=$'\e[0m'
    fi

    local cwd scope entry norm i j count normalized
    cwd=$(pwd -P)

    for scope in "${_ep_scopes[@]}"; do
        echo "[$scope]"
        _envpath_read "$scope"

        if (( ${#_envpath_entries[@]} == 0 )); then
            echo "<empty>"
            echo
            continue
        fi

        # Normalize for duplicate detection.
        normalized=()
        for entry in "${_envpath_entries[@]}"; do
            norm=$(_envpath_resolve "$entry") || norm=$entry
            normalized+=("$norm")
        done

        for (( i = 0; i < ${#_envpath_entries[@]}; i++ )); do
            norm=${normalized[i]}
            count=0
            for (( j = 0; j < ${#normalized[@]}; j++ )); do
                [[ ${normalized[j]} == "$norm" ]] && count=$((count + 1))
            done

            if (( count > 1 )); then
                printf '%s%s%s\n' "$red" "${_envpath_entries[i]}" "$reset"
            elif [[ $norm == "$cwd" ]]; then
                printf '%s%s%s\n' "$green" "${_envpath_entries[i]}" "$reset"
            else
                printf '%s\n' "${_envpath_entries[i]}"
            fi
        done
        echo
    done
}

# ---------------------------------------------------------------- aliases ---

alias Add-Path=add-path
alias ap=add-path
alias Remove-Path=remove-path
alias Delete-Path=remove-path
alias rp=remove-path
alias Show-Path=show-path
alias Print-Path=show-path
alias sp=show-path

# ---------------------------------------------------- load persisted PATH ---

_envpath_load() {
    local scope entry current
    _envpath_read Process
    current=("${_envpath_entries[@]}")
    for scope in Machine User; do
        _envpath_read "$scope"
        for entry in "${_envpath_entries[@]}"; do
            _envpath_contains "$entry" "${current[@]}" || current+=("$entry")
        done
    done
    _envpath_write Process "${current[@]}"
}
_envpath_load
unset -f _envpath_load
