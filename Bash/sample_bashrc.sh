# shellcheck shell=bash
# Add these lines to ~/.bashrc. Adjust ENV_SCRIPTS_DIR to where this repo lives.
ENV_SCRIPTS_DIR="$HOME/dev/EnvironmentScripts"

eval "$(oh-my-posh init bash --config "$ENV_SCRIPTS_DIR/emodipt-extend.omp.json")"

. "$ENV_SCRIPTS_DIR/Bash/git-aliases.sh"
. "$ENV_SCRIPTS_DIR/Bash/control-env-path.sh"
