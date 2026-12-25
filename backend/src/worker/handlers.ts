import { and, eq, inArray, isNotNull, or, sql, type SQL } from 'drizzle-orm'
import sharp, { type Metadata } from 'sharp'
import { db } from '../db/client.js'
import { bookmarks, commentReports, comments, contributorApplications, devices, likes, media, profiles, userBlocks, wishes } from '../db/schema.js'
import { invalidate } from '../lib/cache.js'
import { logger } from '../lib/logger.js'
import { stripMp4Metadata } from '../lib/mp4.js'
import { recountLikes } from '../services/counters.js'
import type { DeleteAccountJob, ProcessMediaJob, SendPushJob } from '../services/jobs.js'
import { MEDIA_BUCKET, posterRawKey, RAW_BUCKET, supabaseAdmin } from '../services/storage.js'
import { MAX_BYTES } from '../services/uploads.js'

const WIDTHS = [320, 640, 1080] as const

// A small file can hold a huge picture and use up the server's memory, so the size in pixels is limited too.
const MAX_PIXELS = 50_000_000
const IMAGE_FORMATS = ['jpeg', 'png', 'webp']
sharp.cache(false)
sharp.concurrency(1)
const openImage = (input: Buffer) => sharp(input, { limitInputPixels: MAX_PIXELS })

/** Resize to WebP variants and strip all metadata (EXIF/GPS) so reporters' locations never leak. */
export async function processMedia({ mediaId }: ProcessMediaJob) {
  const m = (await db.select().from(media).where(eq(media.id, mediaId)).limit(1))[0]
  if (!m || m.status === 'ready') return
  const storage = supabaseAdmin().storage
  // The app says how large the file is, but the upload link accepts more. Look before loading it into memory.
  const { data: info } = await storage.from(RAW_BUCKET).info(m.rawKey)
  if (info?.size && info.size > MAX_BYTES[m.kind]) {
    await storage.from(RAW_BUCKET).remove([m.rawKey])
    return fail(mediaId, 'The file is too large')
  }
  const { data: blob, error } = await storage.from(RAW_BUCKET).download(m.rawKey)
  if (error || !blob) throw new Error(`Download failed for ${m.rawKey}: ${error?.message}`)
  const input = Buffer.from(await blob.arrayBuffer())

  if (m.kind === 'pdf') {
    if (input.subarray(0, 5).toString() !== '%PDF-') return fail(mediaId, 'Not a valid PDF file')
    const key = `${mediaId}/document.pdf`
    const up = await storage.from(MEDIA_BUCKET).upload(key, input, { contentType: 'application/pdf', upsert: true })
    if (up.error) throw new Error(up.error.message)
    await db.update(media).set({ status: 'ready', variants: { pdf: key }, error: null }).where(eq(media.id, mediaId))
    return
  }

  if (m.kind === 'video') {
    // The app shrinks videos before upload, so there is no transcoding here. Check the container signature so only real videos are served.
    const isMp4Family = input.subarray(4, 8).toString() === 'ftyp' // mp4 / mov / 3gp
    const isWebm = input.subarray(0, 4).equals(Buffer.from([0x1a, 0x45, 0xdf, 0xa3]))
    if (!isMp4Family && !isWebm) return fail(mediaId, 'File is not a supported video')
    if (isMp4Family) stripMp4Metadata(input) // phones write the GPS position into the file
    const ext = m.rawKey.split('.').pop() ?? 'mp4'
    const key = `${mediaId}/video.${ext}`
    const up = await storage.from(MEDIA_BUCKET).upload(key, input, { contentType: m.contentType, upsert: true, cacheControl: '31536000' })
    if (up.error) throw new Error(up.error.message)
    await db.update(media).set({ status: 'ready', variants: { video: key, ...(await processPoster(mediaId, m.rawKey)) }, error: null }).where(eq(media.id, mediaId))
    await storage.from(RAW_BUCKET).remove([m.rawKey, posterRawKey(m.rawKey)])
    return
  }

  let meta: Metadata
  try {
    meta = await sharp(input).metadata() // reads the header only
  } catch {
    return fail(mediaId, 'File is not a readable image')
  }
  if (!IMAGE_FORMATS.includes(meta.format ?? '')) return fail(mediaId, 'Images must be JPEG, PNG or WebP')
  if ((meta.width ?? 0) * (meta.height ?? 0) > MAX_PIXELS) return fail(mediaId, 'The photo is too large. Please send a smaller one.')
  const variants: Record<string, string> = {}
  for (const width of WIDTHS) {
    // .rotate() applies EXIF orientation; sharp drops all metadata by default on output.
    let out: Buffer
    try {
      out = await openImage(input).rotate().resize({ width, withoutEnlargement: true }).webp({ quality: 78 }).toBuffer()
    } catch {
      return fail(mediaId, 'The photo is damaged. Please choose it again.')
    }
    const key = `${mediaId}/${width}.webp`
    const up = await storage
      .from(MEDIA_BUCKET)
      .upload(key, out, { contentType: 'image/webp', upsert: true, cacheControl: '31536000' })
    if (up.error) throw new Error(up.error.message)
    variants[String(width)] = key
  }
  await db
    .update(media)
    .set({ status: 'ready', variants, width: meta.width ?? null, height: meta.height ?? null, error: null })
    .where(eq(media.id, mediaId))
  // The raw original (which may contain GPS EXIF) is no longer needed.
  await storage.from(RAW_BUCKET).remove([m.rawKey])
}

