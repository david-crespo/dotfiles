# chordlog

A small macOS logger for finding out how much work your left pinky does.

I had pinky strain from holding Control (on Caps Lock) and Shift, and couldn't
tell which shortcuts in which apps were responsible. chordlog records the keys
pressed while left Control, left Shift, or fn is held, and how long each hold
lasted. Each entry has the frontmost app and a timestamp, so you can rank the
chords and see when they cluster.

## What it records

One JSON line per event, in `~/.local/state/chordlog/YYYY-MM-DD.jsonl`:

```json
{"app":"com.apple.Terminal","key":"h","mods":["lctrl"],"program":"vim","t":1795632000123}
{"app":"com.apple.Terminal","hold":"lctrl","keys":2,"ms":640,"program":"vim","t":1795632000700}
{"app":"com.apple.Terminal","counts":{"a":212,"q":9,"total":3480},"t":1795629600000}
```

- A key press while left Control, left Shift, or fn is held. `mods` has every
  modifier that was down, with its side. Autorepeat is skipped. `app` is the
  frontmost app's bundle ID.
- Every Escape and Tab press, with or without a modifier. If Caps Lock is your
  Escape, that is pinky work too.
- A hold of left Control, left Shift, fn, right Shift, or right Control, when
  it ends: how long it lasted and how many keys were pressed during it. A hold
  is logged only when chordlog saw both its press and its release. The
  right-hand holds are there so you can compare hands.
