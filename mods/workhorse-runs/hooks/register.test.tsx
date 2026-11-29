// ABOUTME: Tests the workhorse-runs mod against a run log and process table held in memory.
// ABOUTME: Covers which runs show in the footer badge and which earn a toast when their mirror.sh is gone.
import type { On } from 'claude-code'
import { expect, mock, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'
import { BADGE_GREEN, describe } from './register'

const HOME = '/home/alice'
const LOG = `${HOME}/.local/state/workhorse/runs.jsonl`
// The badge's text in any state: copying (wh ⇄ gamma) or the job running (wh ⠋ gamma).
const BADGE = /^wh \S [a-z, ]+$/
// The braille spinner's frames, in order, while the job runs.
const FRAMES = ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏']
// The spinner frame between wh and the hosts, with the space after it.
const SPINNING_MARK = /(?<=^wh )[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏] /
const SPINNING = /^wh [⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏] gamma$/
const FOOTER = { plugin: 'workhorses', surface: 'terminal', component: 'SessionMode', props: { modes: ['focus'] } } as const

const PANE = {
  plugin: 'workhorses',
  surface: 'terminal',
  component: 'Pane',
  requestId: 'workhorses',
  props: { title: 'workhorses', isFocused: false, bodyColumns: 76, placement: 'inline', scroll: { offset: 0, bodyRows: 20 }, view: {} },
} as const

const BAND_PROPS = {
  hasSurvey: false,
  isCollapsed: false,
  isWorking: false,
  maxRows: 10,
  bodyColumns: 100,
  scroll: { offset: 0, bodyRows: 9 },
  view: {},
}

// The run rows the band above the prompt draws now, top to bottom, each as "host · time · repo · command".
// The band opens with the green bold label, as a row of the claude-bloodhounds band does, and every row
// has a Stop button with no hotkey: a digit typed into an empty composer must never stop a run.
async function bandNow($: Parameters<TestBody>[0], props: Partial<typeof BAND_PROPS> = {}): Promise<string[]> {
  const ui = await $.ui.mount({
    plugin: 'workhorses',
    surface: 'terminal',
    component: 'AbovePrompt',
    props: { ...BAND_PROPS, ...props },
  })
  // A row's parts after its label and rule, without its Stop button, as the one-column gap sets them apart.
  const rows = rowsOf(await ui.drawn()).map(row => row.slice(1).filter(part => !holdsButton(part)).map(part => shown(part)).join(' '))
  const label = await ui.find({ type: 'Text', text: '↗ workhorses' })
  const stops = await ui.findAll({ type: 'Button' })
  await ui.unmount()
  if (rows.length > 0) expect(label?.props).toMatchObject({ color: BADGE_GREEN, weight: 'bold' })
  expect(stops.map(stop => [stop.props.label, stop.props.hotkey])).toEqual(rows.map(() => ['Stop', undefined]))
  return rows
}

type Drawn = { type: string; key?: string; props?: Record<string, unknown>; children?: unknown[] }

// What an element of a drawn tree shows: its strings, its children's, in order.
function shown(node: unknown): string {
  if (typeof node === 'string') return node
  const element = node as Drawn
  return (element.children ?? []).map(shown).join('')
}

function holdsButton(node: unknown): boolean {
  if (typeof node !== 'object' || node === null) return false
  const element = node as Drawn
  return element.type === 'Button' || (element.children ?? []).some(holdsButton)
}

// The parts of each band row (a Box keyed row:<id>), in order.
function rowsOf(node: unknown): Drawn[][] {
  if (typeof node !== 'object' || node === null) return []
  const element = node as Drawn
  const key = element.key ?? (element.props?.key as string | undefined)
  if (element.type === 'Box' && key?.startsWith('row:')) return [(element.children ?? []) as Drawn[]]
  return (element.children ?? []).flatMap(rowsOf)
}

// The badge's text as the footer draws it now, or undefined when it shows none.
async function badgeNow($: Parameters<TestBody>[0]): Promise<string | undefined> {
  const ui = await $.ui.mount(FOOTER)
  const text = (await ui.find({ type: 'Text', text: BADGE }))?.text
  await ui.unmount()
  return text
}

function start(id: string, pid: number, at: number, dir = '/repo/demo', host = 'gamma', command = 'sleep 300'): string {
  return JSON.stringify({ event: 'start', id, at, host, dir, sub: '', command, pid })
}

// A finished run: its start, its copy and its end, seconds after it started.
function past(id: string, at: number, seconds: number, exit = 0, reason?: string, dir = '/repo/demo', host = 'gamma', command = 'sleep 300'): string {
  return [start(id, 1, at, dir, host, command), synced(id, at + 1), end(id, at + seconds, exit, reason)].join('\n')
}

// The band's 12-cell bar: a run with no typical time yet shows a 3-cell block that walks across the track and
// back, one cell a second, standing at cell `at`; a run with one shows how much of it has gone, in eighths of a cell.
const walking = (at: number) => `${'░'.repeat(at)}███${'░'.repeat(9 - at)}`
const FULL = '█'.repeat(12)

function synced(id: string, at: number): string {
  return JSON.stringify({ event: 'synced', id, at })
}

function end(id: string, at: number, exit: number, reason?: string): string {
  return JSON.stringify({ event: 'end', id, at, exit, ...(reason === undefined ? {} : { reason }) })
}

// The log and the live pids are this world's whole state; the test changes them between polls.
function world(on: On, stored: Readonly<Record<string, unknown>> = {}) {
  const state = {
    log: '',
    live: new Set<number>(),
    // The command ps shows for a live pid, when it is not a mirror.sh run.
    commands: new Map<number, string>(),
    toasts: [] as string[],
    status: undefined as string | undefined,
    whCalls: [] as string[][],
    logs: [] as string[],
    stored: [] as [string, unknown][],
  }
  mock.env(on, { HOME })
  // The mod's store, kept across sessions; stored lists what the mod wrote, key and value, in order.
  const store = new Map<string, unknown>(Object.entries(stored))
  on('store.get', (_, e) => ({ value: store.get(e.key) }))
  on('store.set', (_, e) => {
    store.set(e.key, e.value)
    state.stored.push([e.key, e.value])
    return { value: undefined }
  })
  on('store.delete', (_, e) => {
    store.delete(e.key)
    return { value: undefined }
  })
  on('store.keys', () => ({ value: [...store.keys()] }))
  on('fs.exists', (_, e) => ({ value: e.path === LOG }))
  on('fs.stat', () => ({
    value: { kind: 'file' as const, size: new TextEncoder().encode(state.log).length, mtimeMs: 0, isLink: false },
  }))
  on('fs.read', (_, e) => {
    // The engine reads at most 4 MiB a call.
    if ((e.length ?? 0) > 4194304) throw new Error(`fs.read: takes length, a whole number of bytes from 0 to 4194304 (got ${e.length})`)
    const bytes = new TextEncoder().encode(state.log)
    const from = e.offset ?? 0
    return { value: new TextDecoder().decode(bytes.slice(from, from + (e.length ?? bytes.length))) }
  })
  on('process.run', (_, e) => {
    if (e.argv[0]?.endsWith('/bin/wh')) {
      state.whCalls.push(e.argv.slice(1))
      const stopped = state.live.delete(Number(e.argv[2]))
      return {
        value: {
          stdout: stopped ? `wh stop: stopped run ${e.argv[2]} on gamma: sleep 300\n` : '',
          stderr: stopped ? '' : `wh stop: no wh run going has the number ${e.argv[2]}; wh ps lists the runs going\n`,
          exitCode: stopped ? 0 : 1,
          isStdoutTruncated: false,
          isStderrTruncated: false,
        },
      }
    }
    const asked = (e.argv[e.argv.length - 1] ?? '').split(',').map(Number)
    const stdout = asked
      .filter(pid => state.live.has(pid))
      .map(pid => `${pid} ${state.commands.get(pid) ?? '/bin/bash mirror.sh run gamma'}\n`)
      .join('')
    return {
      value: { stdout, stderr: '', exitCode: stdout === '' ? 1 : 0, isStdoutTruncated: false, isStderrTruncated: false },
    }
  })
  on('ui.toast', (_, e) => {
    state.toasts.push(e.text)
    return { value: undefined }
  })
  on('ui.log', (_, e) => {
    state.logs.push(e.text)
    return { value: undefined }
  })
  on('ui.status', (_, e) => {
    state.status = e.text
    return { value: undefined }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  // Stands for the engine's own drawing of the footer modes.
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>focus</Text>
  })
  return state
}

test('a run whose mirror.sh was already gone when the session started is dropped without a toast', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = `${start('old', 4242, 900)}\n`

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(20_000)

  expect(state.toasts).toEqual([])
  expect(await badgeNow($)).toBe(undefined)
})

