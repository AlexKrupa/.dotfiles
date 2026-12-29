import { expect, mock, test } from 'claude-code/testing'
import type { AgentInfo, AgentStatus, On } from 'claude-code'

import type { Facts } from '../types'

const START_MS = Date.parse('2026-11-28T12:00:00Z')

const agent = (status: AgentStatus, elapsedSeconds = 0) =>
  ({ id: 'a1', hasRow: true, status, startTime: START_MS - elapsedSeconds * 1000 }) as AgentInfo

const factsWithCacheLeft = (seconds: number): Facts => ({
  cwd: '/tmp',
  sessionId: 'abc-123',
  contextWindow: 200_000,
  cacheStampMs: START_MS - (300 - seconds) * 1000,
  cacheTtlSeconds: 300,
})

function fakeSession(on: On, agents: AgentInfo[], facts: Facts | null) {
  const session = { clock: mock.clock(on, { now: START_MS }), redrawCount: 0 }
  on('session.start', ($, e) => ({ cwd: e.cwd }))
  on('agent.list', () => ({ value: agents }))
  on('state.get', () => ({ value: { value: facts, version: 1 } }))
  on('ui.invalidate', () => {
    session.redrawCount++
    return { value: undefined }
  })
  return session
}

const start = { cwd: '/tmp', surface: 'terminal', isInteractive: true } as const

for (const status of ['running', 'waiting'] as const) {
  test(`redraws every second in the first minute of an agent that is ${status}`, async ($, on) => {
    const session = fakeSession(on, [agent(status)], null)
    await $.session.start(start)

    await session.clock.advance(3000)

    expect(session.redrawCount).toBe(3)
  })
}

for (const status of ['idle', 'completed'] as const) {
  test(`does not redraw for an agent that is ${status}`, async ($, on) => {
    const session = fakeSession(on, [agent(status)], null)
    await $.session.start(start)

    await session.clock.advance(3000)

    expect(session.redrawCount).toBe(0)
  })
}

test('redraws once a minute after the first minute of an agent', async ($, on) => {
  const session = fakeSession(on, [agent('running', 90)], null)
  await $.session.start(start)
  await session.clock.advance(1000)
  session.redrawCount = 0

  await session.clock.advance(60_000)

  expect(session.redrawCount).toBe(1)
})

test('redraws every second in the last minute of the cache, and once when it expires', async ($, on) => {
  const session = fakeSession(on, [], factsWithCacheLeft(5))
  await $.session.start(start)

  await session.clock.advance(10_000)

  expect(session.redrawCount).toBe(5)
})

test('redraws once a minute before the last minute of the cache', async ($, on) => {
  const session = fakeSession(on, [], factsWithCacheLeft(200))
  await $.session.start(start)
  await session.clock.advance(1000)
  session.redrawCount = 0

  await session.clock.advance(60_000)

  expect(session.redrawCount).toBe(1)
})

test('redraws once per second when an agent runs in the last minute of the cache', async ($, on) => {
  const session = fakeSession(on, [agent('running')], factsWithCacheLeft(30))
  await $.session.start(start)

  await session.clock.advance(3000)

  expect(session.redrawCount).toBe(3)
})
