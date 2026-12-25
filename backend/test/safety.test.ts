import { randomUUID } from 'node:crypto'
import sharp from 'sharp'
import { afterAll, beforeAll, expect, it, vi } from 'vitest'
import type { AuthUser } from '../src/lib/auth.js'

// Real database, stand-in for file storage and sign-in accounts.
const files = new Map<string, Buffer>()
const downloads: string[] = []
const bans: string[] = []
const bucket = (b: string) => ({
  info: async (k: string) => (files.has(`${b}/${k}`) ? { data: { size: files.get(`${b}/${k}`)!.length } } : { data: null }),
  download: async (k: string) => {
    downloads.push(k)
    const f = files.get(`${b}/${k}`)
    return f ? { data: new Blob([new Uint8Array(f)]), error: null } : { data: null, error: { message: 'missing' } }
  },
  upload: async (k: string, f: Buffer) => (files.set(`${b}/${k}`, f), { error: null }),
  remove: async (keys: string[]) => (keys.forEach((k) => files.delete(`${b}/${k}`)), { error: null }),
})
vi.mock('../src/services/storage.js', async (orig) => ({
  ...(await orig<object>()),
  supabaseAdmin: () => ({
    storage: { from: bucket },
    auth: { admin: { deleteUser: async () => ({ error: null }), updateUserById: async (_: string, o: { ban_duration: string }) => (bans.push(o.ban_duration), { error: null }) } },
  }),
}))
const { sqlClient: sql } = await import('../src/db/client.js')
const { cleanup: sweep, processMedia } = await import('../src/worker/handlers.js')
const { dailyUploads, startUpload } = await import('../src/services/uploads.js')
const { addComment, deleteComment, listComments } = await import('../src/services/community.js')
const { removeContributor, restoreUser } = await import('../src/services/moderation.js')
const { anyDistricts, cleanup, makeUser, TEST_SOURCE } = await import('./helpers.js')

let reader: AuthUser, other: AuthUser, admin: AuthUser, article: string
beforeAll(async () => {
  ;[reader, other, admin] = await Promise.all([makeUser('reader'), makeUser('reader'), makeUser('admin')])
  const d = (await anyDistricts(1))[0]!
  const [a] = await sql`INSERT INTO app.articles (title, summary, body, language, category_id, state_id, district_id, author_name, source)
    VALUES ('t', 's', 'b', 'te', 1, ${d.stateId}, ${d.id}, 'Vitest', ${TEST_SOURCE}) RETURNING id`
  article = a!.id
})
afterAll(async () => {
  await sql`DELETE FROM app.media WHERE owner_id = ANY(${[reader.id, other.id]})`
  await cleanup([reader, other, admin].map((u) => u.id))
})

async function process(file: Buffer) {
  const id = randomUUID()
  files.set(`raw/${id}.jpg`, file)
  await sql`INSERT INTO app.media (id, owner_id, kind, raw_key, content_type, size_bytes) VALUES (${id}, ${other.id}, 'image', ${id + '.jpg'}, 'image/jpeg', 1000)`
  await processMedia({ mediaId: id })
  const [m] = await sql`SELECT status, error FROM app.media WHERE id = ${id}`
  return { id, ...(m as unknown as { status: string; error: string | null }) }
}
const photo = (width: number, height: number) => sharp({ create: { width, height, channels: 3, background: '#2a6' } }).jpeg().toBuffer()

it('makes a normal photo ready', async () => {
  const m = await process(await photo(2000, 1500))
  expect(m.status).toBe('ready')
  expect(files.has(`media/${m.id}/1080.webp`)).toBe(true)
})

it('refuses photos that would use up the memory, and damaged or unknown files', async () => {
  expect((await process(await photo(9000, 9000))).error).toMatch(/too large/)
  const good = await sharp(Buffer.from(Array.from({ length: 300 * 300 * 3 }, (_, i) => (i * 7919) % 256)), { raw: { width: 300, height: 300, channels: 3 } }).jpeg().toBuffer()
  expect((await process(good.subarray(0, good.length / 2))).error).toMatch(/damaged/)
  expect((await process(Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="5" height="5"/>'))).error).toMatch(/JPEG/)
})

it('does not load a file that is larger than allowed', async () => {
  const m = await process(Buffer.alloc(11 * 1024 * 1024))
  expect(m).toMatchObject({ status: 'failed', error: 'The file is too large' })
  expect(downloads).not.toContain(`${m.id}.jpg`)
  expect(files.has(`raw/${m.id}.jpg`)).toBe(false)
})

it('keeps to the daily upload limit even when many are asked for at once', async () => {
  const limit = dailyUploads('reader')
  const start = () => startUpload(reader, { id: randomUUID(), kind: 'image', rawKey: randomUUID(), contentType: 'image/jpeg', sizeBytes: 1 })
  const results = await Promise.allSettled(Array.from({ length: limit + 10 }, start))
  expect(results.filter((r) => r.status === 'fulfilled')).toHaveLength(limit)
  expect(results.find((r) => r.status === 'rejected')).toMatchObject({ reason: { status: 429 } })
})

it('keeps to the comment limit when comments are sent together, and counts a deletion once', async () => {
  const sent = await Promise.allSettled(Array.from({ length: 12 }, (_, i) => addComment(reader, article, `c${i}`)))
  const ok = sent.flatMap((r) => (r.status === 'fulfilled' ? [r.value] : []))
  expect(ok).toHaveLength(5)
  await Promise.allSettled(Array.from({ length: 6 }, () => deleteComment(reader, ok[0]!.id)))
  const [st] = await sql`SELECT comments::int AS n FROM app.article_stats WHERE article_id = ${article}`
  expect(st!.n).toBe(4)
})

it('hides the comments of an unpublished story', async () => {
  await sql`UPDATE app.articles SET status = 'unpublished' WHERE id = ${article}`
  expect((await listComments(article, { limit: 20 })).items).toEqual([])
  await sql`UPDATE app.articles SET status = 'live' WHERE id = ${article}`
  expect((await listComments(article, { limit: 20 })).items).toHaveLength(4)
})

it('an admin can block a reader and let them back in', async () => {
  const disabled = async () => (await sql`SELECT disabled_at IS NOT NULL AS d FROM app.profiles WHERE id = ${reader.id}`)[0]!.d
  await removeContributor(admin, reader.id)
  expect(await disabled()).toBe(true)
  await restoreUser(reader.id)
  expect(await disabled()).toBe(false)
  expect(bans).toEqual(['876000h', 'none'])
})

it('the hourly clean-up removes unfinished uploads and finishes lost account deletions', async () => {
  const old = randomUUID(), fresh = randomUUID()
  for (const [id, age] of [[old, '2 days'], [fresh, '1 hour']] as const) {
    files.set(`raw/${id}`, Buffer.from('x'))
    await sql`INSERT INTO app.media (id, owner_id, kind, raw_key, content_type, size_bytes, created_at) VALUES (${id}, ${other.id}, 'image', ${id}, 'image/jpeg', 1, now() - ${age}::interval)`
  }
  await sql`UPDATE app.profiles SET deleted_at = now() - interval '2 hours' WHERE id = ${reader.id}`
  await sweep()
  expect([files.has(`raw/${old}`), files.has(`raw/${fresh}`)]).toEqual([false, true])
  expect((await sql`SELECT id FROM app.media WHERE id = ANY(${[old, fresh]})`).map((r) => r.id)).toEqual([fresh])
  const [p] = await sql`SELECT email, full_name FROM app.profiles WHERE id = ${reader.id}`
  expect(p).toEqual({ email: null, full_name: 'Deleted user' })
})
