#!/usr/bin/env node

import { execFileSync } from "node:child_process"
import { readdirSync, readFileSync } from "node:fs"
import { homedir } from "node:os"
import { parseArgs } from "node:util"

// Summarize the chordlog event log: which chords, in which apps, and how
// long each modifier is held.
// Usage: report.ts [days, default 7] [--exclude app]...

/** The date of the log file an entry came from, as YYYY-MM-DD */
type Day = { day: string }
type Entry =
  & Day
  & (
    | { t: number; app: string; program?: string; key: string; mods: string[] }
    | { t: number; app: string; program?: string; hold: string; ms: number; keys: number }
    // Rows written before counts were kept per app have no app
    | { t: number; app?: string; counts: Record<string, number> }
  )

const args = parseArgs({
  allowPositionals: true,
  options: { exclude: { type: "string", multiple: true } },
})
const days = Number(args.positionals[0] ?? 7)
/** Apps to leave out, by the name shown in the report or by bundle ID */
const excluded = new Set(args.values.exclude)
const dir = `${homedir()}/.local/state/chordlog`

const files = readdirSync(dir)
  .filter((name) => name.endsWith(".jsonl"))
  .sort()
  .slice(-days)

const entries: Entry[] = files.flatMap((name) =>
  readFileSync(`${dir}/${name}`, "utf8").split("\n").flatMap((line) => {
    // A line cut short by a crash is skipped
    try {
      const entry = JSON.parse(line)
      return entry && typeof entry === "object"
        ? [{ ...entry, day: name.slice(0, 10) }]
        : []
    } catch {
      return []
    }
  })
)
if (entries.length === 0) {
  console.log(`No events in ${dir}`)
  process.exit(0)
}

/** Print rows as a table, with every column but the first right-aligned. */
function table(title: string, header: string[], rows: (string | number)[][]) {
  // The log could have been edited, so no control characters reach the terminal
  const cells = [header, ...rows].map((row) =>
    row.map((cell) => String(cell).replace(/[\x00-\x1f\x7f]/g, "?"))
  )
  const widths = header.map((_, i) => Math.max(...cells.map((row) => row[i].length)))
  console.log(`\n${title}`)
  for (const row of cells) {
    console.log(
      "  " +
        row.map((cell, i) => i === 0 ? cell.padEnd(widths[i]) : cell.padStart(widths[i]))
          .join("  "),
    )
  }
}

function tally<T>(items: T[], key: (item: T) => string): [string, T[]][] {
  const groups = new Map<string, T[]>()
  for (const item of items) {
    const k = key(item)
    if (!groups.has(k)) groups.set(k, [])
    groups.get(k)!.push(item)
  }
  return [...groups].sort((a, b) => b[1].length - a[1].length)
}

const perDay = (n: number) => (n / files.length).toFixed(0)
const seconds = (ms: number) => (ms / 1000).toFixed(1)
// The installed app's name for a bundle ID, from Spotlight: im.riot.app is
// Element. Falls back to the last part of the ID.
const appNames = new Map<string, string>()
function appName(e: { app: string; program?: string }) {
  if (!appNames.has(e.app)) {
    let name = e.app.split(".").at(-1)!
    // The ID comes from the log, so only a well-formed one goes in the query
    if (/^[\w.-]+$/.test(e.app)) {
      try {
        const query = `kMDItemCFBundleIdentifier == '${e.app}'`
        const path = execFileSync("mdfind", [query], { encoding: "utf8" }).split("\n")[0]
        if (path) name = path.split("/").at(-1)!.replace(/\.app$/, "")
      } catch {
        // No Spotlight, so keep the fallback
      }
    }
    appNames.set(e.app, name)
  }
  // A terminal running Helix is Rex/hx
  return [appNames.get(e.app), e.program].filter(Boolean).join("/")
}

// Older logs have a game under CrossOver as "unknown". chordlog skips it now.
const shown = (e: { app?: string }) =>
  !e.app ||
  e.app !== "unknown" && (!excluded.has(e.app) && !excluded.has(appName({ app: e.app })))
const keys = entries.filter((e) => "key" in e).filter(shown)
// With Karabiner, the physical left Control key and Caps Lock both send left
// Control while down. Tapped alone within Karabiner's one-second window, left
// Control sends F18 (the dictation toggle) and Caps Lock sends Escape. Both
// taps are logged as a left Control hold with no keys, and F18 is not logged.
// So a left Control hold with no keys, under a second long, and with no
// Escape within 300 ms is a dictation tap. It isn't a pinky press, so it is
// left out of the holds.
const escapes = keys.filter((e) => e.key === "escape").map((e) => e.t)
const isDictationTap = (e: { hold: string; ms: number; keys: number; t: number }) =>
  e.hold === "lctrl" && e.keys === 0 && e.ms < 1000 &&
  !escapes.some((t) => Math.abs(t - e.t) < 300)
