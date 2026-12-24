import { sql } from 'drizzle-orm'
import { db, type Tx } from '../db/client.js'
import { logger } from '../lib/logger.js'

/**
 * View / share / ad counters are buffered in memory and written in one batched UPSERT
 * every 30 seconds, so thousands of concurrent readers never hit Postgres row by row.
 */
const articleViews = new Map<string, number>()
const articleShares = new Map<string, number>()
const adImpressions = new Map<string, number>()
const adClicks = new Map<string, number>()

// Stories whose likes changed since the last batch. Each like is already saved in app.likes.
const likedStories = new Set<string>()

const bump = (m: Map<string, number>, k: string, by = 1) => m.set(k, (m.get(k) ?? 0) + by)

export function recordEvent(e: { type: 'view' | 'share' | 'ad_impression' | 'ad_click'; id: string }) {
  if (e.type === 'view') bump(articleViews, e.id)
  else if (e.type === 'share') bump(articleShares, e.id)
  else if (e.type === 'ad_impression') bump(adImpressions, e.id)
  else bump(adClicks, e.id)
}

function drain(m: Map<string, number>) {
  const entries = [...m.entries()]
  m.clear()
  return entries
}

export async function flushCounters() {
  const views = drain(articleViews)
  const shares = drain(articleShares)
  const imps = drain(adImpressions)
  const clicks = drain(adClicks)
  try {
    const articleRows = new Map<string, { v: number; s: number }>()
    for (const [id, v] of views) articleRows.set(id, { v, s: 0 })
    for (const [id, s] of shares) articleRows.set(id, { v: articleRows.get(id)?.v ?? 0, s })
    if (articleRows.size) {
      const json = JSON.stringify([...articleRows].map(([id, r]) => ({ id, v: r.v, s: r.s })))
      // Unknown ids are ignored via the JOIN so a bad client can't create junk rows.
      await db.execute(sql`
        INSERT INTO app.article_stats (article_id, views, shares)
        SELECT a.id, x.v, x.s FROM jsonb_to_recordset(${json}::jsonb) AS x(id uuid, v bigint, s bigint)
        JOIN app.articles a ON a.id = x.id
        ON CONFLICT (article_id) DO UPDATE
          SET views = app.article_stats.views + EXCLUDED.views, shares = app.article_stats.shares + EXCLUDED.shares`)
    }
    const adRows = new Map<string, { i: number; c: number }>()
    for (const [id, i] of imps) adRows.set(id, { i, c: 0 })
    for (const [id, c] of clicks) adRows.set(id, { i: adRows.get(id)?.i ?? 0, c })
    if (adRows.size) {
      const json = JSON.stringify([...adRows].map(([id, r]) => ({ id, i: r.i, c: r.c })))
      await db.execute(sql`
        INSERT INTO app.ad_stats_daily (ad_id, day, impressions, clicks)
        SELECT a.id, (now() AT TIME ZONE 'Asia/Kolkata')::date, x.i, x.c
        FROM jsonb_to_recordset(${json}::jsonb) AS x(id uuid, i bigint, c bigint)
        JOIN app.ads a ON a.id = x.id
        ON CONFLICT (ad_id, day) DO UPDATE
          SET impressions = app.ad_stats_daily.impressions + EXCLUDED.impressions,
              clicks = app.ad_stats_daily.clicks + EXCLUDED.clicks`)
    }
  } catch (err) {
    logger.error({ err }, 'Counter flush failed; counts from this window are dropped')
  }
}

export function likesChanged(articleId: string) {
  likedStories.add(articleId)
}

/** Set each story's total to the number of saved likes, so totals can never drift. */
export async function recountLikes(articleIds: string[], conn: typeof db | Tx = db) {
  if (!articleIds.length) return
  await conn.execute(sql`
    INSERT INTO app.article_stats (article_id, likes)
    SELECT a.id, (SELECT count(*) FROM app.likes l WHERE l.article_id = a.id)
    FROM app.articles a
    WHERE a.id IN (SELECT jsonb_array_elements_text(${JSON.stringify(articleIds)}::text::jsonb)::uuid)
    ORDER BY a.id
    ON CONFLICT (article_id) DO UPDATE SET likes = EXCLUDED.likes`)
}

/** One total update per story, however many people liked it since the last batch. */
export async function flushLikes() {
  const ids = [...likedStories]
  likedStories.clear()
  try {
    await recountLikes(ids)
  } catch (err) {
    for (const id of ids) likedStories.add(id) // try again in the next batch
    logger.error({ err }, 'Like recount failed; will retry')
  }
}

let timer: NodeJS.Timeout | null = null
let likeTimer: NodeJS.Timeout | null = null
export function startCounterFlush(intervalMs = 30_000, likesMs = 5_000) {
  timer ??= setInterval(() => void flushCounters(), intervalMs)
  timer.unref()
  likeTimer ??= setInterval(() => void flushLikes(), likesMs)
  likeTimer.unref()
}
export async function stopCounterFlush() {
  if (timer) clearInterval(timer)
  timer = null
  if (likeTimer) clearInterval(likeTimer)
  likeTimer = null
  await flushLikes()
  await flushCounters()
}
