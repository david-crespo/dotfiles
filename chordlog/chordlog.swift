// chordlog: record how much work the left pinky does on a Mac keyboard.
//
// A listen-only event tap that appends one JSON line per event to
// ~/.local/state/chordlog/YYYY-MM-DD.jsonl. It records:
//
//   - keys pressed while left Control, left Shift, or fn is held
//   - Escape and Tab presses
//   - how long each Control, Shift, and fn hold lasted
//   - hourly totals for the left pinky's own keys (a, q, z, `)
//   - in a terminal, the name of the program that was being typed into
//
// Every other keystroke is dropped in the callback and never stored. Letters
// typed with Shift alone are reduced to which hand typed them, so the log
// has no text in it. Nothing is recorded while secure input is on.

import AppKit
import Carbon.HIToolbox

struct Modifier {
  let name: String
  /// The key code a flagsChanged event has when this key goes down or up
  let keyCode: Int64
  /// Bit in CGEventFlags. The low bits are the per-side masks from IOKit's
  /// IOLLEvent.h (NX_DEVICELCTLKEYMASK and friends).
  let flag: UInt64
}

let modifiers = [
  Modifier(name: "lctrl", keyCode: 59, flag: 0x1),
  Modifier(name: "lshift", keyCode: 56, flag: 0x2),
  Modifier(name: "rshift", keyCode: 60, flag: 0x4),
  Modifier(name: "lcmd", keyCode: 55, flag: 0x8),
  Modifier(name: "rcmd", keyCode: 54, flag: 0x10),
  Modifier(name: "lopt", keyCode: 58, flag: 0x20),
  Modifier(name: "ropt", keyCode: 61, flag: 0x40),
  Modifier(name: "rctrl", keyCode: 62, flag: 0x2000),
  Modifier(name: "fn", keyCode: 63, flag: 0x80_0000),
]

/// A key is logged only when one of these is held.
let pinkyModifiers: Set = ["lctrl", "lshift", "fn"]
/// Holds of these are logged with their duration. The right-hand ones are
/// here for comparison: they show whether the right pinky does any of this.
let timedModifiers: Set = ["lctrl", "lshift", "fn", "rshift", "rctrl"]
/// With one of these held, a key is a command and not text, so it is logged
/// by name.
let commandModifiers: Set = ["lctrl", "rctrl", "lcmd", "rcmd", "fn"]

/// Apps where the frontmost app says little, because the keys go to whatever
/// program is running in the focused pane.
let terminals: Set = [
  "com.superlogical.rex", "com.apple.Terminal", "com.googlecode.iterm2",
  "com.mitchellh.ghostty", "com.github.wez.wezterm", "net.kovidgoyal.kitty",
  "org.alacritty",
]

/// Logged with or without a modifier. Caps Lock is often remapped to Escape.
let alwaysLogged: Set<Int64> = [53, 48]
/// Keys the left pinky types. These are only totalled per hour, because a
/// timestamp on every "a" would say a lot about the text around it.
let countedKeys: [Int64: String] = [0: "a", 12: "q", 6: "z", 50: "`"]

// ANSI layout key codes (kVK_ANSI_*)
let leftLetters: [Int64: String] = [
  12: "q", 13: "w", 14: "e", 15: "r", 17: "t", 0: "a", 1: "s", 2: "d", 3: "f", 5: "g",
  6: "z", 7: "x", 8: "c", 9: "v", 11: "b",
]
let rightLetters: [Int64: String] = [
  16: "y", 32: "u", 34: "i", 31: "o", 35: "p", 4: "h", 38: "j", 40: "k", 37: "l",
  45: "n", 46: "m",
]
/// Logged by name whatever is held. Symbols are named for the unshifted key,
/// so "(" is lshift+9.
let namedKeys: [Int64: String] = [
  50: "`", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8",
  25: "9", 29: "0", 27: "-", 24: "=", 33: "[", 30: "]", 42: "\\", 41: ";", 39: "'",
  43: ",", 47: ".", 44: "/",
  36: "return", 48: "tab", 49: "space", 51: "delete", 53: "escape", 117: "fwd-delete",
  123: "left", 124: "right", 125: "down", 126: "up", 115: "home", 119: "end",
  116: "pageup", 121: "pagedown",
]

func keyName(_ code: Int64, held: [String]) -> String {
  if let name = namedKeys[code] { return name }
  let isCommand = held.contains { commandModifiers.contains($0) }
  if let name = leftLetters[code] { return isCommand ? name : "left-letter" }
  if let name = rightLetters[code] { return isCommand ? name : "right-letter" }
  return "key\(code)"
}

