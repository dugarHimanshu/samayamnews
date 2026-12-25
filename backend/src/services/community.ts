import { and, desc, eq, inArray, isNull, sql } from 'drizzle-orm'
import { z } from 'zod'
import { db } from '../db/client.js'
import { articleStats, articles, commentReports, comments, locations, media, profiles, userBlocks, wishes } from '../db/schema.js'
import type { AuthUser } from '../lib/auth.js'
import { invalidate } from '../lib/cache.js'
import { decodeCursor, encodeCursor } from '../lib/cursor.js'
import { badRequest, conflict, forbidden, notFound, tooMany } from '../lib/errors.js'
import { mediaUrl } from './storage.js'

const MODERATORS = ['editor', 'admin']

// ------------------------------------------------------------------ comments

export const commentInput = z.object({ body: z.string().trim().min(1).max(1000) })

function displayName(p: { fullName: string | null; email: string | null }) {
  if (p.fullName?.trim()) return p.fullName.trim()
  return p.email ? p.email.split('@')[0]! : 'Reader'
}

export async function listComments(articleId: string, params: { cursor?: string; limit: number; viewerId?: string }) {
  const pos = decodeCursor<{ t: string; i: string }>(params.cursor)
  const rows = await db
    .select({ c: comments, p: { fullName: profiles.fullName, email: profiles.email } })
    .from(comments)
    .innerJoin(profiles, eq(profiles.id, comments.userId))
    .where(
      and(
        eq(comments.articleId, articleId),
        isNull(comments.deletedAt),
        sql`EXISTS (SELECT 1 FROM app.articles a WHERE a.id = ${comments.articleId} AND a.status = 'live')`,
        params.viewerId
          ? sql`NOT EXISTS (SELECT 1 FROM app.user_blocks b WHERE b.user_id = ${params.viewerId} AND b.blocked_id = ${comments.userId})`
          : undefined,
        pos ? sql`(${comments.createdAt}, ${comments.id}) < (${pos.t}::timestamptz, ${pos.i}::uuid)` : undefined,
      ),
    )
    .orderBy(desc(comments.createdAt), desc(comments.id))
    .limit(params.limit + 1)
  const slice = rows.slice(0, params.limit)
  const last = slice.at(-1)
  return {
    items: slice.map(({ c, p }) => ({ id: c.id, userId: c.userId, author: displayName(p), body: c.body, createdAt: c.createdAt.toISOString() })),
    nextCursor: rows.length > params.limit && last ? encodeCursor({ t: last.c.createdAt.toISOString(), i: last.c.id }) : null,
  }
}

export async function addComment(user: AuthUser, articleId: string, body: string) {
  const [a] = await db.select({ id: articles.id }).from(articles).where(and(eq(articles.id, articleId), eq(articles.status, 'live'))).limit(1)
  if (!a) throw notFound('Article not found')
  const row = await db.transaction(async (tx) => {
    // Light spam guard: at most 5 comments per user per minute. The lock makes comments sent together wait for each other.
    await tx.execute(sql`SELECT pg_advisory_xact_lock(hashtext(${'comment:' + user.id}))`)
    const [{ n }] = (await tx.execute<{ n: number }>(
      sql`SELECT count(*)::int AS n FROM app.comments WHERE user_id = ${user.id} AND created_at > now() - interval '1 minute'`,
    )) as unknown as [{ n: number }]
    if (n >= 5) throw tooMany('comment_rate', 'You are commenting too fast. Please wait a minute.')
    const [c] = await tx.insert(comments).values({ articleId, userId: user.id, body }).returning()
    await tx
      .insert(articleStats)
      .values({ articleId, comments: 1 })
      .onConflictDoUpdate({ target: articleStats.articleId, set: { comments: sql`${articleStats.comments} + 1` } })
    return c!
  })
  const [p] = await db.select({ fullName: profiles.fullName, email: profiles.email }).from(profiles).where(eq(profiles.id, user.id))
  invalidate('feed:')
  return { id: row.id, userId: row.userId, author: displayName(p ?? { fullName: null, email: user.email }), body: row.body, createdAt: row.createdAt.toISOString() }
}

/** Authors can delete their own comments; editors and admins can delete any. */
export async function deleteComment(user: AuthUser, id: string) {
  const [c] = await db.select().from(comments).where(eq(comments.id, id)).limit(1)
  if (!c || c.deletedAt) throw notFound('Comment not found')
  if (c.userId !== user.id && !MODERATORS.includes(user.role)) throw forbidden('You can only delete your own comments')
  await db.transaction(async (tx) => {
    const gone = await tx
      .update(comments)
      .set({ deletedAt: new Date(), deletedBy: user.id })
      .where(and(eq(comments.id, id), isNull(comments.deletedAt)))
      .returning({ id: comments.id })
    if (!gone.length) return // deleted by someone else a moment ago; count it once
    await tx.update(commentReports).set({ resolvedAt: new Date() }).where(and(eq(commentReports.commentId, id), isNull(commentReports.resolvedAt)))
    await tx.update(articleStats).set({ comments: sql`greatest(${articleStats.comments} - 1, 0)` }).where(eq(articleStats.articleId, c.articleId))
  })
  invalidate('feed:')
}

