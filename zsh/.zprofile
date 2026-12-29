

# Added by Toolbox App
export PATH="$PATH:/Users/benjaminbini/Library/Application Support/JetBrains/Toolbox/scripts"

eval "$(/opt/homebrew/bin/brew shellenv)"
# Keep fpath local: an exported FPATH goes stale when Homebrew upgrades zsh
typeset +x FPATH

# Setting PATH for Python 3.13
# The original version is saved in .zprofile.pysave
PATH="/Library/Frameworks/Python.framework/Versions/3.13/bin:${PATH}"
export PATH
export PATH="/opt/homebrew/opt/ruby/bin:$PATH"
export PATH="/Users/benjaminbini/Library/Caches/.bun/bin:$PATH"

