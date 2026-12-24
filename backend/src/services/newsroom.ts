import { and, asc, eq, inArray, sql } from 'drizzle-orm'
import { z } from 'zod'
import { db } from '../db/client.js'
import { articleRevisions, articles, media, profiles, submissionEvents, submissions } from '../db/schema.js'
import type { AuthUser } from '../lib/auth.js'
import { invalidate } from '../lib/cache.js'
import { decodeCursor, encodeCursor } from '../lib/cursor.js'
import { badRequest, conflict, forbidden, notFound, tooMany } from '../lib/errors.js'
import { categoryIndex, locationIndex } from './reference.js'
import { mediaUrl } from './storage.js'
import { enqueue, QUEUES } from './jobs.js'

export const FREELANCER_DAILY_LIMIT = Number(process.env.FREELANCER_DAILY_LIMIT ?? 10)
export const CLAIM_MINUTES = 15

// ------------------------------------------------------------------ validation

/** Designation shown with the poster's name on a story (client's list). */
export const AUTHOR_DESIGNATIONS = ['reporter', 'senior_reporter', 'correspondent'] as const

/** Client's limits for every story, whoever sends or edits it. Every character counts, as in the app. */
export const HEADLINE_MAX = 70
export const DESCRIPTION_MAX = 400
const tooLong = (what: string, max: number) => `${what} can be at most ${max} characters. Please shorten it.`

export const storyFields = z.object({
  title: z.string().trim().min(5).max(HEADLINE_MAX, tooLong('The headline', HEADLINE_MAX)),
  summary: z.string().trim().min(10).max(DESCRIPTION_MAX, tooLong('The description', DESCRIPTION_MAX)),
  body: z.string().trim().max(DESCRIPTION_MAX, tooLong('The description', DESCRIPTION_MAX)), // empty for freelancers, see createSubmission
  language: z.string().trim().toLowerCase().regex(/^[a-z]{2,3}$/, 'ISO language code, e.g. te, en, hi'),
  categoryId: z.number().int().positive(),
  stateId: z.number().int().positive(),
  districtId: z.number().int().positive(),
  mandalId: z.number().int().positive().nullish(),
  villageId: z.number().int().positive().nullish(),
  coverMediaId: z.string().uuid().nullish(),
  authorName: z.string().trim().min(2).max(120),
  authorDesignation: z.enum(AUTHOR_DESIGNATIONS).nullish(),
  source: z.string().trim().max(200).nullish(),
  // Follow-up link: tapping `relatedAnchor` in the body opens the earlier article.
  relatedArticleId: z.string().uuid().nullish(),
  relatedAnchor: z.string().trim().max(120).nullish(),
})
export type StoryFields = z.infer<typeof storyFields>

/** Client rule: a published story's full text is at most 80 words (editor, admin and super admin alike). */
export const MAX_PUBLISHED_WORDS = 80

function assertPublishLength(body: string | undefined) {
  const n = (body ?? '').trim().split(/\s+/).filter(Boolean).length
  if (n > MAX_PUBLISHED_WORDS) throw badRequest(`The full story must be ${MAX_PUBLISHED_WORDS} words or fewer (it has ${n}). Please shorten it before publishing.`)
}

/** Checks the category exists and that the location chain is consistent (village ∈ mandal ∈ district ∈ state). */
export async function assertStoryRefs(f: Partial<StoryFields>, current?: Partial<StoryFields>) {
  const merged = { ...current, ...f }
  if (f.relatedArticleId !== undefined || f.relatedAnchor !== undefined || f.body !== undefined) {
    if (merged.relatedArticleId) {
      const [rel] = await db.select({ id: articles.id }).from(articles).where(eq(articles.id, merged.relatedArticleId)).limit(1)
      if (!rel) throw badRequest('The linked earlier story was not found')
      const anchor = merged.relatedAnchor?.trim()
      if (!anchor) throw badRequest('Choose the word that should open the earlier story')
      if (!(merged.body ?? '').includes(anchor)) throw badRequest(`The word "${anchor}" must appear in the story text`)
    }
  }
  if (f.categoryId !== undefined) {
    const cat = (await categoryIndex()).get(f.categoryId)
    if (!cat) throw badRequest('Unknown category')
    if (!cat.isActive) throw badRequest('This category is no longer used. Please pick another one.')
  }
  const touched = ['stateId', 'districtId', 'mandalId', 'villageId'].some((k) => k in f)
  if (!touched) return
  const locs = await locationIndex()
  const expect = (id: number | null | undefined, level: string, parent?: number | null) => {
    if (id == null) return
    const l = locs.get(id)
    if (!l || l.level !== level || !l.isActive) throw badRequest(`Unknown ${level}`)
    if (parent != null && l.parentId !== parent) throw badRequest(`The ${level} does not belong to the selected parent location`)
  }
  expect(merged.stateId, 'state')
  expect(merged.districtId, 'district', merged.stateId)
  expect(merged.mandalId, 'mandal', merged.districtId)
  if (merged.villageId != null && merged.mandalId == null) throw badRequest('Select a mandal before a village')
  expect(merged.villageId, 'village', merged.mandalId)
}

