#!/bin/zsh

function prompt_pwd() {
  local pwd=$PWD

  # replace leading $HOME/repos/ with empty string
  pwd=${pwd/#$HOME\/repos\//}
  # replace leading $HOME/oxide/ with empty string
  pwd=${pwd/#$HOME\/oxide\//}
  # replace leading $HOME/jj-workspaces/ with empty string
  pwd=${pwd/#$HOME\/jj-workspaces\//}
  # replace leading $HOME/ with ~
  pwd=${pwd/#$HOME/\~}

  echo "$pwd"
}

# jj prompt logic based on https://github.com/jj-vcs/jj/wiki/Shell-Prompt
# but heavily modified

function is_jj_or_git() {
  local dir=$PWD
  while [[ $dir != "/" ]]; do
    [[ -d $dir/.jj ]] && echo jj && return
    [[ -d $dir/.git ]] && echo git && return
    dir=${dir:h} # remove last segment, i.e., move up a dir
  done
}

function jjgit_prompt() {
  local vcs="$(is_jj_or_git)" # jj, git, or ""
  if [[ $vcs = jj ]]; then
    # --ignore-working-copy means don't look at files and update jj state
    # zsh_prompt is in jj/config.toml
    jj log -r @ --ignore-working-copy --no-pager --no-graph --color=always \
      -T zsh_prompt 2>/dev/null
  elif [[ $vcs = git ]]; then
    local gitprompt=$(git --no-pager log -1 --pretty='%D' 2>/dev/null)
    gitprompt="${gitprompt/HEAD -> /}"
    [[ $gitprompt == "HEAD" ]] && gitprompt="detached: $(git log -1 --color=always --oneline)"
    echo "[$gitprompt]"
  fi
}

function ps1_jjgit_prompt() {
  local jgp=$(jjgit_prompt)
  local pwd=$(prompt_pwd)
  PROMPT="%K{green}%F{black} ${pwd} %f%k %{${jgp}%}
\$ "
  # mark prompt start/end (OSC 133)
  [[ $TERM_PROGRAM == rex ]] && PROMPT=$'%{\e]133;A\a%}'"$PROMPT"$'%{\e]133;B\a%}'
}

precmd_functions+=(ps1_jjgit_prompt)

# Ghostty injects OSC 133 shell integration itself. Rex doesn't, so mark
# command start and end here.
if [[ $TERM_PROGRAM == rex ]]; then
  function _osc133_preexec() { print -n '\e]133;C\a' }
  function _osc133_precmd() { print -n '\e]133;D\a' }
  preexec_functions+=(_osc133_preexec)
  precmd_functions=(_osc133_precmd $precmd_functions)
fi

# Report a quick terminal command that ran for 5 seconds or more as done or
# failed (OSC 7501). Rex plays its Program Activity sound for the report if
# the quick terminal is hidden by then.
if [[ $TERM_PROGRAM == rex ]]; then
  zmodload zsh/datetime
  function _quick_ding_preexec() { _quick_ding_start=$EPOCHSECONDS }
  function _quick_ding_precmd() {
    local exit_code=$? start=$_quick_ding_start state=done
    _quick_ding_start=
    [[ -n $start ]] && (( EPOCHSECONDS - start >= 5 )) || return
    (( exit_code == 130 )) && return # ctrl-c
    (( exit_code )) && state=error
    # look up the session label the first time it's needed
    : ${_quick_ding_session:=$(rex session inspect --json 2>/dev/null | jq --raw-output .label)}
    [[ $_quick_ding_session == quick-terminal ]] || return
    print -n "\e]7501;state=$state\e\\"
  }
  preexec_functions+=(_quick_ding_preexec)
  # first, so $? is still the command's exit code
  precmd_functions=(_quick_ding_precmd $precmd_functions)
fi

function set_title() {
  local title="$1"
  # ah sets the tab label from this and the agents in the tab. Interactive
  # shells right in Rex only: an agent's Bash calls, and shells in a tmux it
  # starts, inherit its REX_BLOCK, and a cd in one would report the agent's
  # own pane as a shell. An interactive zsh an agent runs passes this check;
  # ah drops its report, because its env has an agent session id.
  if [[ -o interactive && -n $REX_BLOCK && $TERM_PROGRAM == rex ]] && (( $+commands[ah] )); then
    # No terminal on stdin: node resets the terminal's mode when it exits, which
    # would undo the raw mode of a TUI started right after a cd.
    ah hook shell "$title" >/dev/null 2>&1 </dev/null &!
  fi
  # Titles the pane header
  echo -ne "\033]0;$title\007"
}

# zsh hook to update title on directory change
function chpwd() {
  set_title "$(prompt_pwd)"
}

set_title "$(prompt_pwd)"

# ctrl-xe to edit command in $EDITOR
autoload -U edit-command-line
# # Emacs style shortcuts
zle -N edit-command-line
bindkey '^xe' edit-command-line
bindkey '^x^e' edit-command-line
# needed to make cmd+backspace esc:w work in ghostty
bindkey '\ew' backward-kill-line

# ctrl-z toggles between shell and a suspended process (e.g., helix)
fancy-ctrl-z () {
  if [[ $#BUFFER -eq 0 ]]; then
    BUFFER="fg"
    zle accept-line
  else
    zle push-input
    zle clear-screen
  fi
}
zle -N fancy-ctrl-z
bindkey '^Z' fancy-ctrl-z

# disable history expansion so I can type ! in commit messages with impunity
setopt NO_BANG_HIST

export PATH="$HOME/.yarn/bin:$HOME/.config/yarn/global/node_modules/.bin:$PATH"
export PATH="$HOME/go/bin:$PATH"

export HOMEBREW_NO_ENV_HINTS=1
export EDITOR=hx
export HISTSIZE=10000

source <(fzf --zsh)
# works to exclude a lot but means you can't look inside node_modules
export FZF_CTRL_T_COMMAND='fd --type f --hidden --follow --exclude .git --exclude .jj'

# ctrl-x n: pick files from the nearest .claude/notes up the tree, newest first
# (notes start with a date), like space o n in helix. ctrl-t misses them
# because they're gitignored.
fzf-notes-widget() {
  local root=$PWD
  until [[ -d $root/.claude/notes || $root == / ]]; do root=${root:h}; done
  local dir=${root%/}/.claude/notes
  if [[ ! -d $dir ]]; then
    zle -M "no .claude/notes in $PWD or above"
    return 1
  fi
  local -a picked
  # dated notes first, then stray files like screenshots
  picked=(${(f)"$(print -rl -- $dir/[0-9]*(.NOn:t) $dir/[^0-9]*(.NOn:t) |
    fzf --multi --height 40% --reverse --scheme=path --tiebreak=index \
      --preview "bat --color=always --style=plain ${(q)dir}/{}")"})
  local prefix=${dir#$PWD/} f
  for f in $picked; do LBUFFER+="${(q)prefix}/${(q)f} "; done
  zle reset-prompt
}
zle -N fzf-notes-widget
bindkey '^Xn' fzf-notes-widget
bindkey '^X^N' fzf-notes-widget

export DENO_INSTALL="$HOME/.deno"
export PATH="$DENO_INSTALL/bin:$PATH"

# bun
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

eval "$(atuin init zsh --disable-up-arrow)"

# ~/.bun has bun's _bun completion. Sourcing it instead runs a second
# compinit with a different fpath, which rebuilds .zcompdump on every start.
fpath=(~/.zsh/completion ~/.bun $fpath)
autoload -U compinit
compinit
compdef eza_stdin_safe=eza # wrapper defined in .zprofile
eval "$(zoxide init zsh)"

source <(COMPLETE=zsh jj)

# Added by LM Studio CLI (lms)
export PATH="$PATH:$HOME/.lmstudio/bin"
# End of LM Studio CLI section

# opencode
export PATH=$HOME/.opencode/bin:$PATH


# BEGIN opam configuration
# This is useful if you're using opam as it adds:
#   - the correct directories to the PATH
#   - auto-completion for the opam binary
# This section can be safely removed at any time if needed.
[[ ! -r "$HOME/.opam/opam-init/init.zsh" ]] || source "$HOME/.opam/opam-init/init.zsh" > /dev/null 2> /dev/null
# END opam configuration

# nub
export PATH="$HOME/.nub/bin:$PATH"
