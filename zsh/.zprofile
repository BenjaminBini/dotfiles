eval "$(/opt/homebrew/bin/brew shellenv)"
# Keep fpath local: an exported FPATH goes stale when Homebrew upgrades zsh
typeset +x FPATH

# Must come after path_helper and brew shellenv to take precedence
export PATH="/opt/homebrew/opt/ruby/bin:/Library/Frameworks/Python.framework/Versions/3.13/bin:$PATH"