test('a run seen going whose mirror.sh then dies gets one toast and leaves the badge', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = `${start('live', 4243, 990)}\n`
  state.live.add(4243)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  expect(await badgeNow($)).toBe('wh ⇄ gamma')
  expect(await bandNow($)).toEqual([`gamma 0:10 ${walking(8)} copying · demo · sleep 300`])
  // The engine draws every mod's status line as a warning, so a run never pins one.
  expect(state.status).toBe(undefined)

  state.live.delete(4243)
  await clock.advance(20_000)
  await clock.advance(20_000)

  expect(state.toasts).toEqual(['wh gamma: sleep 300 (demo) stopped without reporting how it ended'])
  expect(await badgeNow($)).toBe(undefined)
  expect(await bandNow($)).toEqual([])
})

test('a line of the log cut short is left out, says so once, and the runs after it still show', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = `${start('first', 4250, 990).slice(0, 30)}${start('joined', 4252, 990)}\n${start('live', 4251, 990)}\n`
  state.live.add(4251)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  expect(await badgeNow($)).toBe('wh ⇄ gamma')

  state.log += `${synced('live', 995)}\n`
  await clock.advance(5_000)
  expect(await badgeNow($)).toBe('wh ⠋ gamma')
  expect(state.logs.filter(line => line.includes('left out'))).toEqual([`workhorses: left out 1 line of ${LOG} that is not one whole JSON object`])
})

