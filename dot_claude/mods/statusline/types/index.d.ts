import type { Facts } from '../hooks/format'

// What the status line is drawn from; null before the first refresh.
export type StatusFacts = Facts | null

declare module 'claude-code' {
  interface PluginState {
    statusline: { facts: StatusFacts }
  }
}