async function assertOwnImage(mediaId: string | null | undefined, user: AuthUser) {
  if (!mediaId) return
  const m = (await db.select().from(media).where(eq(media.id, mediaId)).limit(1))[0]
  if (!m || (m.kind !== 'image' && m.kind !== 'video')) throw badRequest('Unknown image or video')
  if (m.ownerId !== user.id && !['editor', 'admin'].includes(user.role)) throw forbidden('That image belongs to someone else')
}


// ------------------------------------------------------------------ display enrichment

type SubmissionRow = typeof submissions.$inferSelect

/** Adds location names, category and cover image URLs so clients can render a submission without extra lookups. */
async function enrich<T extends SubmissionRow>(rows: T[]) {
  const [locs, cats] = await Promise.all([locationIndex(), categoryIndex()])
  const mediaIds = rows.map((r) => r.coverMediaId).filter((x): x is string => !!x)
  const mediaRows = mediaIds.length
    ? await db.select({ id: media.id, variants: media.variants, status: media.status }).from(media).where(inArray(media.id, mediaIds))
    : []
  const mediaById = new Map(mediaRows.map((m) => [m.id, m]))
  const loc = (id: number | null) => {
    const l = id ? locs.get(id) : undefined
    return l ? { id: l.id, nameEn: l.nameEn, nameTe: l.nameTe } : null
  }
  return rows.map((r) => {
    const m = r.coverMediaId ? mediaById.get(r.coverMediaId) : undefined
    const c = cats.get(r.categoryId)
    return {
      ...r,
      category: c ? { id: c.id, slug: c.slug, nameEn: c.nameEn, nameTe: c.nameTe } : null,
      location: { state: loc(r.stateId), district: loc(r.districtId), mandal: loc(r.mandalId), village: loc(r.villageId) },
      coverImage:
        m && m.status === 'ready' && m.variants
          ? m.variants.video
            ? { thumb: mediaUrl(m.variants.video), medium: mediaUrl(m.variants.video), large: mediaUrl(m.variants.video), video: mediaUrl(m.variants.video), poster: mediaUrl(m.variants.poster) }
            : { thumb: mediaUrl(m.variants['320']), medium: mediaUrl(m.variants['640']), large: mediaUrl(m.variants['1080']) }
          : null,
      coverImageStatus: m?.status ?? null,
    }
  })
}

// ------------------------------------------------------------------ contributor side

/** Start of "today" in India (IST), as a timestamp. */
const istDayStart = sql`(date_trunc('day', now() AT TIME ZONE 'Asia/Kolkata') AT TIME ZONE 'Asia/Kolkata')`

export async function submissionQuota(user: AuthUser) {
  if (user.role !== 'freelancer') return { limited: false as const, used: null, limit: null, remaining: null }
  const [row] = await db
    .select({ n: sql<number>`count(*)::int` })
    .from(submissions)
    .where(and(eq(submissions.submitterId, user.id), sql`${submissions.createdAt} >= ${istDayStart}`))
  const used = row?.n ?? 0
  return { limited: true as const, used, limit: FREELANCER_DAILY_LIMIT, remaining: Math.max(0, FREELANCER_DAILY_LIMIT - used) }
}