test("another folder's runs stay out of the badge and its BLOCKED end raises no toast", async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = `${start('theirs', 4244, 990, '/repo/other')}\n`
  state.live.add(4244)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  expect(await badgeNow($)).toBe(undefined)
  expect(await bandNow($)).toEqual([])

  state.log += `${end('theirs', 1000, 3, 'no workhorse is free:')}\n`
  await clock.advance(5_000)

  expect(state.toasts).toEqual([])
  expect(await badgeNow($)).toBe(undefined)
})

test('a run started in a worktree inside the session folder shows, and its BLOCKED end raises a toast', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.live.add(4245)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  state.log = `${start('mine', 4245, 998, '/repo/demo/.worktrees/fix')}\n`
  await clock.advance(2_000)
  expect(await badgeNow($)).toBe('wh ⇄ gamma')

  state.log += `${end('mine', 1003, 3, 'no workhorse is free:')}\n`
  await clock.advance(2_000)

  expect(state.toasts).toEqual(['wh gamma: sleep 300 (fix) ended after 5s, BLOCKED: no workhorse is free:'])
  expect(await badgeNow($)).toBe(undefined)

  // A run BLOCKED after its copy was made, with host text in the reason: an escape sequence, U+202E, which
  // shows the text after it reversed, and a zero-width space, an isolate (U+2066) and a byte order mark.
  state.live.add(4247)
  state.log += `${start('later', 4247, 1004, '/repo/demo')}\n${synced('later', 1005)}\n`
  await clock.advance(2_000)
  expect(await badgeNow($)).toMatch(SPINNING)
  state.log += `${end('later', 1007, 3, 'gamma:~/work/demo is in use by another run: lap\u001b[2J\u202e\u200b\u2066\ufeff lave')}\n`
  await clock.advance(2_000)

  expect(state.toasts.slice(1)).toEqual(['wh gamma: sleep 300 (demo) ended after 3s, BLOCKED: gamma:~/work/demo is in use by another run: lap[2J lave'])
  expect(await badgeNow($)).toBe(undefined)
})

