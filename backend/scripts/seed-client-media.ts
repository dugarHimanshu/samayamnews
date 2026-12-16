/**
 * Puts the client's own magazine and demo ad in the app, replacing the sample (DEMO) ones.
 *
 *   npx tsx scripts/seed-client-media.ts --pdf <magazine.pdf> --cover <cover.png> --ad <a.jpg> --ad <b.jpg> --ad-every 3
 *
 * Every flag is optional. Re-running replaces the previous client magazine / demo ad.
 */
import { readFile } from 'node:fs/promises'
import postgres from 'postgres'
import sharp from 'sharp'
import 'dotenv/config'
import { MEDIA_BUCKET, mediaUrl, supabaseAdmin } from '../src/services/storage.js'

const arg = (name: string) => {
  const i = process.argv.indexOf(`--${name}`)
  return i > 0 ? process.argv[i + 1] : undefined
}
const sql = postgres(process.env.DATABASE_URL!, { max: 1, prepare: false })
const storage = supabaseAdmin().storage

async function put(key: string, body: Buffer, contentType: string) {
  // Retry: large uploads sometimes drop on a flaky connection (EPIPE).
  for (let attempt = 1; ; attempt++) {
    try {
      const up = await storage.from(MEDIA_BUCKET).upload(key, body, { contentType, upsert: true, cacheControl: '86400' })
      if (up.error) throw up.error
      return mediaUrl(key)
    } catch (e) {
      if (attempt >= 5) throw e
      console.log(`upload ${key} failed (${(e as Error).message}), retrying...`)
      await new Promise((r) => setTimeout(r, 1500 * attempt))
    }
  }
}

/** WebP variants through the same pipeline as uploads; returns the media id. */
async function imageMedia(path: string): Promise<string> {
  const input = await readFile(path)
  const meta = await sharp(input).metadata()
  const [row] = await sql`
    INSERT INTO app.media (kind, raw_key, content_type, size_bytes, status)
    VALUES ('image', 'client-seed', 'image/jpeg', ${input.length}, 'pending') RETURNING id`
  const id = row!.id as string
  const variants: Record<string, string> = {}
  for (const width of [320, 640, 1080]) {
    const out = await sharp(input).rotate().resize({ width, withoutEnlargement: true }).webp({ quality: 82 }).toBuffer()
    const key = `${id}/${width}.webp`
    await put(key, out, 'image/webp')
    variants[String(width)] = key
  }
  await sql`UPDATE app.media SET status = 'ready', variants = ${sql.json(variants)}, width = ${meta.width ?? null}, height = ${meta.height ?? null} WHERE id = ${id}`
  return id
}

const pdf = arg('pdf')
if (pdf) {
  const pdfUrl = await put('magazines/madhura-smruthulu-2026-07.pdf', await readFile(pdf), 'application/pdf')
  const coverPath = arg('cover')
  const coverMediaId = coverPath ? await imageMedia(coverPath) : null
  await sql`UPDATE app.magazines SET is_published = false WHERE category LIKE 'Demo:%' OR title = 'మధురస్మృతులు'`
  await sql`
    INSERT INTO app.magazines (title, subtitle, issue, category, cover_media_id, pdf_url, page_count, is_published, published_at)
    VALUES ('మధురస్మృతులు', 'మాసపత్రిక · ప్రత్యేక అనుబంధం', 'జులై 2026', 'మాసపత్రిక', ${coverMediaId}, ${pdfUrl}, 24, true, now())`
  console.log(`Magazine published: ${pdfUrl}`)
}

// --ad can be given several times: they replace EVERY other ad and rotate in the given order.
const adPaths = process.argv.flatMap((v, i) => (v === '--ad' && process.argv[i + 1] ? [process.argv[i + 1]!] : []))
if (adPaths.length) {
  const ids: string[] = []
  for (const p of adPaths) ids.push(await imageMedia(p))
  await sql`UPDATE app.ads SET is_active = false WHERE is_active`
  // No headline: the app shows the picture on its own, as the client's artwork.
  // Higher weight comes first in the rotation, so the first --ad shows first.
  for (const [i, id] of ids.entries()) {
    await sql`
      INSERT INTO app.ads (sponsor, headline, tag, image_media_id, weight, is_active, target_scope)
      VALUES ('Samayam', '', 'CLIENT AD', ${id}, ${ids.length - i}, true, 'all')`
  }
  console.log(`${ids.length} client ads published; all other ads switched off.`)
}

const adEvery = arg('ad-every')
if (adEvery) {
  await sql`
    INSERT INTO app.app_config (key, value) VALUES ('feed', ${sql.json({ adEvery: Number(adEvery) })})
    ON CONFLICT (key) DO UPDATE SET value = app.app_config.value || ${sql.json({ adEvery: Number(adEvery) })}`
  console.log(`Feed: an ad after every ${adEvery} stories.`)
}

await sql.end()
process.exit(0)
