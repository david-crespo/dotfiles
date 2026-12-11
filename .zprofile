#!/bin/zsh

# clone repo and cd into it. first arg is repo name, second is optional target
# dir. further args are passed through to jj git clone
oxclone() {
  local repo_name="$1"
  local target_dir="${2:-$1}" # accept a second arg but fall back to first
  jj git clone "https://github.com/oxidecomputer/$repo_name.git" "$target_dir" "${@:3}"
  cd "$target_dir"
}

ghclone() {
  local org repo_name target_dir

  if [[ "$1" == https://github.com/* ]]; then
    # not `path`: zsh ties that to PATH, so a local one hides jj
    local repo_path="${1#https://github.com/}"
    repo_path="${repo_path%/}"
    repo_path="${repo_path%.git}"
    org="${repo_path%%/*}"
    repo_name="${repo_path#*/}"
  elif [[ "$1" == */* ]]; then
    org="${1%%/*}"
    repo_name="${1#*/}"
  fi

  if [[ -z "$org" || -z "$repo_name" ]]; then
    echo "usage: ghclone <org/repo | github-url> [target_dir]" >&2
    return 1
  fi

  target_dir="${2:-$repo_name}"
  jj git clone "https://github.com/$org/$repo_name.git" "$target_dir" "${@:3}"
  cd "$target_dir"
}

alias jw="jj watch"
alias js="jj status"
alias jd="jj diff"
alias jdnl="jj diff '~package-lock.json & ~Cargo.lock'"
alias jdp="jj diff -r @-"
alias jdpf="jj diff -f @-" # from parent so diff includes @
alias jdps="jj diff -r @- --stat"
alias jr="jj log -n 10"
alias jds="jj diff --stat"
alias jf="jj git fetch"
alias jp="jj git push"
alias jpm="jj git push --remote mine"
alias jpp="jj new && jj bookmark advance && jj git push"
# reset on top of main after being done with a PR
alias jrm="jj git fetch && jj new 'trunk()'"
alias jb="jj-jump" # see bin/jj-jump.ts
alias jsq="jj squash"
alias doc="ah tool doc open"
alias sk="node ~/oxide/skepsis/cli.ts --open-cmd 'ah tool page --name skepsis'"
alias ska="node ~/oxide/skepsis/cli.ts --send 'jq -r .prompt | ah message send' --open-cmd 'ah tool page --name skepsis'"
alias skt="node ~/oxide/skepsis/cli.ts --tui --send 'jq -r .prompt | ah message send'"

# For the ah server, which can't see aliases: the stack page's diff buttons run skepsis
export AH_SKEPSIS="node $HOME/oxide/skepsis/cli.ts"
alias koine="node ~/oxide/koine/koine.ts"
alias jjack="node ~/repos/jjack/jjack.ts"
alias aio="ai --profile oxide" # ai with work API keys
alias rfd-local='LOCAL_RFD_REPO=~/oxide/rfd npm --prefix ~/oxide/rfd-site run dev'

vpnip() { ifconfig | awk '/^[a-z]/ {i=$1} /inet / && i ~ /^utun/ {print $2; exit}'; }

# Two Claude Code accounts (see install.sh). Work (clox) is the default
# ~/.claude (CLAUDE_CONFIG_DIR unset). Personal (clod) is ~/.claude-personal.
# The repos in the private dotfiles' claude/work-repos, one path per line, use
# work. Everything else uses personal. A nested `claude` (CLAUDECODE set) uses
# the session's account, which for work has CLAUDE_CONFIG_DIR unset.
#
# A work repo requires the work account: `clod` and a nested `claude` from a
# personal session are refused there. A line ending in " default" only makes
# work the default for `claude`, and personal is still allowed.
function claude() {
  local work="$(_claude_work_repo)"
  if [[ "$work" == required ]]; then
    if [[ -n "$CLAUDECODE" && "$CLAUDE_CONFIG_DIR" == ~/.claude-personal ]]; then
      echo "claude: this repo needs the work account; this session uses personal" >&2
      return 1
    fi
    clox "$@"
  elif [[ -n "$CLAUDE_CONFIG_DIR" || -n "$CLAUDECODE" ]]; then
    command claude "$@"
  elif [[ "$work" == default ]]; then
    clox "$@"
  else
    clod "$@"
  fi
}

# Prints "required" or "default" if the current directory is in a work repo,
# and nothing otherwise. jjw workspaces are in ~/jj-workspaces, so resolve them
# to their main repo first.
function _claude_work_repo() {
  local list=~/repos/dotfiles-private/claude/work-repos
  [[ -f "$list" ]] || return 1
  local dir="$PWD"
  local root
  root="$(jj root --ignore-working-copy 2>/dev/null)"
  # In a secondary workspace, .jj/repo is a file with the path to the main
  # repo's .jj/repo.
  if [[ -n "$root" && -f "$root/.jj/repo" ]]; then
    dir="$root/.jj/$(<"$root/.jj/repo")"
    dir="${dir:A}"
  fi
  local line repo mode
  for line in ${(f)"$(<"$list")"}; do
    mode=required
    [[ "$line" == *" default" ]] && mode=default
    repo="${line% default}"
    repo="${repo/#\~/$HOME}"
    if [[ "$dir" == "$repo" || "$dir" == "$repo"/* ]]; then
      echo "$mode"
      return 0
    fi
  done
  return 1
}

# Force an account, overriding the directory and any inherited
# CLAUDE_CONFIG_DIR (except `clod` in repos that require work). Both turn on
# Code Mode (experimental) unless CLAUDE_CODE_EXPERIMENTAL_CODE_MODE is already
# set. Set it to 0 to turn Code Mode off.
function clox() { # work
  env -u CLAUDE_CONFIG_DIR \
    CLAUDE_CODE_EXPERIMENTAL_CODE_MODE="${CLAUDE_CODE_EXPERIMENTAL_CODE_MODE-1}" claude "$@"
}
function clod() { # personal
  if [[ "$(_claude_work_repo)" == required ]]; then
    echo "clod: this repo needs the work account; use clox" >&2
    return 1
  fi
  # The theme lives in settings.json, so the personal settings are the shared
  # ones plus the theme, rebuilt on each launch to pick up shared edits. The
  # private repo's settings-personal.json, if there, adds deny rules that only
  # this account gets (work material it must stay out of).
  local settings=~/.claude-personal/settings.json
  local overlay=~/repos/dotfiles-private/claude/settings-personal.json
  [[ -f "$overlay" ]] || overlay=/dev/null
  jq --slurp '.[1] as $overlay | .[0] + {theme: "custom:personal-ayu-blue"}
      | .permissions.deny += ($overlay.permissions.deny // [])' \
    ~/.claude/settings.json "$overlay" > "$settings.tmp" &&
    mv "$settings.tmp" "$settings"
  CLAUDE_CONFIG_DIR=~/.claude-personal \
    CLAUDE_CODE_EXPERIMENTAL_CODE_MODE="${CLAUDE_CODE_EXPERIMENTAL_CODE_MODE-1}" command claude "$@"
}

alias opus="clod --remote-control --model opus"
alias fable="clod --remote-control --model fable"

# The long-running agent that starts other sessions (the front-door skill).
# Opus, because it mostly resumes from a cold cache.
function frontdoor() {
  (cd ~/repos/dotfiles && clod --remote-control 'front door' --model opus /front-door)
}

# The picker, create, and rm hand back a directory to cd into on fd 3, leaving
# stdout on the terminal
function jjw() {
  case "$1" in
    "" | cd | create | c | rm)
      local wspath
      wspath="$(JJW_CD_FD=3 jjw-cmd "$@" 3>&1 1>&2)" || return 1
      [[ -n "$wspath" ]] && cd "$wspath"
      ;;
    *) jjw-cmd "$@" ;;
  esac
}

# fzf jj bookmark picker
function zjb() {
  jj b list -T 'separate("\t", name, normal_target.author().name(), normal_target.description())' |
    column -t -s "	" | # that's a tab lol
    fzf --reverse --height '25%' --accept-nth=1
}

function curr_bookmark {
  jj log --ignore-working-copy --no-graph -r 'heads(::@ & bookmarks())' \
    -T 'local_bookmarks.map(|b| b.name()).join("\n") ++ "\n"' | head -1
}

# see bin/jpl.ts — jpl --help for usage

alias jdr='jj diff --from "$(curr_bookmark)@origin"'
alias jbs='jj bookmark advance'

# jj abandon branch
function jab() {
  jj abandon -r "trunk()..$1" && jj bookmark forget "$1"
}

function nu-run {
  nu -c "source ~/.config/nushell/zsh-functions.nu; $*"
}

function nu-alias {
  alias "$1"="nu-run $1"
}

nu-alias jbt
nu-alias upgrade-ra

# prune branches, get list of delete remote references,
# attempt to delete local copies, ignoring errors
function gfp() {
  git fetch --prune 2>&1 |
    grep "\[deleted\]" |
    sed -E "s/.+origin\///g" |
    xargs git b -D 2>/dev/null
}

alias gr='git r'
alias gco='git co'

function grp() {
  local ref="${1:-HEAD}"
  git rev-parse "$ref" | ecopy
}

# Execute a command, echo output, and also copy it to the clipboard
function ecopy() {
  local output
  if [ $# -gt 0 ]; then
    output="$*"
  else
    output=$(cat)
  fi
  echo "$output (copied!)"
  echo -n "$output" | clip
}

alias server='python3 -m http.server 8000'

alias dev='npm run dev'
alias ts='if [ -x ./node_modules/.bin/tsgo ]; then ./node_modules/.bin/tsgo; else ./node_modules/.bin/tsc; fi'
alias e2e='npx playwright test'
alias e2ec='npx playwright test --project=chrome'
alias e2es='npx playwright test --project=safari'
alias e2ef='npx playwright test --project=firefox'
alias lint='npm run lint'
alias oxlint='./node_modules/.bin/oxlint'

# -v includes homepage, which is very wide
alias outdated='npm outdated --long --json | dq "R.pipe(data, R.entries, R.map(([k, v]) => [k, v.type.startsWith(\"dev\") ? \"dev\" : \"\", v.current, v.wanted, v.latest]), table)"'

alias outdated-v='npm outdated --long --json | dq "R.pipe(data, R.entries, R.map(([k, v]) => [k, v.type.startsWith(\"dev\") ? \"dev\" : \"\", v.current, v.wanted, v.latest, v.homepage]), table)"'

alias api-diff='~/oxide/console/tools/api-diff.ts'
alias bundle-size-diff='~/oxide/console/tools/bundle-size-diff.ts'
alias npm-clean='dust --no-percent-bars --depth 0 node_modules && echo "Deleting..." && rm -rf node_modules'

function brew-why() {
  for package in $(brew-outdated | awk '!/^\+/ { print $1 }'); do
    echo "---------------"
    echo "Package: $package"
    brew uses --installed "$package"
  done
}

alias nt='cargo t -p omicron-nexus --no-fail-fast --success-output immediate'

function ntpick() {
  print -z -- "nt $(ntpicker)"
}

# list all nexus integration tests and run them through fzf to pick one
function ntpicker() {
  rg -A1 "#\[nexus_test" --no-heading -N |
    rg --replace '$module::$function' --no-filename \
      --only-matching '/(?P<module>[^/]+).rs-[ ]*async fn (?P<function>test_[^(]+)' |
    fzf --reverse
}

alias update-auth='EXPECTORATE=overwrite nt unauthorized'

alias clippy='cargo xtask clippy'
alias uuid='uuidgen | tr "[:upper:]" "[:lower:]" | ecopy'

alias cdk='cd ~/oxide/oxide-computer'
alias cdd='cd ~/oxide/docs'
alias cdo='cd ~/oxide/omicron'
alias cdc='cd ~/oxide/console'

# Unlike ls, eza reads file names from stdin whenever stdin isn't a terminal,
# even without --stdin. So with no path argument, an open stdin that never
# closes (agent shells, background jobs) hangs it, and an empty one
# (</dev/null) makes it print nothing.
# https://github.com/eza-community/eza/blob/471bfbc/src/options/stdin.rs#L22-L23
# https://github.com/eza-community/eza/issues/1568
# https://github.com/eza-community/eza/issues/1725
# A path argument turns that off, so pass `.` when stdin isn't a terminal and
# no argument looks like a path. A flag with a separate value
# (`--sort name`) counts as a path; use `--sort=name`.
eza_stdin_safe() {
  if [[ -t 0 ]] || (( ${@[(I)[^-]*]} )); then eza "$@"; else eza "$@" .; fi
}
# Not named _eza: that's eza's own completion function, which this would clobber
alias ls='eza_stdin_safe'
alias l='eza_stdin_safe --all --long --group-directories-first --git'
alias lt='eza_stdin_safe --all --tree --group-directories-first --git-ignore --level=2'
alias ltt='eza_stdin_safe --all --tree --group-directories-first --git-ignore --level=3'

alias sgr='sg run -l rust --pattern'
alias sgt='sg run -l ts --pattern'
alias sgx='sg run -l tsx --pattern'
alias sga='sg run --pattern'

alias ais='ai --search -m neon'
alias aisf='ai --search -m hydrogen'
alias aif='ai -m hydrogen'
alias cbd='cb -l diff'
# alt text for the image on the clipboard. optional args steer it, e.g.
# `alt focus on the error message`
function alt() {
  local prompt="write brief alt text for a social media post. no markdown formatting, this is for screenreaders. for screenshots of apps or UIs, describe what is shown in a few sentences and quote only the text that matters to the point of the image; do not transcribe the whole screen. if the image is essentially a passage of text meant to be read, like a quote, a post, or a block of terminal output, include the full text after a very short description (if helpful), like \"screenshot of terminal output:\""
  [ $# -gt 0 ] && prompt="$prompt

guidance from the poster on what to emphasize: $*"
  ai --ephemeral --image clipboard --model hydrogen "$prompt" --quick --raw | ecopy
  return ${pipestatus[1]} # ai's exit code, so the quick terminal ding reports a failure
}

alias dashboard='ah tool dashboard'

# run the same prompt against several models (comma-separated after -m)
function aic() {
  local models="" prompt=""
  while [ $# -gt 0 ]; do
    case $1 in
      -m) models=$2; shift 2 ;;
      *)  prompt="$prompt${prompt:+ }$1"; shift ;;
    esac
  done

  local stdin=""
  [ ! -t 0 ] && stdin=$(cat)

  local IFS=,
  for m in $models; do
    echo "=== $m ==="
    if [ -n "$stdin" ]; then
      printf '%s' "$stdin" | ai -e -m "$m" "$prompt"
    else
      ai -e -m "$m" "$prompt"
    fi
    echo
  done
}

# default divisor is 4 and it seems pretty good, but you can pass a different one
function tok() {
  local div=${1:-4}
  wc -m | awk -v d="$div" '{printf("%.0f\n",$1/d)}'
}

# vipe: open $VISUAL/$EDITOR on a temp file, then emit contents to stdout
function vipe() {
  local tmp
  tmp="$(mktemp -t vipe)" || return

  # prefill from stdin if present, else start empty
  if [ -t 0 ]; then : >"$tmp"; else cat >"$tmp"; fi

  # choose editor: VISUAL > EDITOR > vi (supports quoted args)
  local -a cmd
  if [[ -n $VISUAL ]]; then
    cmd=("${(z)VISUAL}")
  elif [[ -n $EDITOR ]]; then
    cmd=("${(z)EDITOR}")
  else
    cmd=(vi)
  fi

  "${cmd[@]}" "$tmp" || { rm -f "$tmp"; return $?; }
  cat "$tmp"
  rm -f "$tmp"
}

function ghpr() {
  gh pr list --limit 100 --json number,title,updatedAt,author --template \
    '{{range .}}{{tablerow .number .title .author.name (timeago .updatedAt)}}{{end}}' |
    fzf --height 25% --reverse --accept-nth=1 |
    xargs gh pr checkout
}

alias prc='git push -u && gh pr create --web'
# open a PR in the browser. With no args in a jj repo, use the closest bookmark
# at or below @ (see curr_bookmark), which must track origin. Otherwise this is
# plain gh pr view --web.
function prv() {
  if [[ $# -gt 0 ]] || ! jj root --ignore-working-copy &>/dev/null; then
    gh pr view --web "$@"
    return
  fi
  local b
  b=$(curr_bookmark)
  if [[ -z "$b" ]]; then
    echo "prv: no bookmark at or below @" >&2
    return 1
  fi
  if [[ -z "$(jj bookmark list --ignore-working-copy --tracked --remote origin "exact:$b" -T 'if(remote, name ++ "\n")')" ]]; then
    echo "prv: bookmark $b does not track origin" >&2
    return 1
  fi
  gh pr view "$b" --web
}

function oxdocs() {
  (cd ~/oxide/docs/content && claude "/answer $*")
}

function jjdocs() {
  (cd ~/repos/jj/docs && claude "/answer $*")
}

function hxdocs() {
  (cd ~/repos/helix/book/src && claude "/answer $*")
}

# play happy sound on success and error sound on error
function bell() {
  "$@"
  (($?)) && SOUND="Sosumi" || SOUND="Funk"
  (afplay "/System/Library/Sounds/$SOUND.aiff" &)
  echo -e '\a' # terminal bell
}

function aijq() {
  local input=$(cat)
  local jq_str=$(ai --raw --ephemeral -m sonnet "write jq to $*. output the raw jq string only. no markdown, no codeblock, no backticks, no quotes")
  echo "$input" | jq "$jq_str"
}

alias tviz='~/repos/things-viz/main.ts'
alias tsearch='~/repos/things-viz/search.ts'

function tts() {
  if [ -p /dev/stdin ]; then
    edge-playback --file -
  else
    edge-playback --text "$*"
  fi
}

alias codex-cost='npx @ccusage/codex@latest -s $(date -v-7d +%Y-%m-%d)'

function ua() {
  parallel ::: \
    'codex --version && npm install -g @openai/codex@latest && codex --version' \
    'claude update' \
    'opencode upgrade' \
    'pi update'
}

# Reinstall the global npm toolchain. fnm has no default-packages mechanism
# (Schniz/fnm#139), so every `fnm install` starts with an empty global prefix
# and wipes these. Run after installing/switching a node version. Most are
# editor LSPs referenced in helix/languages.toml; pi and codex are CLI agents
# (also kept current by `ua`). This list is the source of truth.
#
# typescript@rc is the native (Go) TS7 RC: `tsc` is the compiler and
# `tsc --lsp --stdio` is the language server Helix calls. It supersedes the old
# @typescript/native-preview `tsgo` binary. Pinned to the rc tag rather than a
# caret because prerelease versions don't range-match cleanly; once TS7 ships
# stable, switch to a caret.
function npm-globals() {
  npm install -g \
    typescript@^7.0.2 \
    vscode-langservers-extracted@^4.10.0 \
    @tailwindcss/language-server@^0.14.29 \
    @astrojs/language-server@^2.16.10 \
    svelte-language-server@^0.18.5 \
    @earendil-works/pi-coding-agent@latest \
    @openai/codex@latest
}

source "$HOME/.cargo/env"

export PATH="$HOME/.local/bin:$PATH"

# omicron things obviously. Appended, not prepended: agents can write to these
# dirs from the sandbox, so they must not be able to shadow another command.
export PATH="$PATH:$HOME/oxide/omicron/out/cockroachdb/bin"
export PATH="$PATH:$HOME/oxide/omicron/out/clickhouse"
export PATH="$PATH:$HOME/oxide/omicron/out/mg-ddm/root/opt/oxide/mg-ddm/bin"
export PATH="$PATH:$HOME/oxide/omicron/out/mgd/root/opt/oxide/mgd/bin"
export PATH="$PATH:$HOME/oxide/omicron/out/dendrite-stub/bin"

# Untracked secrets/env (API keys, etc.)
[[ -f "$HOME/.env.local" ]] && source "$HOME/.env.local"

# Added by Obsidian
export PATH="$PATH:/Applications/Obsidian.app/Contents/MacOS"

# gate these to suppress noisy warnings whenever codex runs things
[[ -o interactive ]] || return
eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /home/linuxbrew/.linuxbrew/bin/brew shellenv)"
eval "$(fnm env --use-on-cd --resolve-engines=false --shell zsh)"

# Homebrew's ssh doesn't read key passphrases from Keychain. When the agent
# has no keys, as after a restart, Apple's ssh-add loads all keys whose
# passphrases are in Keychain. `ssh-add -l` exits 1 when the agent is empty
# and 2 when it can't reach one.
if [[ $OSTYPE == darwin* && -x /usr/bin/ssh-add ]]; then
  /usr/bin/ssh-add -l &>/dev/null
  (( $? == 1 )) && /usr/bin/ssh-add --apple-load-keychain &>/dev/null
fi