test('a folder that only shares a name prefix with the session folder is not its own', async ($, on) => {
  mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = `${start('near', 4246, 990, '/repo/demo-two')}\n`
  state.live.add(4246)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  expect(await badgeNow($)).toBe(undefined)
})

test('a leading gtimeout or timeout and its options stay out of the run description', () => {
  const run = (command: string) =>
    describe({ host: 'gamma', dir: '/repo/demo', command })
  expect(run('gtimeout 1800 bash tests/run.sh isolation')).toBe('gamma: bash tests/run.sh isolation (demo)')
  expect(run('gtimeout 30m pnpm test')).toBe('gamma: pnpm test (demo)')
  expect(run('timeout -k 10 1.5h cargo test')).toBe('gamma: cargo test (demo)')
  expect(run('gtimeout --signal=INT --preserve-status 20m make')).toBe('gamma: make (demo)')
  expect(run('pnpm test --timeout 30')).toBe('gamma: pnpm test --timeout 30 (demo)')
  expect(run('gtimeout')).toBe('gamma: gtimeout (demo)')
  // A script passed to sh -c spans lines; it reads as one.
  expect(run('sh -c cd probe && {\n  find . -print\n} >/tmp/out')).toBe('gamma: sh -c cd probe && { find . -print } >/tmp/out (demo)')
})

test('while a run from this folder is going, a green wh badge sits before the footer modes', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  let ui = await $.ui.mount(FOOTER)
  expect(await ui.find({ type: 'Text', text: BADGE })).toBeUndefined()
  await ui.unmount()

  state.log = `${start('live', 4247, 999)}\n${synced('live', 1000)}\n`
  state.live.add(4247)
  await clock.advance(2_000)
  ui = await $.ui.mount(FOOTER)
  const badge = await ui.find({ type: 'Text', text: BADGE })
  expect(badge?.text).toMatch(SPINNING)
  // The theme's own green, the one behind the session-name tag, so light and dark themes both carry it.
  expect(BADGE_GREEN).toBe('green_FOR_SUBAGENTS_ONLY')
  // Powerline half circles in the green round the badge's ends.
  expect((await ui.find({ type: 'Text', text: '\ue0b6' }))?.props).toMatchObject({ color: BADGE_GREEN })
  expect((await ui.find({ type: 'Text', text: '\ue0b4' }))?.props).toMatchObject({ color: BADGE_GREEN })
  expect(badge?.props).toMatchObject({ color: 'white', weight: 'bold', backgroundColor: BADGE_GREEN })
  expect(await ui.find({ type: 'Text', text: 'focus' })).toBeDefined()
  await ui.unmount()

  state.log += `${end('live', 1002, 0)}\n`
  await clock.advance(2_000)
  ui = await $.ui.mount(FOOTER)
  expect(await ui.find({ type: 'Text', text: BADGE })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: 'focus' })).toBeDefined()
  await ui.unmount()
})

