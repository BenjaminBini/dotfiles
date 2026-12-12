export XDG_BIN_HOME="$HOME/.local/bin"
export XDG_CACHE_HOME="$HOME/Library/Caches"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_RUNTIME_DIR="/tmp"
export XDG_STATE_HOME="$HOME/.local/state"

export PATH="$XDG_BIN_HOME:$PATH"
export PATH="$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.rd/bin:$PATH"
export PATH="$HOME/bin:$HOME/.local/bin:/usr/local/bin:$PATH"
export PATH="/Library/Frameworks/Python.framework/Versions/3.13/bin:/System/Cryptexes/App/usr/bin:$PATH"
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
export PATH="/var/run/com.apple.security.cryptexd/codex.system/bootstrap/usr/local/bin:/var/run/com.apple.security.cryptexd/codex.system/bootstrap/usr/bin:$PATH"
export PATH="/var/run/com.apple.security.cryptexd/codex.system/bootstrap/usr/appleinternal/bin:/Library/Apple/usr/bin:/Applications/Little Snitch.app/Contents/Components:$PATH"
export PATH="/Applications/VMware Fusion.app/Contents/Public:/Applications/iTerm.app/Contents/Resources/utilities:/Users/benjaminbini/Library/Application Support/JetBrains/Toolbox/scripts:$PATH"
export PATH="/opt/homebrew/opt/fzf/bin:$HOME/.kit/bin:$HOME/.spicetify:$PATH"
export PATH="/opt/homebrew/share/google-cloud-sdk/bin:$PATH"

# Define paths for common programs not using XDG
export ZDOTDIR="$XDG_CONFIG_HOME/zsh"
export GNUPGHOME="$XDG_CONFIG_HOME/gnupg"
export NODE_REPL_HISTORY="$XDG_STATE_HOME/node/repl_history";
export NPM_CONFIG_CACHE="$XDG_CACHE_HOME/npm"
export NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"

export GOPATH="$XDG_DATA_HOME/go"
export GRADLE_USER_HOME="$XDG_DATA_HOME/gradle"
export DOTNET_CLI_HOME="$XDG_DATA_HOME/dotnet"
export AZURE_CONFIG_DIR="$XDG_DATA_HOME/azure"
export ANDROID_USER_HOME="$XDG_DATA_HOME/android"
export ANDROID_AVD_HOME="$XDG_DATA_HOME/android/avd"
export ADOTDIR="$XDG_DATA_HOME/antigen"
export DOCKER_CONFIG="$XDG_CONFIG_HOME/docker"
export RUSTUP_HOME="$XDG_DATA_HOME/rustup"
export NVM_DIR="$XDG_DATA_HOME/nvm"
export NUGET_PACKAGES="$XDG_CACHE_HOME/NuGetPackages"
export SONARLINT_USER_HOME="$XDG_DATA_HOME/sonarlint"
export PGPASSFILE="$XDG_CONFIG_HOME/pg/pgpass"
export NB_DIR="$XDG_DATA_HOME/nb"
export NBRC_PATH="$XDG_CONFIG_HOME/nbrc"
export CODEX_HOME="$XDG_CONFIG_HOME/codex"
export PI_CODING_AGENT_DIR="$XDG_CONFIG_HOME/pi/agent"
export LESSHISTFILE="$XDG_STATE_HOME/lesshst"
export PYTHON_HISTORY="$XDG_STATE_HOME/python_history"
export SHELL_SESSIONS_DISABLE=1
export ENABLE_TOOL_SEARCH="true"


export EDITOR="code"
export VISUAL="code"

export HISTSIZE=10000                   # Maximum events for internal history
export SAVEHIST=10000                   # Maximum events in history file

export SWIFTLY_HOME_DIR="$XDG_CONFIG_HOME/swiftly"
export SWIFTLY_BIN_DIR="$XDG_BIN_HOME/bin"
export PATH="$CODEX_HOME/bin:$PATH"

export CLAUDE_CONFIG_DIR="$HOME/.claude"

[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"


# Secrets locaux (non suivis par git)
[ -f "$ZDOTDIR/.zsh_secrets" ] && source "$ZDOTDIR/.zsh_secrets"
