import { expect, mock, test } from 'claude-code/testing'
import type { AgentInfo, AgentStatus } from 'claude-code'

const agent = (status: AgentStatus) => ({ id: 'a1', hasRow: true, status }) as AgentInfo

for (const [status, redrawCount] of [['running', 3], ['waiting', 3], ['idle', 0], ['completed', 0]] as const) {
  test(`agent rows redraw ${redrawCount} times in 3 seconds while the agent is ${status}`, async ($, on) => {
    const clock = mock.clock(on)
    let count = 0
    on('session.start', ($, e) => ({ cwd: e.cwd }))
    on('agent.list', () => ({ value: [agent(status)] }))
    on('ui.invalidate', () => {
      count++
      return { value: undefined }
    })
    await $.session.start({ cwd: '/tmp', surface: 'terminal', isInteractive: true })

    await clock.advance(3000)

    expect(count).toBe(redrawCount)
  })
}