struct Entry: Encodable {
  /// Milliseconds since the Unix epoch
  var t: Int
  var app: String?
  /// In a terminal, the foreground program, such as hx or zsh
  var program: String?
  // A key press
  var key: String?
  var mods: [String]?
  // A finished modifier hold: how long, and how many keys were pressed in it
  var hold: String?
  var ms: Int?
  var keys: Int?
  // Key presses in `app` in the hour starting at t, whatever was held
  var counts: [String: Int]?
}

final class Log {
  let dir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".local/state/chordlog")
  let encoder = JSONEncoder()
  let dayFormat = DateFormatter()

  init() {
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    // Without these, a non-Gregorian system calendar changes the file names
    dayFormat.locale = Locale(identifier: "en_US_POSIX")
    dayFormat.timeZone = .autoupdatingCurrent
    dayFormat.dateFormat = "yyyy-MM-dd"
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    chmod(dir.path, 0o700)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    var url = dir
    try? url.setResourceValues(values)
  }

  /// Append to the file for the entry's day. The file is opened for each
  /// entry, so deleting it takes effect at once.
  func write(_ entry: Entry) {
    guard var line = try? encoder.encode(entry) else { return }
    line.append(0x0A)
    let day = dayFormat.string(from: Date(timeIntervalSince1970: Double(entry.t) / 1000))
    let path = dir.appendingPathComponent("\(day).jsonl").path
    let fd = open(path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_NONBLOCK, 0o600)
    guard fd >= 0 else { return }
    _ = line.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
    close(fd)
  }
}

let log = Log()
/// Modifiers that are down now: when each went down (event time, nanoseconds)
/// and how many keys have been pressed since. `since` is 0 when the press
/// itself wasn't seen, and such a hold is never logged.
var held: [String: (since: UInt64, keys: Int)] = [:]
var tap: CFMachPort?
/// This hour's key presses, by app and then by key
var counts: [String: [String: Int]] = [:]
var countsHour = 0

func flushCounts() {
  for (app, keys) in counts.sorted(by: { $0.key < $1.key }) {
    log.write(Entry(t: countsHour * 3_600_000, app: app, counts: keys))
  }
  counts = [:]
}

func frontApp() -> String {
  NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
}

/// True when nothing should be recorded: during secure input, and in a
/// program with no bundle ID. That is a game under Wine or CrossOver, where
/// held Shift and arrow keys aren't typing.
func paused() -> Bool {
  IsSecureEventInputEnabled()
    || NSWorkspace.shared.frontmostApplication?.bundleIdentifier == nil
}

func count(_ code: Int64, byKey: Bool) {
  let hour = Int(Date().timeIntervalSince1970) / 3600
  if hour != countsHour {
    flushCounts()
    countsHour = hour
  }
  let app = frontApp()
  counts[app, default: [:]]["total", default: 0] += 1
  if byKey, let name = countedKeys[code] { counts[app]?[name, default: 0] += 1 }
}

/// Rex is a terminal multiplexer with many panes, and programs in background
/// panes read from their terminals too, so "the terminal that last read
/// input" is often not the one being typed into. Rex can say which pane is
/// focused in each session's active window. Only those are candidates.
final class Rex {
  static let path = [
    "\(NSHomeDirectory())/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
    "/opt/homebrew/bin/rex", "/usr/local/bin/rex",
  ].first { FileManager.default.isExecutableFile(atPath: $0) }
  static let queue = DispatchQueue(label: "rex")

  /// Terminal devices of the focused panes. Read and written on the main
  /// thread. Empty when Rex can't be asked, and then every terminal counts.
  static var focused: Set<dev_t> = []
  static var refreshing = false
  static var refreshed = Date.distantPast

  static func call(_ arguments: [String]) -> [String: Any]? {
    guard let path else { return nil }
    let rex = Process()
    let output = Pipe()
    rex.executableURL = URL(fileURLWithPath: path)
    rex.arguments = arguments
    rex.standardOutput = output
    rex.standardError = FileHandle.nullDevice
    guard (try? rex.run()) != nil else { return nil }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
  }

  /// The terminal device of each session's focused pane. A few rex calls,
  /// about 100 ms in all, so never on the main thread.
  static func focusedTerminals() -> Set<dev_t> {
    var devices: Set<dev_t> = []
    let sessions = call(["ls", "--json"])?["sessions"] as? [[String: Any]] ?? []
    for case let session as String in sessions.map({ $0["session_id"] }) {
      guard
        let view = call(["api", "call", "-s", session, "session.view"]),
        let windows = view["windows"] as? [[String: Any]],
        let window = windows.first(where: {
          $0["window_id"] as? String == view["active_window_id"] as? String
        }),
        let block = window["focused_block_id"] as? String,
        let process = call(["block", "call", "-s", session, "-b", block, "process"]),
        let foreground = process["foreground"] as? [String: Any],
        let pid = foreground["pid"] as? Int32
      else { continue }
      // A pane on another machine has a pid that means nothing here
      var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
      var info = kinfo_proc()
      var size = MemoryLayout<kinfo_proc>.stride
      guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { continue }
      let name = withUnsafeBytes(of: &info.kp_proc.p_comm) {
        String(cString: $0.bindMemory(to: CChar.self).baseAddress!)
      }
      guard let known = foreground["name"] as? String, known.hasPrefix(name) else { continue }
      devices.insert(info.kp_eproc.e_tdev)
    }
    return devices
  }