test('while a run copies the repository to the workhorse, the badge shows swapping arrows; when the job starts a spinner takes its place', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = `${start('live', 4247, 999)}\n`
  state.live.add(4247)
  await clock.advance(1_000)
  let ui = await $.ui.mount(FOOTER)
  expect((await ui.find({ type: 'Text', text: /^wh [⇄⇆]/ }))?.text).toBe('wh ⇄ gamma')
  await ui.unmount()

  await clock.advance(63_000)
  ui = await $.ui.mount(FOOTER)
  expect((await ui.find({ type: 'Text', text: /^wh [⇄⇆]/ }))?.text).toBe('wh ⇄ gamma')
  await ui.unmount()

  state.log += `${synced('live', 1064)}\n`
  await clock.advance(2_000)
  ui = await $.ui.mount(FOOTER)
  const running = (await ui.find({ type: 'Text', text: BADGE }))?.text
  expect(running).toMatch(SPINNING)
  expect(running?.replace(SPINNING_MARK, '')).toBe('wh gamma')
  await ui.unmount()

  // A run that ends before its copy is ready (BLOCKED) takes the badge with it.
  state.log += `${start('blocked', 4248, 1066)}\n${end('live', 1066, 0)}\n`
  state.live.add(4248)
  await clock.advance(2_000)
  ui = await $.ui.mount(FOOTER)
  expect((await ui.find({ type: 'Text', text: /^wh [⇄⇆]/ }))?.text).toBe('wh ⇄ gamma')
  await ui.unmount()
  state.log += `${end('blocked', 1068, 3, 'no workhorse is free')}\n`
  await clock.advance(2_000)
  ui = await $.ui.mount(FOOTER)
  expect(await ui.find({ type: 'Text', text: BADGE })).toBeUndefined()
  await ui.unmount()
})

test('while the copy runs, the arrows between wh and the host swap every 500 ms', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  state.log = `${start('live', 4247, 999)}\n`
  state.live.add(4247)
  await clock.advance(1_000)

  const seen = []
  for (let step = 0; step < 4; step++) {
    seen.push(await badgeNow($))
    await clock.advance(500)
  }
  expect(seen).toEqual(['wh ⇄ gamma', 'wh ⇆ gamma', 'wh ⇄ gamma', 'wh ⇆ gamma'])
})

test('while the job runs, the spinner steps to its next frame every 100 ms and wraps around', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  state.log = `${start('live', 4247, 999)}\n${synced('live', 1000)}\n`
  state.live.add(4247)
  await clock.advance(1_000)

  const frame = async () => {
    const ui = await $.ui.mount(FOOTER)
    const text = (await ui.find({ type: 'Text', text: BADGE }))?.text ?? ''
    await ui.unmount()
    return text.charAt(3)
  }
  const first = FRAMES.indexOf(await frame())
  expect(first).toBeGreaterThanOrEqual(0)
  const seen = []
  for (let step = 1; step <= FRAMES.length; step++) {
    await clock.advance(100)
    seen.push(await frame())
  }
  expect(seen).toEqual([...FRAMES.slice(first + 1), ...FRAMES.slice(0, first + 1)])
})

test('the badge names the workhorse each run went to, every host once', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = [
    start('a', 4251, 999, '/repo/demo', 'gamma'),
    synced('a', 1000),
    start('b', 4252, 999, '/repo/demo', 'beta'),
    synced('b', 1000),
    start('c', 4253, 999, '/repo/demo', 'gamma'),
    synced('c', 1000),
  ].join('\n') + '\n'
  for (const pid of [4251, 4252, 4253]) state.live.add(pid)
  await clock.advance(1_000)
  const ui = await $.ui.mount(FOOTER)
  expect((await ui.find({ type: 'Text', text: BADGE }))?.text).toMatch(/^wh [⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏] beta, gamma$/)
  await ui.unmount()
})

test('the band above the prompt names each run of this folder on its own line, and yields to a survey', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = [start('a', 4261, 990, '/repo/demo', 'gamma'), synced('a', 995), start('b', 4262, 999, '/repo/demo', 'alpha')].join('\n') + '\n'
  for (const pid of [4261, 4262]) state.live.add(pid)
  await clock.advance(1_000)

  // Host and time are columns as wide as their widest, so every bar starts at one column.
  expect(await bandNow($)).toEqual([`gamma 0:11 ${walking(7)}         · demo · sleep 300`, `alpha 0:02 ${walking(2)} copying · demo · sleep 300`])
  expect(await bandNow($, { hasSurvey: true })).toEqual([])
})

