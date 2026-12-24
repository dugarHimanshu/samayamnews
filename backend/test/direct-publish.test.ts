import { randomUUID } from 'node:crypto'
import { SignJWT } from 'jose'
import request from 'supertest'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'
import { createApp } from '../src/app.js'
import { config } from '../src/config.js'
import { sqlClient as sql } from '../src/db/client.js'
import type { AuthUser, Role } from '../src/lib/auth.js'
import { anyDistricts, cleanup, makeUser, TEST_SOURCE } from './helpers.js'

// Client: editors and admins publish their own news at once; everyone else goes through review.
const app = createApp()
const users = {} as Record<Role, AuthUser>
let story: Record<string, unknown>
let slug: string

const token = (u: AuthUser) =>
  new SignJWT({ email: u.email })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(u.id)
    .setAudience('authenticated')
    .setExpirationTime('5m')
    .sign(new TextEncoder().encode(config.SUPABASE_JWT_SECRET))

const publish = async (role: Role, over: object = {}) =>
  request(app).post('/v1/editor/articles').set('authorization', `Bearer ${await token(users[role])}`).send({ ...story, requestId: randomUUID(), ...over })

const addMedia = async (status: string) => {
  const [m] = await sql`INSERT INTO app.media (owner_id, kind, raw_key, content_type, size_bytes, status, variants)
    VALUES (${users.editor.id}, 'image', 'test', 'image/jpeg', 1, ${status}, ${JSON.stringify({ '320': 'a', '640': 'b', '1080': 'c' })}::text::jsonb) RETURNING id`
  return m!.id as string
}

beforeAll(async () => {
  for (const role of ['reader', 'freelancer', 'employee', 'editor', 'admin'] as const) users[role] = await makeUser(role)
  const [d] = await anyDistricts(1)
  const [c] = await sql`SELECT id, slug FROM app.categories WHERE is_active ORDER BY id LIMIT 1`
  slug = c!.slug as string
  story = {
    title: 'అ'.repeat(70), summary: 'వార్త '.repeat(60).trim(), body: 'వార్త '.repeat(60).trim(), language: 'te',
    categoryId: c!.id, stateId: d!.stateId, districtId: d!.id, authorName: 'Vitest Editor', authorDesignation: 'reporter', source: TEST_SOURCE,
  }
})

afterAll(async () => {
  const ids = Object.values(users).map((u) => u.id)
  await sql`DELETE FROM app.articles WHERE published_by = ANY(${ids})`
  await sql`DELETE FROM app.submissions WHERE submitter_id = ANY(${ids})`
  await sql`DELETE FROM app.media WHERE owner_id = ANY(${ids})`
  await cleanup(ids)
})

describe('direct upload', () => {
  it.each(['editor', 'admin'] as const)('%s: the story is live at once in the feed and in its category', async (role) => {
    const { body } = await publish(role).then((r) => (expect(r.status).toBe(201), r))
    const [feed, category] = await Promise.all([
      request(app).get(`/v1/feed?district=${story.districtId}`).expect(200),
      request(app).get(`/v1/articles?category=${slug}`).expect(200),
    ])
    expect(feed.body.items.some((i: { article?: { id: string } }) => i.article?.id === body.articleId)).toBe(true)
    expect(category.body.items.some((a: { id: string }) => a.id === body.articleId)).toBe(true)
    const [kept] = await sql`SELECT s.status, s.submitter_id, a.published_by FROM app.articles a JOIN app.submissions s ON s.id = a.submission_id WHERE a.id = ${body.articleId}`
    expect(kept).toMatchObject({ status: 'published', submitter_id: users[role].id, published_by: users[role].id })
  })

  it.each(['reader', 'freelancer', 'employee'] as const)('%s is refused by the server', async (role) => {
    expect((await publish(role)).status).toBe(403)
    const [n] = await sql`SELECT count(*)::int AS n FROM app.articles WHERE published_by = ${users[role].id}`
    expect(n!.n).toBe(0)
  })

  it('needs a sign-in', async () => {
    await request(app).post('/v1/editor/articles').send({ ...story, requestId: randomUUID() }).expect(401)
  })

  it('reporters and correspondents still go to review', async () => {
    for (const role of ['employee', 'freelancer'] as const) {
      const res = await request(app).post('/v1/submissions').set('authorization', `Bearer ${await token(users[role])}`).send(story).expect(201)
      expect(res.body.status).toBe('pending')
    }
  })

  it('sending the same request twice, also at the same moment, publishes one story', async () => {
    const requestId = randomUUID()
    const all = [...(await Promise.all([publish('editor', { requestId }), publish('editor', { requestId })])), await publish('editor', { requestId })]
    expect(all.map((r) => r.status)).toEqual([201, 201, 201])
    expect(new Set(all.map((r) => r.body.articleId)).size).toBe(1)
  })

  it('explains what is wrong', async () => {
    expect((await publish('editor', { title: 'అ'.repeat(71) })).body.error.message).toMatch(/at most 70 characters/)
    expect((await publish('editor', { summary: 'అ'.repeat(401) })).body.error.message).toMatch(/at most 400 characters/)
    expect((await publish('editor', { categoryId: 32000 })).body.error.message).toMatch(/category/i)
    expect((await publish('editor', { coverMediaId: await addMedia('failed') })).body.error.message).toMatch(/choose another/)
    expect((await publish('editor', { coverMediaId: await addMedia('pending') })).body.error.message).toMatch(/still being prepared/)
    expect((await publish('editor', { coverMediaId: await addMedia('ready') })).status).toBe(201)
  })
})