  /// Start a refresh unless one is running. Focus mostly moves with a chord,
  /// so this runs after each logged entry, and otherwise once a second.
  static func refresh(ifOlderThan age: TimeInterval = 0) {
    if refreshing || Date().timeIntervalSince(refreshed) < age { return }
    refreshing = true
    queue.async {
      let devices = focusedTerminals()
      DispatchQueue.main.async {
        focused = devices
        refreshed = Date()
        refreshing = false
      }
    }
  }
}

/// The file name a process was started as. The kernel saves the path given
/// to exec ahead of the arguments, with symlinks unresolved, so a program
/// installed as bin/claude -> versions/2.1.332 is "claude". Unlike argv[0],
/// programs don't rewrite it to hold a title or arguments. Fails for another
/// user's process, such as sudo.
func invokedName(_ pid: pid_t) -> String? {
  var query = [CTL_KERN, KERN_PROCARGS2, pid]
  var size = 0
  guard sysctl(&query, 3, nil, &size, nil, 0) == 0 else { return nil }
  var buffer = [UInt8](repeating: 0, count: size)
  guard sysctl(&query, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return nil }
  // The buffer is argc (4 bytes), then the path, NUL-terminated
  let path = buffer[4..<size].prefix { $0 != 0 }
  return String(decoding: path, as: UTF8.self).split(separator: "/").last.map(String.init)
}

/// The foreground program of the terminal that last read input. A terminal
/// device's access time moves when a program reads from it, so the newest one
/// is where the last key (or mouse or focus report) went. This works for any
/// terminal app and for panes inside a multiplexer.
func terminalProgram(among candidates: Set<dev_t> = []) -> String? {
  var newest: (device: dev_t, time: timespec)?
  for name in (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
  where name.hasPrefix("ttys") {
    var info = stat()
    guard stat("/dev/\(name)", &info) == 0, info.st_uid == getuid() else { continue }
    if !candidates.isEmpty && !candidates.contains(info.st_rdev) { continue }
    let time = info.st_atimespec
    if let newest, (newest.time.tv_sec, newest.time.tv_nsec) >= (time.tv_sec, time.tv_nsec) {
      continue
    }
    newest = (info.st_rdev, time)
  }
  guard let newest else { return nil }

  // Ask the kernel for the processes on that terminal. This runs inside the
  // tap callback, so it can't wait on a subprocess like ps.
  var query = [CTL_KERN, KERN_PROC, KERN_PROC_TTY, newest.device]
  var size = 0
  guard sysctl(&query, 4, nil, &size, nil, 0) == 0 else { return nil }
  let stride = MemoryLayout<kinfo_proc>.stride
  var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 8)
  size = processes.count * stride
  guard sysctl(&query, 4, &processes, &size, nil, 0) == 0 else { return nil }

  // The foreground program leads the terminal's foreground process group. If
  // the leader has exited, as in a finished pipeline stage, take the newest
  // member of the group.
  let foreground = processes.prefix(size / stride)
    .filter { $0.kp_eproc.e_pgid == $0.kp_eproc.e_tpgid }
    .sorted { $0.kp_proc.p_pid < $1.kp_proc.p_pid }
  guard
    var chosen = foreground.first(where: { $0.kp_proc.p_pid == $0.kp_eproc.e_tpgid })
      ?? foreground.last
  else { return nil }
  // The fallback is p_comm, the resolved executable's file name cut to 16
  // bytes. A file name can have control characters, which shouldn't reach a
  // terminal through the report.
  let name =
    invokedName(chosen.kp_proc.p_pid)
    ?? withUnsafeBytes(of: &chosen.kp_proc.p_comm) {
      String(cString: $0.bindMemory(to: CChar.self).baseAddress!)
    }
  let printable = name.unicodeScalars.filter { $0.value > 0x20 && $0.value < 0x7F }
  return String(printable.prefix(32).map(Character.init))
}

let rexApp = "com.superlogical.rex"

func entry() -> Entry {
  let app = frontApp()
  var program: String?
  if terminals.contains(app) {
    program = terminalProgram(among: app == rexApp ? Rex.focused : [])
    if app == rexApp { Rex.refresh() }
  }
  return Entry(t: Int(Date().timeIntervalSince1970 * 1000), app: app, program: program)
}