- In a terminal, the name of the program you were typing into (`vim`, `zsh`),
  since everything in a terminal has the same `app`. Only the name is logged,
  with no arguments or paths. See [Terminal programs](#terminal-programs).
- Hourly totals for the keys the left pinky types itself (`a`, `q`, `z`, and
  the backtick key) and for all keys, per app. A capital typed with left Shift
  is left out of the per-key totals, since it is already in the log as a hand.
  They are written at the first key press of the next hour, or when chordlog
  stops. Only totals are kept, because much of the surrounding text could be
  inferred from a timestamp on every `a`.

## What it doesn't record

- Any other key pressed without left Control, left Shift, or fn. It is counted
  in the hourly total and dropped.
- Which letter you typed with left Shift. A letter pressed with left Shift
  (and no Control, Command, or fn) is logged as `left-letter` or
  `right-letter`, for the hand that typed it. A letter pressed with right Shift
  alone is not logged.
- Anything in a program with no bundle ID, such as a game under Wine or
  CrossOver. Its keys aren't counted in the hourly totals either.
- Anything while secure input is on. macOS withholds those keystrokes from
  event taps. chordlog also checks `IsSecureEventInputEnabled()` itself and
  skips keys and holds.

Every other key pressed with left Shift is logged by name. Number and symbol
keys have the name of the unshifted key, so `(` is `"key":"9"` with
`"mods":["lshift"]`. The rest are keys like Space, Return, Delete, and the
arrows. So the punctuation you type with left Shift is in the log, with its
timestamps.

Secure input covers standard password fields in native apps and browsers. It
does not cover a `sudo` or `ssh` password prompt in a terminal (unless the
terminal has a secure keyboard entry setting and it is on), or a password
field switched to show its text. A password typed there is treated like any
other text. chordlog records its left Shift symbols by name, the hand of its
left Shift letters, the length and key count of each Shift hold on either
side, and the time of each. In a terminal those entries also have
`"program":"sudo"` or `"program":"ssh"`, so they are easy to find.

The letter groups are hardcoded for an ANSI QWERTY layout. On Dvorak, Colemak,
AZERTY, or an ISO keyboard, some letters are on keys that chordlog logs by
name, so their capitals are not reduced to a hand. Don't rely on that rule on
another layout.

## Security

- The event tap is listen-only, so chordlog can't inject or change keys. It
  needs Input Monitoring permission only, and no Accessibility access.
- The program has no network code.
- The binary is signed with the hardened runtime, so another process can't
  load its own code into chordlog to use its Input Monitoring access.
- The log directory is mode `0700`, the files are `0600`, and the directory is
  excluded from Time Machine backups. Any program running as you can still
  read it, and a local Time Machine snapshot can keep a copy for a day or so
  after you delete it.

The whole logger is [`chordlog.swift`](chordlog.swift), about 475 lines.

## Terminal programs

When the frontmost app is a terminal (Terminal, iTerm2, Ghostty, WezTerm,
kitty, Alacritty, or Rex), chordlog adds a `program` field. It checks the
access times of your `/dev/ttys*` devices to find the one that was read from
most recently, then asks the kernel for that device's foreground process. The
name is the file name the program was started as, such as `vim`. No
shell or terminal setup is required. Panes in a multiplexer such as tmux work
the same way.

In Rex, chordlog first asks the `rex` command which pane is focused in each
session's active window, and only considers those panes. It asks again after
each logged entry and at most once a second while you type, off the event tap.
Without this, a program reading input in a background pane, such as an agent
being sent text, would often be taken for the one you were typing into.

`program` is a best guess. It can be out of date just after you switch panes or
tabs. A shortcut that the terminal app handles itself (switching panes, for
example) never reaches a terminal device, and neither does a hold with no keys
in it. Even for a key that does, chordlog sees it before the program has read
it. So the first entry after a switch can have the previous pane's program. A
program reading input in a background pane, such as an agent being sent text,
can also take the attribution for a moment.

## Install

```sh
./setup.sh install
```

This compiles `chordlog.swift` to `~/.local/bin/chordlog` (the Xcode command
line tools are required) and starts it as a launchd agent. On the first run
macOS prompts for Input Monitoring access. Until you allow it, chordlog exits
at startup. launchd starts it again every 30 seconds.

macOS ties that permission to the exact binary, so `setup.sh install` rebuilds
only when `chordlog.swift` has changed. After a rebuild, allow the new binary
in System Settings > Privacy & Security > Input Monitoring. The switch will
still look on, but that grant belongs to the old binary and turning it off and
on doesn't move it. Remove the chordlog entry with the minus button, then
allow the prompt that the next start brings up.

If nothing is being logged, check whether some app has left secure input on.
Secure input is system-wide. While it is on, chordlog records nothing.

To check that it is working, hold left Control, press a few keys, and look at
today's file. To check the secure input rule, do the same in a password field
and confirm that nothing is added.

## Report

```sh
./report.ts                   # the last 7 days
./report.ts 1                 # the most recent day
./report.ts --exclude Steam   # without one app, such as a game
```

`report.ts` runs on Node 24 or later, with no dependencies. It prints the most
frequent chords per app. "Per day" means per day that has a log file. For each
modifier it prints the holds per day, how many had no keys in them (taps), the
keys per hold, and how long the holds lasted. A tap of the physical left
Control key, which Karabiner turns into the dictation toggle, is not counted as
a hold. In the log it is a left Control hold with no keys, under a second long,
and with no Escape right after it (a tap of Caps Lock, the other Control key,
has one). The number of taps left out is printed under the table. It also
prints how often the left pinky's own keys (`a`, `q`, `z`, and backtick) were
pressed, as a share of all key presses.

The "By day" table has one row per day, for following a change in habits or
key bindings. Its rates are per 1,000 key presses, since some days have more
typing than others. Of the left Shift columns, "no keys" is holds with no key
pressed, "s" is seconds held, and "same hand" is left Shift alone with a
left-hand key. The hour in progress is left out because its totals haven't
been written yet.

`--exclude` takes an app's name as shown in the report, or its bundle ID, and
can be repeated. Totals logged before chordlog kept them per app have no `app`
field and can't be excluded. On those days, an excluded app's keys still count
toward the totals.

The log is plain JSON lines, so you can query it with `jq` for anything else.
For example, the busiest hours for Control chords:

```sh
jq --raw-output 'select(.key and (.mods | index("lctrl"))) | .t / 1000 | strflocaltime("%H")' \
  ~/.local/state/chordlog/*.jsonl | sort | uniq -c
```

## Uninstall

```sh
./setup.sh uninstall
rm -r ~/.local/state/chordlog
```

Then remove chordlog from System Settings > Privacy & Security > Input
Monitoring.