test("a band row's time rounds to the nearest second", async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_500 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = `${start('a', 4261, 990, '/repo/demo', 'gamma')}\n${synced('a', 995)}\n`
  state.live.add(4261)
  await clock.advance(1_000)

  // 11.5 s reads 0:12.
  expect(await bandNow($)).toEqual([`gamma 0:12 ${walking(6)} · demo · sleep 300`])
})

test('the band row stays three runs tall, so the rows of other mods keep their room', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = [1, 2, 3, 4, 5].map(n => start(`r${n}`, 4270 + n, 990 + n)).join('\n') + '\n'
  for (const n of [1, 2, 3, 4, 5]) state.live.add(4270 + n)
  await clock.advance(1_000)

  expect(await bandNow($)).toEqual([
    `gamma 0:10 ${walking(8)} copying · demo · sleep 300`,
    `gamma 0:09 ${walking(9)} copying · demo · sleep 300`,
    `gamma 0:08 ${walking(8)} copying · demo · sleep 300`,
  ])
  const ui = await $.ui.mount({ plugin: 'workhorses', surface: 'terminal', component: 'AbovePrompt', props: BAND_PROPS })
  expect((await ui.find({ type: 'Text', text: /more/ }))?.text).toBe('and 2 more runs; wh ps lists them')
  await ui.unmount()
})

test("a run's Stop button runs wh stop for that run, and a stop that fails says why in a toast", async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = [start('a', 4261, 990), synced('a', 995), start('b', 4262, 999), synced('b', 999)].join('\n') + '\n'
  for (const pid of [4261, 4262]) state.live.add(pid)
  await clock.advance(1_000)

  const band = await $.ui.mount({ plugin: 'workhorses', surface: 'terminal', component: 'AbovePrompt', props: BAND_PROPS })
  await band.press({ key: 'stop:b' })
  expect(state.whCalls).toEqual([['stop', '4262']])
  expect(state.toasts).toEqual([])

  // The run ended between the drawing and the press.
  state.live.delete(4261)
  await band.press({ key: 'stop:a' })
  await band.unmount()
  expect(state.whCalls).toEqual([['stop', '4262'], ['stop', '4261']])
  expect(state.toasts).toEqual(['wh stop: no wh run going has the number 4261; wh ps lists the runs going'])
})

test('a run whose pid now belongs to another wh command, such as wh hosts, is dropped as gone', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = `${start('reused', 4270, 990)}\n`
  state.live.add(4270)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  expect(await badgeNow($)).toBe('wh ⇄ gamma')

  state.commands.set(4270, '/bin/bash /plugin/scripts/mirror.sh hosts --json')
  await clock.advance(20_000)
  await clock.advance(20_000)

  expect(state.toasts).toEqual(['wh gamma: sleep 300 (demo) stopped without reporting how it ended'])
  expect(await badgeNow($)).toBe(undefined)
})

test('a quick run whose stop the host did not confirm, or whose connection dropped, ends with a toast that says so', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  for (const pid of [4271, 4272, 4273, 4274]) state.live.add(pid)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = [start('a', 4271, 998), start('b', 4272, 998), start('c', 4273, 998), start('d', 4274, 998)].join('\n') + '\n'
  await clock.advance(1_000)
  state.log += [end('a', 1003, 143, 'stop-unconfirmed'), end('b', 1003, 255, 'lost'), end('c', 1003, 255, 'lost-stopped'), end('d', 1003, 143, 'stopped')].join('\n') + '\n'
  await clock.advance(1_000)

  expect(state.toasts).toEqual([
    'wh gamma: sleep 300 (demo) ended after 5s, stopped here, but the job may still be running on the host',
    'wh gamma: sleep 300 (demo) ended after 5s, connection lost, and the job may still be running on the host',
    'wh gamma: sleep 300 (demo) ended after 5s, connection lost, so wh stopped the job on the host',
  ])
})

