import { randomUUID } from 'node:crypto'
import { afterAll, beforeAll, expect, it, vi } from 'vitest'

// Real database, stand-in for file storage and sign-in accounts.
const removed: string[] = []
let failStorage = false
vi.mock('../src/services/storage.js', async (orig) => ({
  ...(await orig<object>()),
  supabaseAdmin: () => ({
    storage: {
      from: (bucket: string) => ({
        remove: async (keys: string[]) => {
          if (failStorage) return { error: { message: 'storage down' } }
          removed.push(...keys.map((k) => `${bucket}/${k}`))
          return { error: null }
        },
      }),
    },
    auth: { admin: { deleteUser: async () => ({ error: null }) } },
  }),
}))
const { sqlClient: sql } = await import('../src/db/client.js')
const { deleteAccount } = await import('../src/worker/handlers.js')
const { anyDistricts, cleanup, makeUser, TEST_SOURCE } = await import('./helpers.js')

let leaver: string, other: string, article: string, wishPhoto: string, storyPhoto: string
const count = async (table: string, col: string, id: string) =>
  (await sql`SELECT count(*)::int AS n FROM ${sql('app.' + table)} WHERE ${sql(col)} = ${id}`)[0]!.n

beforeAll(async () => {
  leaver = (await makeUser('freelancer')).id
  other = (await makeUser('reader')).id
  const d = (await anyDistricts(1))[0]!
  const photo = async (name: string) => {
    const id = randomUUID()
    await sql`INSERT INTO app.media (id, owner_id, kind, raw_key, content_type, size_bytes, status, variants)
      VALUES (${id}, ${leaver}, 'image', ${name}, 'image/jpeg', 1, 'ready', ${JSON.stringify({ '640': name + '/640.webp' })}::text::jsonb)`
    return id
  }
  wishPhoto = await photo('wish')
  storyPhoto = await photo('story')
  const story = sql`'t', 's', 'b', 'te', 1, ${d.stateId}, ${d.id}, 'Vitest', ${storyPhoto}, ${TEST_SOURCE}`
  const [s] = await sql`INSERT INTO app.submissions (submitter_id, title, summary, body, language, category_id, state_id, district_id, author_name, cover_media_id, source) VALUES (${leaver}, ${story}) RETURNING id`
  const [a] = await sql`INSERT INTO app.articles (submission_id, title, summary, body, language, category_id, state_id, district_id, author_name, cover_media_id, source) VALUES (${s!.id}, ${story}) RETURNING id`
  article = a!.id
  await sql`INSERT INTO app.comments (article_id, user_id, body) VALUES (${article}, ${leaver}, 'mine'), (${article}, ${leaver}, 'mine 2'), (${article}, ${other}, 'theirs')`
  await sql`INSERT INTO app.comments (article_id, user_id, body, deleted_at) VALUES (${article}, ${leaver}, 'already gone', now())`
  await sql`INSERT INTO app.likes (article_id, user_id) VALUES (${article}, ${leaver}), (${article}, ${other})`
  await sql`INSERT INTO app.article_stats (article_id, comments, likes) VALUES (${article}, 3, 2)`
  for (const u of [leaver, other])
    await sql`INSERT INTO app.wishes (kind, recipient_name, message, from_names, submitted_by, photo_media_id) VALUES ('birthday', 'Ravi', 'hi', 'Me', ${u}, ${u === leaver ? wishPhoto : null})`
  await sql`INSERT INTO app.contributor_applications (user_id, requested_role, full_name, mobile, email, address, district_id) VALUES (${leaver}, 'freelancer', 'Name', '9000000000', 'a@b.c', 'Home', ${d.id})`
})

afterAll(async () => {
  await sql`DELETE FROM app.articles WHERE id = ${article}`
  await sql`DELETE FROM app.submissions WHERE submitter_id = ${leaver}`
  await sql`DELETE FROM app.media WHERE owner_id = ${leaver}`
  await cleanup([leaver, other])
})

it('fails the job when storage is down, so it is retried', async () => {
  failStorage = true
  await expect(deleteAccount({ userId: leaver })).rejects.toThrow('storage down')
  expect(await count('media', 'id', wishPhoto)).toBe(1)
  failStorage = false
})

it('removes personal content on the retry and keeps the news record', async () => {
  await deleteAccount({ userId: leaver })
  expect(await count('comments', 'user_id', leaver)).toBe(0)
  expect(await count('wishes', 'submitted_by', leaver)).toBe(0)
  expect(await count('contributor_applications', 'user_id', leaver)).toBe(0)
  expect(await count('media', 'id', wishPhoto)).toBe(0)
  expect(removed.sort()).toEqual(['media/wish/640.webp', 'raw/wish'])
  const [st] = await sql`SELECT comments::int AS n, likes::int AS l FROM app.article_stats WHERE article_id = ${article}`
  expect(st).toEqual({ n: 1, l: 1 })
  const [p] = await sql`SELECT email, full_name FROM app.profiles WHERE id = ${leaver}`
  expect(p).toMatchObject({ email: null, full_name: 'Deleted user' })
  // Kept: the story, its photo, and everyone else's content.
  expect(await count('articles', 'id', article)).toBe(1)
  expect(await count('submissions', 'submitter_id', leaver)).toBe(1)
  expect(await count('media', 'id', storyPhoto)).toBe(1)
  expect(await count('comments', 'user_id', other)).toBe(1)
  expect(await count('wishes', 'submitted_by', other)).toBe(1)
})
