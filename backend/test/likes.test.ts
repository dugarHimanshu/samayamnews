import { afterAll, beforeAll, expect, it } from 'vitest'
import { sqlClient as sql } from '../src/db/client.js'
import { flushLikes, likesChanged, recountLikes } from '../src/services/counters.js'
import { anyDistricts, cleanup, makeUser, TEST_SOURCE } from './helpers.js'

const users: string[] = []
const ids: string[] = []
const total = async (id: string) => (await sql`SELECT likes::int AS n, views::int AS v FROM app.article_stats WHERE article_id = ${id}`)[0]

beforeAll(async () => {
  for (let i = 0; i < 5; i++) users.push((await makeUser('reader')).id)
  const d = (await anyDistricts(1))[0]!
  for (const t of ['viral', 'quiet']) {
    const [a] = await sql`INSERT INTO app.articles (title, summary, body, language, category_id, state_id, district_id, author_name, source)
      VALUES (${t}, 's', 'b', 'te', (SELECT min(id) FROM app.categories), ${d.stateId}, ${d.id}, 'V', ${TEST_SOURCE}) RETURNING id`
    ids.push(a!.id)
  }
})
afterAll(() => cleanup(users))

it('recounts in one batch, creates missing totals and keeps the views', async () => {
  await sql`INSERT INTO app.article_stats (article_id, views, likes) VALUES (${ids[0]!}, 7, 99)`
  for (const u of users) {
    await sql`INSERT INTO app.likes (user_id, article_id) VALUES (${u}, ${ids[0]!})`
    likesChanged(ids[0]!)
  }
  await sql`INSERT INTO app.likes (user_id, article_id) VALUES (${users[0]!}, ${ids[1]!})`
  likesChanged(ids[1]!)
  await flushLikes()
  expect(await total(ids[0]!)).toEqual({ n: 5, v: 7 })
  expect((await total(ids[1]!))!.n).toBe(1)
})

it('goes down after unliking, and ignores stories that no longer exist', async () => {
  await sql`DELETE FROM app.likes WHERE article_id = ${ids[1]!}`
  likesChanged(ids[1]!)
  await flushLikes()
  expect((await total(ids[1]!))!.n).toBe(0)
  await recountLikes(['00000000-0000-4000-8000-000000000000'])
})