test('a run whose command passed at least twice before on that host, from that folder, shows how far along its typical time it is', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  // Two passes of 100 s and 120 s, a typical time of 110 s, then over 4.5 MB of other lines, so the
  // history lies before the part of the log the first read takes for the runs going, further back than
  // one 4 MiB read reaches.
  state.log = [past('p1', 100, 100), past('p2', 300, 120), ...Array.from({ length: 100_000 }, (_, n) => end(`other${n}`, 500, 0))].join('\n') + '\n'
  expect(new TextEncoder().encode(state.log).length).toBeGreaterThan(4_500_000)
  state.log += `${start('now', 4280, 990)}\n${synced('now', 995)}\n`
  state.live.add(4280)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(1_000)
  // The tail starts on a whole line, so no line is left out.
  expect(state.logs.filter(line => line.includes('left out'))).toEqual([])
  // 11 s of 110: one cell and one eighth of the twelve.
  expect(await bandNow($)).toEqual([`gamma 0:11 █▏${'░'.repeat(10)} 10% · demo · sleep 300`])

  // Past its typical time the bar stays full, in the warning colour, and the figure goes on counting.
  await clock.advance(132_000)
  expect(await bandNow($)).toEqual([`gamma 2:23 ${FULL} 130% · demo · sleep 300`])
  const ui = await $.ui.mount({ plugin: 'workhorses', surface: 'terminal', component: 'AbovePrompt', props: BAND_PROPS })
  expect((await ui.find({ type: 'Text', text: FULL }))?.props.color).toBe('warning')
  await ui.unmount()
})

test("a pass on another host, of another command, from another folder or subfolder, a failure, a stop or a BLOCKED end is not a run's typical time", async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log =
    [
      past('once', 100, 50),
      past('beta1', 200, 10, 0, undefined, '/repo/demo', 'beta'),
      past('beta2', 220, 10, 0, undefined, '/repo/demo', 'beta'),
      past('make1', 240, 10, 0, undefined, '/repo/demo', 'gamma', 'make'),
      past('make2', 260, 10, 0, undefined, '/repo/demo', 'gamma', 'make'),
      past('other1', 280, 10, 0, undefined, '/repo/other'),
      past('other2', 300, 10, 0, undefined, '/repo/other'),
      past('failed', 320, 10, 1),
      past('stopped', 340, 10, 143, 'stopped'),
      past('blocked', 360, 10, 3, 'no workhorse is free:'),
      // The same command in another folder of the repository.
      ...['sub1', 'sub2'].flatMap((id, n) => [
        JSON.stringify({ event: 'start', id, at: 380 + n * 20, host: 'gamma', dir: '/repo/demo', sub: 'web', command: 'sleep 300', pid: 1 }),
        end(id, 390 + n * 20, 0),
      ]),
    ].join('\n') + '\n'
  state.log += `${start('now', 4281, 990)}\n${synced('now', 995)}\n`
  state.live.add(4281)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(1_000)

  expect(await bandNow($)).toEqual([`gamma 0:11 ${walking(7)} · demo · sleep 300`])
})

test('a run that passes while the session is open counts toward the next run of its command', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })

  state.log = `${past('a', 900, 20)}\n${past('b', 950, 40)}\n${start('c', 4282, 986)}\n${synced('c', 990)}\n`
  state.live.add(4282)
  await clock.advance(1_000)

  // 15 s of a typical 30 s: six cells of the twelve.
  expect(await bandNow($)).toEqual([`gamma 0:15 ${'█'.repeat(6)}${'░'.repeat(6)} 50% · demo · sleep 300`])
})

