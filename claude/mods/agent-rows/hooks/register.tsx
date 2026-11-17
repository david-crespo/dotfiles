import type { AgentInfo, EngineInterface as Engine, On } from 'claude-code'

// Two-line rows in the subagent list under the prompt:
//
//   Explore · find auth middleware · 1m42s · sonnet 5.5 · $0.04
//   Reading middleware/auth.ts · model call 2m10s ago
//
// The second line shows the agent's progress summary (`label`), which a model
// rewrites about every 30 seconds as a 3-5 word description of the agent's
// latest action. Once STALL_MS has passed since the agent's last model call,
// the line also shows how long it's been. The note is in the warning color
// when no tool is running, since the agent may be stuck. It includes the tool
// name when one is running. A long model response also delays the next call.
//
// Code Mode turns off when a mod hooks tool.call. This mod checks the agent's
// transcript for a running tool instead. The transcript has no tool start
// times, so the time shown is since the last model call.
//
// The engine dims unselected rows and bolds the selected one. It doesn't tell
// the mod which row is selected.

const STALL_MS = 60 * 1000

function duration(ms: number) {
  const s = Math.floor(ms / 1000)
  if (s < 60) return `${s}s`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m${String(s % 60).padStart(2, '0')}s`
  return `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}m`
}

// claude-sonnet-5-5(-...) → sonnet 5.5; other IDs as is
function shortModel(model: string) {
  const match = /^claude-([a-z]+)-(\d+)-(\d+)/.exec(model)
  return match ? `${match[1]} ${match[2]}.${match[3]}` : model
}

// In Code Mode, tools run inside a REPL call that returns at once with
// `asyncDispatched` and keeps running in the background
function dispatchedCode(result: unknown) {
  if (typeof result !== 'object' || result === null) return undefined
  const { asyncDispatched, code } = result as { asyncDispatched?: unknown; code?: unknown }
  return asyncDispatched === true && typeof code === 'string' ? code : undefined
}

// The running tool's name, if any: a tool call with no result yet in the
// agent's latest message, or code still running from its latest tool result
async function runningTool($: Engine, agentId: string) {
  const rows = await $.session.messages({ agentId, last: 1 })
  if ('deny' in rows) return undefined
  const last = rows.at(-1)
  if (last?.role === 'assistant') return last.toolUses.find((use) => use.text === undefined)?.tool
  const code = last?.toolResults?.map((r) => dispatchedCode(r.result)).find(Boolean)
  if (code === undefined) return undefined
  const tools = new Set(Array.from(code.matchAll(/\btools\.(\w+)\(/g), (match) => match[1]))
  return tools.size > 0 ? [...tools].join(', ') : 'code'
}

async function stallNote($: Engine, agent: AgentInfo, now: number) {
  if (agent.status !== 'running' || agent.lastRequest === undefined) return undefined
  const since = now - agent.lastRequest.at
  if (since < STALL_MS) return undefined
  const tool = await runningTool($, agent.id)
  const text = `model call ${duration(since)} ago`
  return tool ? { text: `${tool} running, ${text}`, isStuck: false } : { text, isStuck: true }
}

export function register(on: On) {
  // A row is redrawn only when one of its props changes. Redraw every 5
  // seconds to keep elapsed times current.
  on('session.start', async ($, e, next) => {
    $.clock.every(5 * 1000, () => $.ui.invalidate('ui.render'))
    return next(e)
  })

  on('ui.render', { component: 'AgentRow' }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const agent = e.props
    const now = await $.clock.now()
    const first = [
      agent.type,
      agent.description,
      agent.status === 'running' ? duration(now - agent.startTime) : agent.status,
      agent.model && shortModel(agent.model),
      agent.cost && `$${agent.cost.usd.toFixed(2)}`,
    ]
    // label falls back to description before the first summary
    const summary = agent.label !== agent.description ? agent.label : undefined
    const note = await stallNote($, agent, now)
    return (
      <Box flexDirection="column">
        <Text color="text-primary">{first.filter(Boolean).join(' · ')}</Text>
        {(summary || note) && (
          <Text color="text-secondary">
            {summary}
            {summary && note && ' · '}
            {note && <Text color={note.isStuck ? 'text-warning' : 'text-secondary'}>{note.text}</Text>}
          </Text>
        )}
      </Box>
    )
  })
}