// ------------------------------------------------------------------ reporting and blocking

export const reportInput = z.object({ reason: z.enum(['abuse', 'spam', 'false_information', 'sexual', 'other']) })

/** Reporting the same comment again changes nothing. Editors and admins see open reports in their list. */
export async function reportComment(user: AuthUser, id: string, reason: z.infer<typeof reportInput>['reason']) {
  const [c] = await db.select().from(comments).where(eq(comments.id, id)).limit(1)
  if (!c || c.deletedAt) throw notFound('Comment not found')
  if (c.userId === user.id) throw badRequest('You cannot report your own comment')
  const [{ n }] = (await db.execute<{ n: number }>(
    sql`SELECT count(*)::int AS n FROM app.comment_reports WHERE reporter_id = ${user.id} AND created_at > now() - interval '1 hour'`,
  )) as unknown as [{ n: number }]
  if (n >= 30) throw tooMany('report_rate', 'You have sent many reports. Please try again later.')
  await db.insert(commentReports).values({ commentId: id, reporterId: user.id, reason }).onConflictDoNothing()
}

export interface ReportedComment {
  id: string
  articleId: string
  articleTitle: string
  userId: string
  author: string
  body: string
  createdAt: string
  reports: number
  reasons: string[]
}

/** Comments with open reports: most reported first. */
export async function reportedComments(): Promise<ReportedComment[]> {
  const rows = await db
    .select({
      c: comments,
      p: { fullName: profiles.fullName, email: profiles.email },
      title: articles.title,
      reports: sql<number>`count(*)::int`,
      reasons: sql<string[]>`array_agg(DISTINCT ${commentReports.reason})`,
    })
    .from(commentReports)
    .innerJoin(comments, eq(comments.id, commentReports.commentId))
    .innerJoin(profiles, eq(profiles.id, comments.userId))
    .innerJoin(articles, eq(articles.id, comments.articleId))
    .where(and(isNull(commentReports.resolvedAt), isNull(comments.deletedAt)))
    .groupBy(comments.id, profiles.id, articles.id)
    .orderBy(desc(sql`count(*)`), desc(comments.createdAt))
    .limit(100)
  return rows.map(({ c, p, title, reports, reasons }) => ({
    id: c.id,
    articleId: c.articleId,
    articleTitle: title,
    userId: c.userId,
    author: displayName(p),
    body: c.body,
    createdAt: c.createdAt.toISOString(),
    reports,
    reasons,
  }))
}

/** The comment is fine: close its open reports. */
export async function keepComment(id: string) {
  const closed = await db
    .update(commentReports)
    .set({ resolvedAt: new Date() })
    .where(and(eq(commentReports.commentId, id), isNull(commentReports.resolvedAt)))
    .returning({ id: commentReports.commentId })
  if (!closed.length) throw notFound('This comment has no open reports')
}

export async function blockUser(user: AuthUser, blockedId: string) {
  if (blockedId === user.id) throw badRequest('You cannot block yourself')
  const [p] = await db.select({ id: profiles.id }).from(profiles).where(eq(profiles.id, blockedId)).limit(1)
  if (!p) throw notFound('Reader not found')
  await db.insert(userBlocks).values({ userId: user.id, blockedId }).onConflictDoNothing()
}

export async function unblockUser(user: AuthUser, blockedId: string) {
  await db.delete(userBlocks).where(and(eq(userBlocks.userId, user.id), eq(userBlocks.blockedId, blockedId)))
}

export async function blockedUsers(user: AuthUser) {
  const rows = await db
    .select({ id: profiles.id, fullName: profiles.fullName, email: profiles.email })
    .from(userBlocks)
    .innerJoin(profiles, eq(profiles.id, userBlocks.blockedId))
    .where(eq(userBlocks.userId, user.id))
    .orderBy(desc(userBlocks.createdAt))
  return rows.map((r) => ({ id: r.id, name: displayName(r) }))
}

// ------------------------------------------------------------------ birthday / anniversary wishes

export const wishInput = z.object({
  kind: z.enum(['birthday', 'anniversary']),
  photoMediaId: z.string().uuid().nullish(),
  spousePhotoMediaId: z.string().uuid().nullish(),
  recipientName: z.string().trim().min(2).max(120),
  message: z.string().trim().min(2).max(500),
  fromNames: z.string().trim().min(2).max(300),
  details: z.string().trim().max(160).nullish(),
  fromPhotoMediaId: z.string().uuid().nullish(),
  fromDetails: z.string().trim().max(160).nullish(),
  districtId: z.number().int().positive().nullish(),
})

