# Move the cursor with Ctrl/Option/Cmd+arrow, and select by adding Shift.
#   Ctrl or Option   ←/→ by word, ↑/↓ by line
#   Cmd              ←/→ to the line's start/end, ↑/↓ to the command's start/end
# While text is selected, typing or pasting replaces it, Backspace deletes it,
# Cmd+C copies it and Cmd+X cuts it. Any other key deselects, then acts as usual.
# Without a selection, Cmd+Backspace deletes to the line's start.
# Cmd+Z undoes and Cmd+Shift+Z redoes.

_buffer-start() { CURSOR=0 }
_buffer-end() { CURSOR=$#BUFFER }
# On the last line, go to its end, like up-line goes to the first line's start.
_line-down() { if [[ $RBUFFER == *$'\n'* ]]; then zle .down-line; else CURSOR=$#BUFFER; fi }
zle -N _line-down
zle -N _buffer-start
zle -N _buffer-end

# The keymap in use while text is selected.
bindkey -N selection

_selection-end() {
  REGION_ACTIVE=0
  zle -K main
}

_selection-remove() {
  local start=$(( MARK < CURSOR ? MARK : CURSOR )) end=$(( MARK > CURSOR ? MARK : CURSOR ))
  BUFFER="${BUFFER[1,start]}${BUFFER[end+1,-1]}"
  CURSOR=$start
  _selection-end
}

_selection-copy() {
  (( REGION_ACTIVE )) || return 0
  local start=$(( MARK < CURSOR ? MARK : CURSOR )) end=$(( MARK > CURSOR ? MARK : CURSOR ))
  print -rn -- "${BUFFER[start+1,end]}" | pbcopy
}

_selection-cut() {
  (( REGION_ACTIVE )) || return 0
  _selection-copy && _selection-remove
}

# These two hand the key back to the main keymap.
_selection-cancel() { _selection-end; zle -U -- "$KEYS" }
_selection-replace() { _selection-remove; zle -U -- "$KEYS" }

() {
  local name
  for name in remove copy cut cancel replace; do zle -N _selection-$name; done

  bindkey -M selection -R '^@-^_' _selection-cancel
  bindkey -M selection -R ' -~' _selection-replace
  bindkey -M selection -R '\M-^@-\M-^?' _selection-replace
  bindkey -M selection '^[[200~' _selection-replace # paste
  bindkey -M selection '^?' _selection-remove
  bindkey -M selection '^H' _selection-remove
  bindkey -M selection '^[[3~' _selection-remove
  bindkey -M selection '^[^?' _selection-remove # Option+Backspace

  # kitty.conf sends Ctrl+X Backspace for Cmd+Backspace.
  bindkey '^X^?' backward-kill-line
  bindkey -M selection '^X^?' _selection-remove

  local keymap
  for keymap in main selection; do
    bindkey -M $keymap '^[[99;9u' _selection-copy
    bindkey -M $keymap '^[[120;9u' _selection-cut
  done

  bindkey '^[[122;9u' undo  # Cmd+Z
  bindkey '^[[122;10u' redo # Cmd+Shift+Z

  # Arrows arrive as ESC [ 1 ; <modifier> <A-D>, and Shift adds 1 to the modifier.
  # Selecting uses the built-in widgets (leading dot), because zsh-autosuggestions
  # makes the others accept its suggestion.
  local arrow modifier key widget
  for arrow modifier widget in \
    A 1 up-line            B 1 _line-down \
    C 1 forward-char       D 1 backward-char \
    A 3 up-line            B 3 _line-down \
    C 3 emacs-forward-word D 3 backward-word \
    A 5 up-line            B 5 _line-down \
    C 5 emacs-forward-word D 5 backward-word \
    A 9 _buffer-start      B 9 _buffer-end \
    C 9 end-of-line        D 9 beginning-of-line
  do
    (( modifier > 1 )) && bindkey "^[[1;$modifier$arrow" $widget
    [[ $widget == _* ]] || widget=.$widget
    key="^[[1;$(( modifier + 1 ))$arrow"
    functions[_select$widget]="
      (( REGION_ACTIVE )) || { MARK=\$CURSOR; REGION_ACTIVE=1; zle -K selection }
      zle $widget"
    zle -N _select$widget
    bindkey $key _select$widget
    bindkey -M selection $key _select$widget
  done
}