export async function createSubmission(user: AuthUser, input: StoryFields) {
  // Freelancers send a headline and short description only; everyone else writes the full story.
  if (user.role !== 'freelancer' && input.body.length < 20) throw badRequest('Please write the full story (at least 20 characters).')
  await assertStoryRefs(input)
  await assertOwnImage(input.coverMediaId, user)
  return db.transaction(async (tx) => {
    if (user.role === 'freelancer') {
      // Serialise this user's submissions so two parallel requests can't both slip under the limit.
      await tx.execute(sql`SELECT pg_advisory_xact_lock(hashtext(${'submit:' + user.id}))`)
      const [row] = await tx
        .select({ n: sql<number>`count(*)::int` })
        .from(submissions)
        .where(and(eq(submissions.submitterId, user.id), sql`${submissions.createdAt} >= ${istDayStart}`))
      if ((row?.n ?? 0) >= FREELANCER_DAILY_LIMIT)
        throw tooMany('daily_limit_reached', `Daily limit of ${FREELANCER_DAILY_LIMIT} submissions reached. Try again tomorrow.`)
    }
    const [created] = await tx
      .insert(submissions)
      .values({ ...input, submitterId: user.id })
      .returning()
    await tx.insert(submissionEvents).values({ submissionId: created!.id, actorId: user.id, type: 'submitted' })
    return created!
  })
}

export async function mySubmissions(user: AuthUser, params: { cursor?: string; limit: number }) {
  const pos = decodeCursor<{ t: string; i: string }>(params.cursor)
  const rows = await db
    .select()
    .from(submissions)
    .where(
      and(
        eq(submissions.submitterId, user.id),
        pos ? sql`(${submissions.createdAt}, ${submissions.id}) < (${pos.t}::timestamptz, ${pos.i}::uuid)` : undefined,
      ),
    )
    .orderBy(sql`${submissions.createdAt} DESC, ${submissions.id} DESC`)
    .limit(params.limit + 1)
  const slice = rows.slice(0, params.limit)
  const reasons = await rejectionReasons(slice.filter((s) => s.status === 'rejected').map((s) => s.id))
  const last = slice.at(-1)
  const enriched = await enrich(slice)
  return {
    items: enriched.map((s) => submissionForSubmitter(s, reasons.get(s.id))),
    nextCursor: rows.length > params.limit && last ? encodeCursor({ t: last.createdAt.toISOString(), i: last.id }) : null,
  }
}

export async function mySubmission(user: AuthUser, id: string) {
  const s = (await db.select().from(submissions).where(eq(submissions.id, id)).limit(1))[0]
  if (!s || s.submitterId !== user.id) throw notFound('Submission not found')
  const reasons = await rejectionReasons(s.status === 'rejected' ? [s.id] : [])
  const [enriched] = await enrich([s])
  return submissionForSubmitter(enriched!, reasons.get(s.id))
}

async function rejectionReasons(ids: string[]) {
  if (!ids.length) return new Map<string, string>()
  const rows = await db
    .select({ submissionId: submissionEvents.submissionId, payload: submissionEvents.payload })
    .from(submissionEvents)
    .where(and(inArray(submissionEvents.submissionId, ids), eq(submissionEvents.type, 'rejected')))
    .orderBy(asc(submissionEvents.createdAt))
  const m = new Map<string, string>()
  for (const r of rows) m.set(r.submissionId, String(r.payload?.reason ?? ''))
  return m
}

/** What a submitter sees: never the identity of the editor handling it. */
function submissionForSubmitter<T extends SubmissionRow>(s: T, rejectionReason?: string) {
  const { claimedBy: _c, claimExpiresAt: _e, ...rest } = s
  return {
    ...rest,
    status: s.status,
    createdAt: s.createdAt.toISOString(),
    updatedAt: s.updatedAt.toISOString(),
    rejectionReason: rejectionReason ?? null,
  }
}

// ------------------------------------------------------------------ editor side

