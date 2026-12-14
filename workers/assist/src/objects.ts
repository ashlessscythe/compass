import { DurableObject } from "cloudflare:workers";

import { checkWindows, peekWindows, type CheckResult, type Window, type WindowState } from "./limits.ts";
import { addCall, addLimited, addReport, addSpeech, emptyDay, type CallEvent, type DayStats } from "./stats.ts";

/**
 * One per person ("u:<hash>") or per IP ("ip:<addr>"): fixed-window
 * counters. A Durable Object is single-threaded, so counts are exact.
 */
export class Limiter extends DurableObject {
  async hit(windows: Window[], cost = 1): Promise<CheckResult> {
    const state = await this.load();
    const result = checkWindows(windows, state, Date.now(), cost);
    if (result.ok) await this.ctx.storage.put("windows", Object.fromEntries(state));
    return result;
  }

  async peek(windows: Window[]): Promise<{ remaining: number; resetAt: number }> {
    return peekWindows(windows, await this.load(), Date.now());
  }

  private async load(): Promise<Map<string, WindowState>> {
    const saved = (await this.ctx.storage.get<Record<string, WindowState>>("windows")) ?? {};
    return new Map(Object.entries(saved));
  }
}

function today(now = Date.now()): string {
  return new Date(now).toISOString().slice(0, 10);
}

/**
 * The single global object: the daily spend cap plus the day's counters.
 * Fine at this scale (one object handles far more than our call rate).
 */
export class Global extends DurableObject {
  /** Spends one call from today's global allowance. */
  async admit(limit: number): Promise<{ ok: boolean; retryAfterSeconds: number }> {
    const day = today();
    const used = (await this.ctx.storage.get<number>(`calls:${day}`)) ?? 0;
    if (used >= limit) {
      const d = new Date();
      const midnight = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1);
      await this.limited("global");
      return { ok: false, retryAfterSeconds: Math.ceil((midnight - Date.now()) / 1000) };
    }
    await this.ctx.storage.put(`calls:${day}`, used + 1);
    return { ok: true, retryAfterSeconds: 0 };
  }

  /** Spends [chars] from today's global speech allowance. */
  async admitSpeech(chars: number, limit: number): Promise<{ ok: boolean; retryAfterSeconds: number }> {
    const day = today();
    const used = (await this.ctx.storage.get<number>(`speech:${day}`)) ?? 0;
    if (used + chars > limit) {
      const d = new Date();
      const midnight = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1);
      await this.limited("speech-global");
      return { ok: false, retryAfterSeconds: Math.ceil((midnight - Date.now()) / 1000) };
    }
    await this.ctx.storage.put(`speech:${day}`, used + chars);
    return { ok: true, retryAfterSeconds: 0 };
  }

  async speech(event: { chars: number; cached: boolean; error: boolean; latencyMs: number; tier: string }): Promise<void> {
    await this.update(async (s) => addSpeech(s, event));
  }

  async call(event: CallEvent & { sub: string }): Promise<void> {
    await this.update(async (s, day) => {
      addCall(s, event);
      if (await this.firstToday(`people:${day}`, event.sub)) s.people += 1;
    });
  }

  async limited(window: string): Promise<void> {
    await this.update(async (s) => addLimited(s, window));
  }

  async session(): Promise<void> {
    await this.update(async (s) => {
      s.sessions += 1;
    });
  }

  async report(sub: string, counters: unknown): Promise<void> {
    await this.update(async (s, day) => {
      addReport(s, counters);
      if (await this.firstToday(`reporters:${day}`, sub)) s.app.reporters += 1;
    });
  }

  async days(count: number): Promise<DayStats[]> {
    const out: DayStats[] = [];
    const now = Date.now();
    for (let i = count - 1; i >= 0; i--) {
      const day = today(now - i * 86_400_000);
      out.push((await this.ctx.storage.get<DayStats>(`stats:${day}`)) ?? emptyDay(day));
    }
    return out;
  }

  private async update(change: (s: DayStats, day: string) => Promise<void>): Promise<void> {
    const day = today();
    const key = `stats:${day}`;
    const s = (await this.ctx.storage.get<DayStats>(key)) ?? emptyDay(day);
    await change(s, day);
    await this.ctx.storage.put(key, s);
  }

  /** Counts distinct hashed ids per day without keeping them past a week. */
  private async firstToday(prefix: string, sub: string): Promise<boolean> {
    const key = `${prefix}:${sub}`;
    if (await this.ctx.storage.get(key)) return false;
    await this.ctx.storage.put(key, 1);
    await this.scheduleCleanup();
    return true;
  }

  private async scheduleCleanup(): Promise<void> {
    if ((await this.ctx.storage.getAlarm()) === null) {
      await this.ctx.storage.setAlarm(Date.now() + 86_400_000);
    }
  }

  /** Drops per-person markers older than two days; daily totals stay. */
  async alarm(): Promise<void> {
    const keep = new Set([today(), today(Date.now() - 86_400_000)]);
    for (const prefix of ["people:", "reporters:"]) {
      const rows = await this.ctx.storage.list({ prefix, limit: 5000 });
      const stale = [...rows.keys()].filter((k) => !keep.has(k.split(":")[1]));
      for (let i = 0; i < stale.length; i += 128) {
        await this.ctx.storage.delete(stale.slice(i, i + 128));
      }
    }
    await this.ctx.storage.setAlarm(Date.now() + 86_400_000);
  }
}
