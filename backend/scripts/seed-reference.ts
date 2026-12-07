/** Categories and default runtime config. Safe to re-run. */
import postgres from 'postgres'
import 'dotenv/config'

// The client's category list (Dec 2026), in their order. "All News", "Telangana",
// "Andhra Pradesh" and "Unread" are tiles the app adds itself (they filter news,
// they are not categories a reporter files under).
const active = [
  { id: 2, slug: 'politics', name_en: 'Politics', name_te: 'రాజకీయాలు', name_hi: 'राजनीति' },
  { id: 7, slug: 'movies', name_en: 'Movies', name_te: 'సినిమాలు', name_hi: 'सिनेमा' },
  { id: 6, slug: 'sports', name_en: 'Sports', name_te: 'క్రీడలు', name_hi: 'खेल' },
  { id: 5, slug: 'business', name_en: 'Business', name_te: 'వ్యాపారం', name_hi: 'व्यापार' },
  { id: 3, slug: 'national', name_en: 'National News', name_te: 'జాతీయ వార్తలు', name_hi: 'राष्ट्रीय समाचार' },
  { id: 4, slug: 'world', name_en: 'World News', name_te: 'ప్రపంచ వార్తలు', name_hi: 'विश्व समाचार' },
  { id: 15, slug: 'devotional', name_en: 'Devotional', name_te: 'భక్తి', name_hi: 'भक्ति' },
  { id: 13, slug: 'weather', name_en: 'Weather', name_te: 'వాతావరణం', name_hi: 'मौसम' },
  { id: 16, slug: 'tg-excise', name_en: 'Telangana Excise Department', name_te: 'తెలంగాణ ఎక్సైజ్ శాఖ', name_hi: 'तेलंगाना आबकारी विभाग' },
  { id: 17, slug: 'tg-revenue', name_en: 'Telangana Revenue Department', name_te: 'తెలంగాణ రెవెన్యూ శాఖ', name_hi: 'तेलंगाना राजस्व विभाग' },
  { id: 18, slug: 'tg-police', name_en: 'Telangana Police Department', name_te: 'తెలంగాణ పోలీస్ శాఖ', name_hi: 'तेलंगाना पुलिस विभाग' },
  { id: 19, slug: 'real-estate', name_en: 'Real Estate', name_te: 'రియల్ ఎస్టేట్', name_hi: 'रियल एस्टेट' },
  { id: 20, slug: 'houses', name_en: 'Houses', name_te: 'ఇండ్లు', name_hi: 'मकान' },
  { id: 21, slug: 'lands-plots', name_en: 'Lands / Plots', name_te: 'భూములు / ప్లాట్లు', name_hi: 'ज़मीन / प्लॉट' },
  { id: 22, slug: 'jobs', name_en: 'Job Opportunities', name_te: 'ఉద్యోగ అవకాశాలు', name_hi: 'नौकरी के अवसर' },
]
// Retired: no longer listed or filed under, kept so older stories keep their label.
const retired = [
  { id: 1, slug: 'local', name_en: 'Local', name_te: 'స్థానికం', name_hi: 'स्थानीय' },
  { id: 8, slug: 'technology', name_en: 'Technology', name_te: 'సాంకేతికం', name_hi: 'प्रौद्योगिकी' },
  { id: 9, slug: 'health', name_en: 'Health', name_te: 'ఆరోగ్యం', name_hi: 'स्वास्थ्य' },
  { id: 10, slug: 'education', name_en: 'Education', name_te: 'విద్య', name_hi: 'शिक्षा' },
  { id: 11, slug: 'crime', name_en: 'Crime', name_te: 'నేరాలు', name_hi: 'अपराध' },
  { id: 12, slug: 'agriculture', name_en: 'Agriculture', name_te: 'వ్యవసాయం', name_hi: 'कृषि' },
  { id: 14, slug: 'other', name_en: 'Other', name_te: 'ఇతరాలు', name_hi: 'अन्य' },
]
const categories = [
  ...active.map((c, i) => ({ ...c, sort_order: i, is_active: true })),
  ...retired.map((c, i) => ({ ...c, sort_order: 100 + i, is_active: false })),
]

const config = [
  { key: 'feed', value: { adEvery: 5, magazineEvery: 10, magazineOffset: 3, districtWindowHours: 48, adsEnabled: true } },
  { key: 'app', value: { minVersion: '1.0.0', pushEnabled: false } },
]

const sql = postgres(process.env.DATABASE_URL!, { max: 1, prepare: false })
await sql`
  INSERT INTO app.categories ${sql(categories)}
  ON CONFLICT (id) DO UPDATE SET slug = EXCLUDED.slug, name_en = EXCLUDED.name_en, name_te = EXCLUDED.name_te,
    name_hi = EXCLUDED.name_hi, sort_order = EXCLUDED.sort_order, is_active = EXCLUDED.is_active`
for (const c of config) {
  await sql`INSERT INTO app.app_config (key, value) VALUES (${c.key}, ${sql.json(c.value)}) ON CONFLICT (key) DO NOTHING`
}
await sql.end()
console.log(`Seeded ${active.length} active and ${retired.length} retired categories and default config.`)