type WishRow = typeof wishes.$inferSelect

async function wishDtos(rows: WishRow[]) {
  const mediaIds = rows.flatMap((r) => [r.photoMediaId, r.spousePhotoMediaId, r.fromPhotoMediaId]).filter((x): x is string => !!x)
  const ms = mediaIds.length ? await db.select().from(media).where(inArray(media.id, mediaIds)) : []
  const byId = new Map(ms.map((m) => [m.id, m]))
  const dIds = [...new Set(rows.map((r) => r.districtId).filter((x): x is number => !!x))]
  const ds = dIds.length ? await db.select({ id: locations.id, nameEn: locations.nameEn, nameTe: locations.nameTe }).from(locations).where(inArray(locations.id, dIds)) : []
  const dById = new Map(ds.map((d) => [d.id, d]))
  const photoUrl = (id: string | null) => {
    const m = id ? byId.get(id) : undefined
    const v = m?.status === 'ready' ? m.variants : null
    return v ? mediaUrl(v['1080'] ?? v['640']) : null
  }
  return rows.map((w) => {
    return {
      id: w.id,
      kind: w.kind,
      photoUrl: photoUrl(w.photoMediaId),
      spousePhotoUrl: photoUrl(w.spousePhotoMediaId),
      recipientName: w.recipientName,
      message: w.message,
      fromNames: w.fromNames,
      details: w.details ?? '',
      fromPhotoUrl: photoUrl(w.fromPhotoMediaId),
      fromDetails: w.fromDetails ?? '',
      district: w.districtId ? (dById.get(w.districtId) ?? null) : null,
      status: w.status,
      rejectionReason: w.rejectionReason,
      createdAt: w.createdAt.toISOString(),
    }
  })
}

export async function submitWish(user: AuthUser, input: z.infer<typeof wishInput>) {
  for (const id of [input.photoMediaId, input.spousePhotoMediaId, input.fromPhotoMediaId]) {
    if (!id) continue
    const [m] = await db.select().from(media).where(eq(media.id, id)).limit(1)
    if (!m || m.kind !== 'image' || m.ownerId !== user.id) throw badRequest('Unknown photo')
  }
  const [{ n }] = (await db.execute<{ n: number }>(
    sql`SELECT count(*)::int AS n FROM app.wishes WHERE submitted_by = ${user.id} AND created_at > now() - interval '1 day'`,
  )) as unknown as [{ n: number }]
  if (n >= 10) throw tooMany('wish_limit', 'You can send up to 10 wishes a day.')
  // Editors/admins publish straight away; everyone else waits for review.
  const autoApprove = MODERATORS.includes(user.role)
  const [w] = await db
    .insert(wishes)
    .values({ ...input, submittedBy: user.id, ...(autoApprove ? { status: 'approved' as const, reviewedBy: user.id, reviewedAt: new Date() } : {}) })
    .returning()
  return (await wishDtos([w!]))[0]!
}

export async function listWishes(params: { kind?: 'birthday' | 'anniversary'; status?: WishRow['status']; mine?: string; limit: number }) {
  const rows = await db
    .select()
    .from(wishes)
    .where(
      and(
        params.kind ? eq(wishes.kind, params.kind) : undefined,
        params.status ? eq(wishes.status, params.status) : undefined,
        params.mine ? eq(wishes.submittedBy, params.mine) : undefined,
        // Public posters stay up for 30 days.
        params.status === 'approved' && !params.mine ? sql`${wishes.createdAt} > now() - interval '30 days'` : undefined,
      ),
    )
    .orderBy(desc(wishes.createdAt))
    .limit(params.limit)
  return { items: await wishDtos(rows) }
}

export async function reviewWish(user: AuthUser, id: string, decision: { approve: true } | { approve: false; reason: string }) {
  const [w] = await db.select().from(wishes).where(eq(wishes.id, id)).limit(1)
  if (!w) throw notFound('Wish not found')
  if (w.status !== 'pending') throw conflict('already_reviewed', `This wish was already ${w.status}.`)
  const [row] = await db
    .update(wishes)
    .set(
      decision.approve
        ? { status: 'approved', reviewedBy: user.id, reviewedAt: new Date() }
        : { status: 'rejected', reviewedBy: user.id, reviewedAt: new Date(), rejectionReason: decision.reason },
    )
    .where(eq(wishes.id, id))
    .returning()
  return (await wishDtos([row!]))[0]!
}

export async function deleteWish(user: AuthUser, id: string) {
  const [w] = await db.select().from(wishes).where(eq(wishes.id, id)).limit(1)
  if (!w) throw notFound('Wish not found')
  if (w.submittedBy !== user.id && !MODERATORS.includes(user.role)) throw forbidden()
  await db.delete(wishes).where(eq(wishes.id, id))
}