test('host and time are padded to their widest, so the bars of runs on hosts with names of any length line up', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = [
    past('p1', 100, 100),
    past('p2', 300, 120),
    start('a', 4283, 990),
    synced('a', 995),
    start('b', 4284, 276, '/repo/demo', 'comfy-serbia'),
    synced('b', 280),
  ].join('\n') + '\n'
  for (const pid of [4283, 4284]) state.live.add(pid)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(1_000)

  expect(await bandNow($)).toEqual([
    `gamma${' '.repeat(9)}0:11 █▏${'░'.repeat(10)} 10% · demo · sleep 300`,
    `comfy-serbia 12:05 ${walking(5)}     · demo · sleep 300`,
  ])
})

test('the band can be hidden and shown again, and stays as it was left in every later session; the badge stays', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on, { band: 'hidden' })
  state.log = `${start('a', 4285, 990)}\n${synced('a', 995)}\n`
  state.live.add(4285)

  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(1_000)
  expect(await bandNow($)).toEqual([])
  expect(await badgeNow($)).toMatch(SPINNING)
})

test('the pane hides the band and shows it again, and remembers the choice for every later session', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  state.log = `${start('a', 4286, 990)}\n${synced('a', 995)}\n`
  state.live.add(4286)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(1_000)
  expect(await bandNow($)).toEqual([`gamma 0:11 ${walking(7)} · demo · sleep 300`])

  const pane = await $.ui.mount(PANE)
  expect((await pane.find({ key: 'band' }))?.props.label).toBe('Hide band')
  await pane.press({ key: 'band' })
  expect((await pane.find({ key: 'band' }))?.props.label).toBe('Show band')
  expect(await bandNow($)).toEqual([])
  expect(await badgeNow($)).toMatch(SPINNING)

  await pane.press({ key: 'band' })
  await pane.unmount()
  expect(await bandNow($)).toEqual([`gamma 0:11 ${walking(7)} · demo · sleep 300`])
  expect(state.stored).toEqual([['band', 'hidden'], ['band', 'shown']])
})

test('a pass whose end line lies across the start of the 256 KB tail still counts', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  const size = (text: string) => new TextEncoder().encode(text).length
  const head = past('p1', 100, 100) + '\n' + start('p2', 1, 300) + '\n' + synced('p2', 301) + '\n'
  const straddler = end('p2', 420, 0) + '\n'
  const last = start('now', 4290, 990) + '\n' + synced('now', 995) + '\n'
  let filler = ''
  while (size(filler) + size(last) < 262144 - 200) filler += end('other', 500, 0) + '\n'
  const want = 262144 - (size(straddler) - 20) - size(filler) - size(last)
  filler += end('o'.repeat(want - size(end('', 500, 0) + '\n')), 500, 0) + '\n'
  state.log = head + straddler + filler + last
  // The tail's first byte is the 21st of p2's end line.
  expect(size(state.log) - 262144).toBe(size(head) + 20)
  state.live.add(4290)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(1_000)
  expect(await bandNow($)).toEqual([`gamma 0:11 █▏${'░'.repeat(10)} 10% · demo · sleep 300`])
  expect(state.logs.filter(line => line.includes('left out'))).toEqual([])
})

test('a line longer than a read across the start of the tail is left out, and the runs going still show', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  const state = world(on)
  // A 3.95 MB line, as a corrupted log might hold, whose end lies inside the last 256 KB.
  const huge = end('x'.repeat(3_950_000), 500, 0) + '\n'
  let filler = ''
  while (new TextEncoder().encode(filler).length < 250_000) filler += end('other', 500, 0) + '\n'
  state.log = huge + filler + start('now', 4291, 990) + '\n' + synced('now', 995) + '\n'
  state.live.add(4291)
  await $.session.start({ cwd: '/repo/demo', surface: 'terminal', isInteractive: true })
  await clock.advance(1_000)
  expect(await bandNow($)).toEqual([`gamma 0:11 ${walking(7)} · demo · sleep 300`])
  expect(state.logs.filter(line => line.includes('left out'))).toEqual([`workhorses: left out 1 line of ${LOG} that is not one whole JSON object`])
})