export async function editorQueue(user: AuthUser, params: { cursor?: string; limit: number }) {
  const pos = decodeCursor<{ t: string; i: string }>(params.cursor)
  const rows = await db
    .select({ s: submissions, claimer: { id: profiles.id, fullName: profiles.fullName } })
    .from(submissions)
    .leftJoin(profiles, eq(profiles.id, submissions.claimedBy))
    .where(
      and(
        inArray(submissions.status, ['pending', 'in_review']),
        pos ? sql`(${submissions.createdAt}, ${submissions.id}) > (${pos.t}::timestamptz, ${pos.i}::uuid)` : undefined,
      ),
    )
    .orderBy(asc(submissions.createdAt), asc(submissions.id))
    .limit(params.limit + 1)
  const now = Date.now()
  const slice = rows.slice(0, params.limit)
  const last = slice.at(-1)
  const enriched = await enrich(slice.map((r) => r.s))
  return {
    items: slice.map(({ claimer }, idx) => {
      const s = enriched[idx]!
      const claimActive = !!s.claimedBy && !!s.claimExpiresAt && s.claimExpiresAt.getTime() > now
      return {
        ...s,
        createdAt: s.createdAt.toISOString(),
        updatedAt: s.updatedAt.toISOString(),
        claim: claimActive
          ? { byMe: s.claimedBy === user.id, editorName: claimer?.fullName ?? 'another editor', expiresAt: s.claimExpiresAt!.toISOString() }
          : null,
      }
    }),
    nextCursor: rows.length > params.limit && last ? encodeCursor({ t: last.s.createdAt.toISOString(), i: last.s.id }) : null,
  }
}

export async function editorSubmission(id: string) {
  const s = (await db.select().from(submissions).where(eq(submissions.id, id)).limit(1))[0]
  if (!s) throw notFound('Submission not found')
  const events = await db
    .select({ type: submissionEvents.type, payload: submissionEvents.payload, createdAt: submissionEvents.createdAt, actorName: profiles.fullName })
    .from(submissionEvents)
    .leftJoin(profiles, eq(profiles.id, submissionEvents.actorId))
    .where(eq(submissionEvents.submissionId, id))
    .orderBy(asc(submissionEvents.createdAt))
  const [enriched] = await enrich([s])
  return { ...enriched!, events }
}

/** Atomic claim: succeeds only if nobody else holds an unexpired claim. */
export async function claimSubmission(user: AuthUser, id: string) {
  const [row] = await db
    .update(submissions)
    .set({
      claimedBy: user.id,
      claimExpiresAt: sql`now() + make_interval(mins => ${CLAIM_MINUTES})`,
      status: 'in_review',
    })
    .where(
      and(
        eq(submissions.id, id),
        inArray(submissions.status, ['pending', 'in_review']),
        sql`(${submissions.claimedBy} IS NULL OR ${submissions.claimExpiresAt} < now() OR ${submissions.claimedBy} = ${user.id})`,
      ),
    )
    .returning()
  if (!row) {
    const exists = (await db.select({ status: submissions.status }).from(submissions).where(eq(submissions.id, id)).limit(1))[0]
    if (!exists) throw notFound('Submission not found')
    if (exists.status === 'published' || exists.status === 'rejected') throw conflict('already_decided', `This story was already ${exists.status}`)
    throw conflict('claimed_by_other', 'Another editor is reviewing this story')
  }
  await db.insert(submissionEvents).values({ submissionId: id, actorId: user.id, type: 'claimed' })
  return row
}

export async function heartbeat(user: AuthUser, id: string) {
  const [row] = await db
    .update(submissions)
    .set({ claimExpiresAt: sql`now() + make_interval(mins => ${CLAIM_MINUTES})` })
    .where(and(eq(submissions.id, id), eq(submissions.claimedBy, user.id), eq(submissions.status, 'in_review')))
    .returning({ claimExpiresAt: submissions.claimExpiresAt })
  if (!row) throw conflict('claim_lost', 'Your review lock expired or was taken by another editor')
  return { claimExpiresAt: row.claimExpiresAt!.toISOString() }
}

export async function releaseClaim(user: AuthUser, id: string) {
  const [row] = await db
    .update(submissions)
    .set({ claimedBy: null, claimExpiresAt: null, status: 'pending' })
    .where(and(eq(submissions.id, id), eq(submissions.claimedBy, user.id), eq(submissions.status, 'in_review')))
    .returning({ id: submissions.id })
  if (row) await db.insert(submissionEvents).values({ submissionId: id, actorId: user.id, type: 'released' })
  return { released: !!row }
}

const holdsClaim = (user: AuthUser) =>
  and(eq(submissions.claimedBy, user.id), sql`${submissions.claimExpiresAt} > now()`, eq(submissions.status, 'in_review'))

