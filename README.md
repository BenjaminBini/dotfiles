# Bootstrap

## Install HomeBrew and 1Password

Install HomeBrew.

```shell
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
echo >> ~/.zprofile
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
eval "$(/opt/homebrew/bin/brew shellenv)"
brew install --cask 1password
```

## Configure 1Password

When 1Password is installed (with setup.sh):

- Launch 1Password app
- Login
- In the developer section:
  - Enable SSH Agent
  - Enable CLI integration
- Add the necessary SSH Keys if they are not already uploaded

## Install dotfiles

```shell
./install
```

## Window management

[OmniWM](https://omniwm.app) manages the windows, the bar and most shortcuts. `~/.config/omniwm` links to `omniwm/`:

- `settings.luau`: settings and built-in shortcuts. OmniWM rewrites it when a setting changes in the app.
- `init.luau`: scripted shortcuts, including the app shortcuts.
- `shell/shell.luau`: the bar and the island.
- `shell/widgets/window-list/`: the list of an app's windows, shown while Hyper is held.

Hyper is Caps Lock held down. OmniWM names keys by their position on a US keyboard; the keys below are the ones printed on an AZERTY keyboard.

| Shortcut | Action |
| --- | --- |
| Hyper + arrow | Focus the window in that direction |
| Hyper + Shift + arrow | Move the window in that direction |
| Hyper + 1…9 | Go to a workspace (with Shift: move the window there) |
| Hyper + Space | Switch between one tile and two columns |
| Hyper + Shift + Space | Float or tile the window |
| Hyper + Return | Toggle fullscreen |
| Hyper + Shift + Return | Move the window to the display with the cursor |
| Hyper + letter | Open an app, then cycle through its windows |

| Letter | App | Letter | App |
| --- | --- | --- | --- |
| A | Activity Monitor | P | Wispr Flow |
| C | Claude | Q | QSpace Pro |
| E | Excel | S | Spotify |
| F | Firefox Nightly | T | iTerm2 |
| G | Fork | V | VS Code |
| L, M | Slack | W | Word |
| O | Outlook | X | Codex |
| | | Z | System Settings |
