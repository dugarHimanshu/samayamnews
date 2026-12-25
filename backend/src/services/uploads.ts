import { sql } from 'drizzle-orm'
import { db } from '../db/client.js'
import { media } from '../db/schema.js'
import type { AuthUser } from '../lib/auth.js'
import { tooMany } from '../lib/errors.js'

/** Largest file accepted, checked when the upload is requested and again on the real file. Video and PDF match the storage bucket's limit. */
export const MAX_BYTES = { image: 10 * 1024 * 1024, video: 50 * 1024 * 1024, pdf: 50 * 1024 * 1024 } as const

/** Uploads one person may start in 24 hours. */
export const dailyUploads = (role: AuthUser['role']) => (role === 'reader' ? 20 : role === 'freelancer' ? 60 : 300)

/** Records an upload. Requests of one person wait for each other, so many at once cannot pass the limit. */
export async function startUpload(user: AuthUser, values: Omit<typeof media.$inferInsert, 'ownerId'>) {
  await db.transaction(async (tx) => {
    await tx.execute(sql`SELECT pg_advisory_xact_lock(hashtext(${'upload:' + user.id}))`)
    const [{ n }] = (await tx.execute<{ n: number }>(
      sql`SELECT count(*)::int AS n FROM app.media WHERE owner_id = ${user.id} AND created_at > now() - interval '1 day'`,
    )) as unknown as [{ n: number }]
    if (n >= dailyUploads(user.role)) throw tooMany('upload_limit', 'You have reached today’s upload limit. Please try again tomorrow.')
    await tx.insert(media).values({ ...values, ownerId: user.id })
  })
}