func handle(_ type: CGEventType, _ event: CGEvent) {
  switch type {
  case .tapDisabledByTimeout, .tapDisabledByUserInput:
    // Releases may have been missed while the tap was off
    held = [:]
    FileHandle.standardError.write(Data("chordlog: tap disabled (\(type.rawValue))\n".utf8))
    // Turn it back on after a timeout, but not when the user turned it off
    if type == .tapDisabledByTimeout, let tap { CGEvent.tapEnable(tap: tap, enable: true) }

  case .flagsChanged:
    // A Shift hold in a password field would show where the capitals are.
    // Releases aren't delivered during secure input either, so start over.
    if paused() {
      held = [:]
      return
    }
    // A hold is timed only when this event is that modifier's own press and
    // then its own release. A change noticed on another key's event means
    // something was missed (the release happened in a password field, say),
    // so the state is corrected and nothing is logged.
    let flags = event.flags.rawValue
    let changed = event.getIntegerValueField(.keyboardEventKeycode)
    for modifier in modifiers {
      let down = flags & modifier.flag != 0
      let own = modifier.keyCode == changed
      if down {
        if own || held[modifier.name] == nil {
          held[modifier.name] = (own ? event.timestamp : 0, 0)
        }
      } else if let hold = held.removeValue(forKey: modifier.name) {
        guard
          own, timedModifiers.contains(modifier.name), hold.since > 0,
          event.timestamp >= hold.since
        else { continue }
        var e = entry()
        e.hold = modifier.name
        e.ms = Int((event.timestamp - hold.since) / 1_000_000)
        e.keys = hold.keys
        log.write(e)
      }
    }

  case .keyDown:
    if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
    if paused() {
      held = [:]
      return
    }
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    // Focus can also move with the mouse, so keep the Rex panes fresh while
    // typing there.
    if frontApp() == rexApp {
      Rex.refresh(ifOlderThan: 1)
    }
    // A release can be missed, for example when the screen locks with
    // Control+Command+Q. A modifier left in held would turn everything typed
    // afterwards into logged chords, so make held agree with this event's
    // flags. The exception is a set fn bit, which proves nothing: arrows and
    // function keys always have it.
    let flags = event.flags.rawValue
    for modifier in modifiers {
      if flags & modifier.flag == 0 {
        held[modifier.name] = nil
      } else if modifier.name != "fn", held[modifier.name] == nil {
        held[modifier.name] = (0, 0)
      }
    }
    let names = modifiers.map(\.name).filter { held[$0] != nil }
    for name in names { held[name]?.keys += 1 }
    let logged =
      alwaysLogged.contains(code) || names.contains(where: { pinkyModifiers.contains($0) })
    let name = keyName(code, held: names)
    // A letter logged only as a hand is left out of the per-key totals. With
    // it, an hour with one left-letter entry and one "a" would give it away.
    count(code, byKey: !(logged && name.hasSuffix("-letter")))
    guard logged else { return }
    var e = entry()
    e.key = name
    e.mods = names
    log.write(e)

  default:
    break
  }
}

// The first run shows the Input Monitoring prompt. A tap created before
// access is granted is created without error and then never gets an event,
// so exit and let launchd start a new process until access is there.
if !CGPreflightListenEventAccess() {
  CGRequestListenEventAccess()
  FileHandle.standardError.write(
    Data("chordlog: no Input Monitoring access (System Settings > Privacy & Security)\n".utf8))
  exit(1)
}

let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
tap = CGEvent.tapCreate(
  tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
  eventsOfInterest: CGEventMask(mask),
  callback: { _, type, event, _ in
    handle(type, event)
    return Unmanaged.passUnretained(event)
  }, userInfo: nil)

guard let tap else {
  FileHandle.standardError.write(Data("chordlog: couldn't create the event tap\n".utf8))
  exit(1)
}

// launchd stops the agent with SIGTERM. Write the hour's totals first.
signal(SIGTERM, SIG_IGN)
let terminated = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
terminated.setEventHandler {
  flushCounts()
  exit(0)
}
terminated.resume()

// Modifier releases aren't delivered while the screen is locked or asleep.
// Forget what was held, so a stale hold isn't logged as hours long.
let forgetHeld: (Notification) -> Void = { _ in held = [:] }
for name in [
  NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
  NSWorkspace.sessionDidResignActiveNotification,
] {
  NSWorkspace.shared.notificationCenter.addObserver(
    forName: name, object: nil, queue: .main, using: forgetHeld)
}
DistributedNotificationCenter.default().addObserver(
  forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main,
  using: forgetHeld)

CFRunLoopAddSource(
  CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
// NSWorkspace only keeps frontmostApplication current while an AppKit run
// loop is running, so this can't be a plain CFRunLoopRun().
NSApplication.shared.setActivationPolicy(.prohibited)
NSApplication.shared.run()