/** Save draft edits; `version` must match (optimistic locking) so two tabs can't overwrite each other. */
export async function saveDraft(user: AuthUser, id: string, version: number, edits: Partial<StoryFields>) {
  const current = (await db.select().from(submissions).where(eq(submissions.id, id)).limit(1))[0]
  if (!current) throw notFound('Submission not found')
  await assertStoryRefs(edits, current as Partial<StoryFields>)
  await assertOwnImage(edits.coverMediaId, user)
  return db.transaction(async (tx) => {
    const [row] = await tx
      .update(submissions)
      .set({ ...edits, version: sql`${submissions.version} + 1`, claimExpiresAt: sql`now() + make_interval(mins => ${CLAIM_MINUTES})` })
      .where(and(eq(submissions.id, id), eq(submissions.version, version), holdsClaim(user)))
      .returning()
    if (!row) throw conflict('stale_or_unclaimed', 'This story changed elsewhere or your review lock expired. Reload and try again.')
    await tx.insert(submissionEvents).values({ submissionId: id, actorId: user.id, type: 'edited', payload: { fields: Object.keys(edits) } })
    return row
  })
}

/** The live article made from a submission row. */
async function insertArticle(tx: Parameters<Parameters<typeof db.transaction>[0]>[0], s: SubmissionRow, user: AuthUser, isBreaking: boolean) {
  const [a] = await tx
    .insert(articles)
    .values({
      submissionId: s.id,
      title: s.title,
      summary: s.summary,
      body: s.body,
      language: s.language,
      categoryId: s.categoryId,
      stateId: s.stateId,
      districtId: s.districtId,
      mandalId: s.mandalId,
      villageId: s.villageId,
      coverMediaId: s.coverMediaId,
      authorName: s.authorName,
      authorDesignation: s.authorDesignation,
      source: s.source,
      relatedArticleId: s.relatedArticleId,
      relatedAnchor: s.relatedArticleId ? s.relatedAnchor : null,
      isBreaking,
      publishedBy: user.id,
    })
    .returning()
  return a!
}

/** Publish = one transaction: verify claim → create article → mark submission published → audit event. */
export async function publishSubmission(user: AuthUser, id: string, opts: { version: number; isBreaking: boolean; edits?: Partial<StoryFields> }) {
  const current = (await db.select().from(submissions).where(eq(submissions.id, id)).limit(1))[0]
  if (!current) throw notFound('Submission not found')
  // Stories sent before these limits existed must be shortened before they go live.
  const final = { ...current, ...opts.edits }
  if (final.title.length > HEADLINE_MAX) throw badRequest(tooLong('The headline', HEADLINE_MAX))
  if (Math.max(final.summary.length, final.body.length) > DESCRIPTION_MAX) throw badRequest(tooLong('The description', DESCRIPTION_MAX))
  assertPublishLength(final.body)
  if (opts.edits) {
    await assertStoryRefs(opts.edits, current as Partial<StoryFields>)
    await assertOwnImage(opts.edits.coverMediaId, user)
  }
  const article = await db.transaction(async (tx) => {
    const [s] = await tx
      .update(submissions)
      .set({ ...(opts.edits ?? {}), status: 'published', claimedBy: null, claimExpiresAt: null, version: sql`${submissions.version} + 1` })
      .where(and(eq(submissions.id, id), eq(submissions.version, opts.version), holdsClaim(user)))
      .returning()
    if (!s) throw conflict('stale_or_unclaimed', 'This story changed elsewhere or your review lock expired. Reload and try again.')
    const a = await insertArticle(tx, s, user, opts.isBreaking)
    await tx.insert(submissionEvents).values({ submissionId: id, actorId: user.id, type: 'published', payload: { articleId: a.id } })
    return a
  })
  afterArticleChange()
  if (article.isBreaking) {
    await enqueue(QUEUES.sendPush, { articleId: article.id, topic: 'all', title: article.title, body: article.summary })
  }
  return article
}

/** `requestId` is made by the app: sending the same request again (slow network) never publishes the story twice. */
export const directStory = storyFields.extend({ requestId: z.string().uuid() })

/**
 * Direct upload: an editor or admin publishes their own story at once, with no second person's approval.
 * A submission row is still kept, so statistics and the audit trail work as for every other story.
 */