/** Cover photo of a video. Optional: a missing or broken one never holds back the video itself. */
async function processPoster(mediaId: string, rawKey: string): Promise<{ poster?: string }> {
  try {
    const raw = supabaseAdmin().storage.from(RAW_BUCKET)
    const { data: info } = await raw.info(posterRawKey(rawKey))
    if (!info || (info.size ?? 0) > MAX_BYTES.image) return {}
    const { data } = await raw.download(posterRawKey(rawKey))
    if (!data) return {}
    const out = await openImage(Buffer.from(await data.arrayBuffer())).rotate().resize({ width: 720, withoutEnlargement: true }).webp({ quality: 78 }).toBuffer()
    const key = `${mediaId}/poster.webp`
    const up = await supabaseAdmin().storage.from(MEDIA_BUCKET).upload(key, out, { contentType: 'image/webp', upsert: true, cacheControl: '31536000' })
    if (up.error) throw new Error(up.error.message)
    return { poster: key }
  } catch (err) {
    logger.warn({ err, mediaId }, 'Video cover photo skipped')
    return {}
  }
}

async function fail(mediaId: string, reason: string) {
  await db.update(media).set({ status: 'failed', error: reason }).where(eq(media.id, mediaId))
}

/**
 * Remove everything personal: reader data, comments, wishes, reporter applications and the photos that
 * belonged to them; anonymise the profile and remove the auth user. News submissions and their photos
 * are kept (editorial record). Every step can safely run again if the job is retried.
 */
export async function deleteAccount({ userId }: DeleteAccountJob) {
  await db.delete(bookmarks).where(eq(bookmarks.userId, userId))
  await db.transaction(async (tx) => {
    const unliked = await tx.delete(likes).where(eq(likes.userId, userId)).returning({ id: likes.articleId })
    await recountLikes(unliked.map((l) => l.id), tx)
  })
  await db.delete(devices).where(eq(devices.userId, userId))
  await db.delete(commentReports).where(eq(commentReports.reporterId, userId))
  await db.delete(userBlocks).where(or(eq(userBlocks.userId, userId), eq(userBlocks.blockedId, userId)))
  await db.delete(contributorApplications).where(eq(contributorApplications.userId, userId))
  await db.delete(wishes).where(eq(wishes.submittedBy, userId))
  await db.transaction(async (tx) => {
    await tx.execute(sql`
      UPDATE app.article_stats s SET comments = greatest(s.comments - c.n, 0)
      FROM (SELECT article_id, count(*) AS n FROM app.comments WHERE user_id = ${userId} AND deleted_at IS NULL GROUP BY article_id) c
      WHERE s.article_id = c.article_id`)
    await tx.delete(comments).where(eq(comments.userId, userId))
  })
  invalidate('feed:')
  await deleteUnusedMedia(eq(media.ownerId, userId))
  await db
    .update(profiles)
    .set({ email: null, fullName: 'Deleted user', homeDistrictId: null, deletedAt: new Date() })
    .where(eq(profiles.id, userId))
  // shouldSoftDelete keeps auth.users row (so FK from profiles survives) but makes the login unusable.
  const { error } = await supabaseAdmin().auth.admin.deleteUser(userId, true)
  if (error && !/not found/i.test(error.message)) throw new Error(error.message)
}

/**
 * Hourly: remove uploads that were never finished or were refused (after a day), and finish account
 * deletions whose job was lost.
 */
export async function cleanup() {
  await deleteUnusedMedia(and(inArray(media.status, ['pending', 'failed']), sql`${media.createdAt} < now() - interval '1 day'`)!, 500)
  const left = await db
    .select({ id: profiles.id })
    .from(profiles)
    .where(and(sql`${profiles.deletedAt} < now() - interval '1 hour'`, isNotNull(profiles.email)))
    .limit(50)
  for (const { id } of left) await deleteAccount({ userId: id })
}

/** Delete these uploads where no story, ad, magazine or other wish uses. Files go first, so a retry still finds the rows. */
async function deleteUnusedMedia(which: SQL, limit = 10_000) {
  const unused = await db
    .select()
    .from(media)
    .where(
      and(
        which,
        sql`NOT EXISTS (SELECT 1 FROM app.submissions x WHERE x.cover_media_id = ${media.id})`,
        sql`NOT EXISTS (SELECT 1 FROM app.articles x WHERE x.cover_media_id = ${media.id})`,
        sql`NOT EXISTS (SELECT 1 FROM app.ads x WHERE x.image_media_id = ${media.id})`,
        sql`NOT EXISTS (SELECT 1 FROM app.magazines x WHERE ${media.id} IN (x.cover_media_id, x.pdf_media_id))`,
        sql`NOT EXISTS (SELECT 1 FROM app.wishes x WHERE ${media.id} IN (x.photo_media_id, x.spouse_photo_media_id, x.from_photo_media_id))`,
      ),
    )
    .limit(limit)
  const storage = supabaseAdmin().storage
  for (let i = 0; i < unused.length; i += 100) {
    const batch = unused.slice(i, i + 100)
    const files = { [RAW_BUCKET]: batch.flatMap((m) => (m.kind === 'video' ? [m.rawKey, posterRawKey(m.rawKey)] : [m.rawKey])), [MEDIA_BUCKET]: batch.flatMap((m) => Object.values(m.variants ?? {})) }
    for (const [bucket, keys] of Object.entries(files)) {
      if (!keys.length) continue
      const { error } = await storage.from(bucket).remove(keys)
      if (error) throw new Error(error.message)
    }
    await db.delete(media).where(inArray(media.id, batch.map((m) => m.id)))
  }
}

/** Push via Firebase topics. Firebase isn't configured yet, so this logs until credentials are provided. */
export async function sendPush(job: SendPushJob) {
  logger.info({ job }, 'Push notification queued (Firebase not configured yet — skipping send)')
}
