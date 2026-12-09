import type { RenderPropsOf } from 'claude-code'
import { expect, mock, test, type Engine } from 'claude-code/testing'

type Row = RenderPropsOf['AgentRow']

const START = Date.UTC(2026, 10, 17, 12, 0)
const SECOND = 1000

const AGENT: Row = {
  id: 'a1',
  description: 'find auth middleware',
  type: 'Explore',
  status: 'running',
  kind: 'local_agent',
  taskStatus: 'running',
  label: 'find auth middleware',
  startTime: START,
  cwd: '/repo',
  model: 'claude-sonnet-5-5',
  tokenCount: 0,
  tokenSamples: [],
  cost: { usd: 0.0412 },
  hasRow: true,
  rowIds: ['a1'],
  isHidden: false,
}

// The row's two lines as drawn, and the text drawn in the warning color.
// The outer Text of each line comes first in document order.
async function rowOf($: Engine, props: Partial<Row>) {
  const ui = await $.ui.mount({
    plugin: 'agent-rows',
    surface: 'terminal',
    component: 'AgentRow',
    requestId: 'a1',
    props: { ...AGENT, ...props },
  })
  const texts = await ui.findAll({ type: 'Text' })
  await ui.unmount()
  const colored = (color: string) => texts.find((t) => t.props.color === color)?.text
  return {
    first: colored('text-primary'),
    second: colored('text-secondary'),
    warning: colored('text-warning'),
  }
}

const SUMMARY = { label: 'Reading middleware/auth.ts' }
const QUIET = { lastRequest: { at: START + 70 * SECOND, model: 'claude-sonnet-5-5' } }

test('one line before the first progress summary', async ($, on) => {
  mock.clock(on, { now: START + 102 * SECOND })
  expect(await rowOf($, {})).toEqual({
    first: 'Explore · find auth middleware · 1m42s · sonnet · $0.04',
    second: undefined,
    warning: undefined,
  })
})

test('a general-purpose agent has no type', async ($, on) => {
  mock.clock(on, { now: START + 5 * SECOND })
  const row = await rowOf($, { type: 'general-purpose' })
  expect(row.first).toBe('find auth middleware · 5s · sonnet · $0.04')
})

test('progress summary on the second line', async ($, on) => {
  mock.clock(on, { now: START + 5 * SECOND })
  const row = await rowOf($, { ...SUMMARY, lastRequest: { at: START, model: 'claude-sonnet-5-5' } })
  expect(row.first).toBe('Explore · find auth middleware · 5s · sonnet · $0.04')
  expect(row.second).toBe('Reading middleware/auth.ts')
})

test('a quiet agent with no tool running gets a warning', async ($, on) => {
  mock.clock(on, { now: START + 200 * SECOND })
  on('session.messages', () => ({
    value: [{ role: 'user', text: '', toolUses: [], toolResults: [] }],
  }))
  const row = await rowOf($, { ...SUMMARY, ...QUIET })
  expect(row.second).toBe('Reading middleware/auth.ts · model call 2m10s ago')
  expect(row.warning).toBe('model call 2m10s ago')
})

test('a quiet agent running a tool names the tool', async ($, on) => {
  mock.clock(on, { now: START + 200 * SECOND })
  on('session.messages', () => ({
    value: [
      {
        role: 'assistant',
        text: '',
        toolUses: [{ tool_use_id: 't1', tool: 'Bash', input: { command: 'cargo nextest run' } }],
      },
    ],
  }))
  const row = await rowOf($, { ...SUMMARY, ...QUIET })
  expect(row.second).toBe('Reading middleware/auth.ts · Bash running, model call 2m10s ago')
  expect(row.warning).toBeUndefined()
})

test('in Code Mode, names the tools that dispatched code calls', async ($, on) => {
  mock.clock(on, { now: START + 200 * SECOND })
  const code = 'const r = await tools.Bash({command: "cargo nextest run"});\nr'
  on('session.messages', () => ({
    value: [
      {
        role: 'user',
        text: '',
        toolUses: [],
        toolResults: [
          {
            tool_use_id: 't1',
            text: '(dispatched #12)',
            isError: false,
            result: { code, result: '(dispatched #12)', asyncDispatched: true },
          },
        ],
      },
    ],
  }))
  const row = await rowOf($, { ...SUMMARY, ...QUIET })
  expect(row.second).toBe('Reading middleware/auth.ts · Bash running, model call 2m10s ago')
})

test('a finished agent shows its status', async ($, on) => {
  mock.clock(on, { now: START + 200 * SECOND })
  const row = await rowOf($, { status: 'completed', taskStatus: 'completed' })
  expect(row.first).toBe('Explore · find auth middleware · completed · sonnet · $0.04')
})