export async function publishDirect(user: AuthUser, input: z.infer<typeof directStory>) {
  if (user.role !== 'editor' && user.role !== 'admin') throw forbidden('Only editors and admins can publish directly')
  const { requestId, ...story } = input
  const already = await directArticle(user, requestId)
  if (already) return already
  if (story.body.length < 20) throw badRequest('Please write the full story (at least 20 characters).')
  assertPublishLength(story.body)
  await assertStoryRefs(story)
  await assertOwnImage(story.coverMediaId, user)
  if (story.coverMediaId) {
    const [m] = await db.select({ status: media.status }).from(media).where(eq(media.id, story.coverMediaId)).limit(1)
    if (m?.status === 'failed') throw badRequest('The photo or video could not be used. Please choose another one.')
    if (m?.status !== 'ready') throw conflict('media_not_ready', 'The photo or video is still being prepared. Please try again in a moment.')
  }
  const article = await db.transaction(async (tx) => {
    const [s] = await tx
      .insert(submissions)
      .values({ ...story, id: requestId, submitterId: user.id, status: 'published' })
      .onConflictDoNothing()
      .returning()
    if (!s) return null
    const a = await insertArticle(tx, s, user, false)
    await tx.insert(submissionEvents).values([
      { submissionId: s.id, actorId: user.id, type: 'submitted' },
      { submissionId: s.id, actorId: user.id, type: 'published', payload: { articleId: a.id, direct: true } },
    ])
    return a
  })
  if (!article) {
    // The same request arrived twice at once: the other one has just published it.
    const other = await directArticle(user, requestId)
    if (!other) throw conflict('duplicate_request', 'This story was already sent. Please refresh.')
    return other
  }
  afterArticleChange()
  return article
}

async function directArticle(user: AuthUser, requestId: string) {
  const [a] = await db
    .select()
    .from(articles)
    .where(and(eq(articles.submissionId, requestId), eq(articles.publishedBy, user.id)))
    .limit(1)
  return a
}

export async function rejectSubmission(user: AuthUser, id: string, reason: string) {
  return db.transaction(async (tx) => {
    const [s] = await tx
      .update(submissions)
      .set({ status: 'rejected', claimedBy: null, claimExpiresAt: null })
      .where(and(eq(submissions.id, id), holdsClaim(user)))
      .returning()
    if (!s) throw conflict('unclaimed', 'Claim this story before rejecting it')
    await tx.insert(submissionEvents).values({ submissionId: id, actorId: user.id, type: 'rejected', payload: { reason } })
    return s
  })
}

export async function editorStats() {
  const [row] = await db.execute<{
    pending: number
    in_review: number
    published_today: number
    rejected_today: number
  }>(sql`
    SELECT
      count(*) FILTER (WHERE status = 'pending')::int AS pending,
      count(*) FILTER (WHERE status = 'in_review')::int AS in_review,
      count(*) FILTER (WHERE status = 'published' AND updated_at >= ${istDayStart})::int AS published_today,
      count(*) FILTER (WHERE status = 'rejected' AND updated_at >= ${istDayStart})::int AS rejected_today
    FROM app.submissions`)
  return row
}

// ------------------------------------------------------------------ live articles

export const articleEdit = storyFields.partial().extend({ isBreaking: z.boolean().optional() })

export async function updateArticle(user: AuthUser, id: string, edits: z.infer<typeof articleEdit>) {
  const current = (await db.select().from(articles).where(eq(articles.id, id)).limit(1))[0]
  if (!current) throw notFound('Article not found')
  if (edits.body !== undefined) assertPublishLength(edits.body)
  await assertStoryRefs(edits, current as Partial<StoryFields>)
  await assertOwnImage(edits.coverMediaId, user)
  const updated = await db.transaction(async (tx) => {
    const [a] = await tx.update(articles).set(edits).where(eq(articles.id, id)).returning()
    const before: Record<string, unknown> = {}
    for (const k of Object.keys(edits)) before[k] = (current as Record<string, unknown>)[k]
    await tx.insert(articleRevisions).values({ articleId: id, editorId: user.id, before, after: edits })
    return a!
  })
  afterArticleChange()
  return updated
}

export async function setArticleStatus(user: AuthUser, id: string, status: 'live' | 'unpublished') {
  const [a] = await db.update(articles).set({ status }).where(eq(articles.id, id)).returning()
  if (!a) throw notFound('Article not found')
  await db.insert(articleRevisions).values({ articleId: id, editorId: user.id, before: {}, after: { status } })
  afterArticleChange()
  return a
}

function afterArticleChange() {
  // Per-instance caches; Cloudflare's short s-maxage takes care of the edge.
  invalidate('feed:')
}
