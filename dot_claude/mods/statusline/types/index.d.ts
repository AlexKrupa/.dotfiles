// This file must not import anything: Claude Code rejects a contract that does.

export type RateLimit = { percentUsed: number; resetsAt?: string }

// What the status line is drawn from.
export type Facts = {
  cwd: string
  home?: string
  git?: { branch: string; isDirty: boolean }
  title?: string
  sessionId: string
  model?: string
  effort?: string | number
  contextPercent?: number
  contextWindow: number
  fiveHour?: RateLimit
  sevenDay?: RateLimit
  cacheStampMs?: number
  cacheTtlSeconds?: number
  columns?: number
}

// Null before the first refresh.
export type StatusFacts = Facts | null

declare module 'claude-code' {
  interface PluginState {
    statusline: { facts: StatusFacts }
  }
}