const allHolds = entries.filter((e) => "hold" in e).filter(shown)
const holds = allHolds.filter((e) => !isDictationTap(e))

console.log(
  `${files.length} day(s): ${files[0].slice(0, 10)} to ${files.at(-1)!.slice(0, 10)}`,
)

table(
  "Chords",
  ["app", "chord", "total", "per day"],
  tally(keys, (e) => JSON.stringify([appName(e), [...e.mods, e.key].join("+")]))
    .slice(0, 30)
    .map(([chord, hits]) => [...JSON.parse(chord), hits.length, perDay(hits.length)]),
)

// A hold with no keys in it is a tap: Caps Lock tapped for Escape, or a
// modifier held for a click.
table(
  "Holds",
  [
    "modifier",
    "per day",
    "no keys",
    "keys/hold",
    "median s",
    "p95 s",
    "longest s",
    "min/day",
  ],
  tally(holds, (e) => e.hold).map(([modifier, hits]) => {
    const ms = hits.map((e) => e.ms).sort((a, b) => a - b)
    const used = hits.filter((e) => e.keys > 0)
    const total = ms.reduce((sum, n) => sum + n, 0)
    return [
      modifier,
      perDay(hits.length),
      perDay(hits.length - used.length),
      used.length
        ? (used.reduce((sum, e) => sum + e.keys, 0) / used.length).toFixed(1)
        : "-",
      seconds(ms[Math.floor(ms.length / 2)]),
      seconds(ms[Math.floor(ms.length * 0.95)]),
      seconds(ms.at(-1)!),
      (total / 60_000 / files.length).toFixed(1),
    ]
  }),
)

const dictationTaps = allHolds.length - holds.length
console.log(
  `  Left out: ${perDay(dictationTaps)} dictation taps per day (left Control alone)`,
)

// Hourly totals of the keys the left pinky types itself, whatever was held
const counts = new Map<string, number>()
const dayTotals = new Map<string, number>()
/** Hours with totals rows. The hour in progress has none yet. */
const countedHours = new Map<string, Set<number>>()
const hour = (t: number) => Math.floor(t / 3_600_000)
for (const e of entries) {
  if (!("counts" in e) || !shown(e)) continue
  if (!countedHours.has(e.day)) countedHours.set(e.day, new Set())
  countedHours.get(e.day)!.add(hour(e.t))
  for (const [key, n] of Object.entries(e.counts)) {
    counts.set(key, (counts.get(key) ?? 0) + n)
  }
  dayTotals.set(e.day, (dayTotals.get(e.day) ?? 0) + (e.counts.total ?? 0))
}

// One row per day, to follow a change in habits or key bindings. The rates
// are per 1,000 key presses, because the days differ in how much was typed.
// Only hours that have totals are used, so the hour in progress is left out.
const leftHandKeys = new Set(["left-letter", "1", "2", "3", "4", "5", "`"])
table(
  "By day (per 1,000 key presses)",
  [
    "day",
    "hours",
    "all keys",
    "lshift holds",
    "no keys",
    "hold s",
    "same hand",
    "rshift holds",
    "lctrl keys",
  ],
  files.map((name) => {
    const day = name.slice(0, 10)
    const all = dayTotals.get(day) ?? 0
    const rate = (n: number) => all ? (1000 * n / all).toFixed(1) : "-"
    const hours = countedHours.get(day) ?? new Set()
    const counted = (e: Entry) => e.day === day && hours.has(hour(e.t))
    const dayKeys = keys.filter(counted)
    const dayHolds = holds.filter(counted)
    const lshift = dayHolds.filter((e) => e.hold === "lshift")
    return [
      day,
      hours.size,
      all,
      rate(lshift.length),
      rate(lshift.filter((e) => e.keys === 0).length),
      rate(lshift.reduce((sum, e) => sum + e.ms, 0) / 1000),
      // Left Shift alone with a left-hand key, the stretch within one hand
      rate(
        dayKeys.filter((e) => e.mods.join() === "lshift" && leftHandKeys.has(e.key)).length,
      ),
      rate(dayHolds.filter((e) => e.hold === "rshift").length),
      rate(dayKeys.filter((e) => e.mods.includes("lctrl")).length),
    ]
  }),
)
const total = counts.get("total") ?? 0
table(
  "Pinky keys",
  ["key", "per day", "% of all keys"],
  [...counts]
    .sort((a, b) => b[1] - a[1])
    .map(([key, n]) => [key, perDay(n), (100 * n / total).toFixed(1)]),
)

table(
  "By app",
  ["app", "logged keys", "per day"],
  tally(keys, (e) => appName(e))
    .slice(0, 10)
    .map(([app, hits]) => [app, hits.length, perDay(hits.length)]),
)
