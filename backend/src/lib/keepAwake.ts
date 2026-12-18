import { config } from '../config.js'
import { logger } from './logger.js'

export const KEEP_AWAKE_USER_AGENT = 'samayam-keep-awake'

let timer: NodeJS.Timeout | undefined

/**
 * Render's free plan puts a service to sleep after ~15 minutes without inbound traffic.
 * Calling our own public URL every few minutes counts as inbound traffic, so the server never sleeps.
 * Render sets RENDER_EXTERNAL_URL automatically; KEEP_AWAKE_URL overrides it. No URL → does nothing.
 */
export function startKeepAwake() {
  const base = config.KEEP_AWAKE_URL || config.RENDER_EXTERNAL_URL
  if (!base || config.KEEP_AWAKE_MINUTES <= 0) return
  const url = `${base.replace(/\/+$/, '')}/healthz`
  const ping = async () => {
    try {
      const res = await fetch(url, { headers: { 'user-agent': KEEP_AWAKE_USER_AGENT }, signal: AbortSignal.timeout(30_000) })
      if (!res.ok) logger.warn({ url, status: res.status }, 'Keep-awake ping failed')
    } catch (err) {
      logger.warn({ url, err: (err as Error).message }, 'Keep-awake ping failed')
    }
  }
  timer = setInterval(() => void ping(), config.KEEP_AWAKE_MINUTES * 60_000)
  timer.unref()
  logger.info({ url, everyMinutes: config.KEEP_AWAKE_MINUTES }, 'Keep-awake ping started')
}

export function stopKeepAwake() {
  if (timer) clearInterval(timer)
  timer = undefined
}
