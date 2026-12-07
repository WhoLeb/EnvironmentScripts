# shellcheck shell=bash
# Git shortcuts. Source this file from ~/.bashrc.

# Drop any aliases with the same names (e.g. from oh-my-bash or distro defaults),
# otherwise they shadow or break the function definitions below.
unalias ga gaa gs gst gstp gl gco gb gsw gpl gpf gcm gca gcan gd gdmb gmb 2>/dev/null

function ga   { git add "$@"; }
function gaa  { git add .; }
function gs   { git status -s; }
function gst  { git stash "$@"; }
function gstp { git stash pop; }
function gco  { git checkout "$@"; }
function gb   { git branch "$@"; }
function gsw  { git switch "$@"; }
function gpl  { git pull; }
function gpf  { git push --force-with-lease; }
function gca  { git commit --amend "$@"; }
function gcan { git commit --amend --no-edit; }
function gd   { git diff "$@"; }

# gl [n] [extra git-log args]  - compact graph of the last n commits (default 15)
function gl {
    local n=${1:-15}
    (( $# )) && shift
    git log --oneline --graph --decorate -"$n" "$@"
}

# gcm <message>  - commit with a message; unquoted words are joined with spaces
function gcm { git commit -m "$*"; }

# Splits args into up to two positionals (base, target) and everything else.
# Arguments starting with '-' and anything after '--' go to the "rest" list.
_git_split_base_target() {
    _gbt_pos=() _gbt_rest=()
    while (( $# )); do
        case $1 in
            --) _gbt_rest+=("$@"); break ;;
            -*) _gbt_rest+=("$1") ;;
            *)  if (( ${#_gbt_pos[@]} < 2 )); then _gbt_pos+=("$1"); else _gbt_rest+=("$1"); fi ;;
        esac
        shift
    done
}

# gdmb [base=development] [target=HEAD] [git-diff args]  - diff since merge base
function gdmb {
    _git_split_base_target "$@"
    git diff "${_gbt_pos[0]:-development}...${_gbt_pos[1]:-HEAD}" "${_gbt_rest[@]}"
}

# gmb [base=development] [target=HEAD] [git-merge-base args]  - print merge base
function gmb {
    _git_split_base_target "$@"
    git merge-base "${_gbt_rest[@]}" "${_gbt_pos[0]:-development}" "${_gbt_pos[1]:-HEAD}"
}
