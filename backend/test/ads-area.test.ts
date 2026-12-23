import { beforeEach, describe, expect, it, vi } from 'vitest'

// Who sees which ad. Needs no database: the ads and places come from the lists below.
const places = [
  { id: 1, level: 'state', stateId: null, parentId: null },
  { id: 2, level: 'state', stateId: null, parentId: null },
  { id: 11, level: 'district', stateId: 1, parentId: 1 },
  { id: 12, level: 'district', stateId: 1, parentId: 1 },
  { id: 21, level: 'district', stateId: 2, parentId: 2 },
  { id: 22, level: 'district', stateId: 2, parentId: 2 },
]
let found: typeof places = []
let adRows: { ad: Record<string, unknown> }[] = []

vi.mock('../src/db/client.js', () => ({
  db: { select: () => ({ from: () => ({ where: async () => found }) }) },
  sqlClient: {},
}))
vi.mock('../src/lib/cache.js', async (original) => ({
  ...(await original<object>()),
  cached: async (key: string) => ({ rows: key === 'ref:locations' ? places : adRows }),
}))

const { normaliseTarget } = await import('../src/routes/admin.js')
const { adsForDistrict } = await import('../src/services/articles.js')

const area = (b: Parameters<typeof normaliseTarget>[0]) => {
  const wanted = b.targetScope === 'state' ? [b.targetStateId] : (b.targetDistrictIds ?? [b.targetDistrictId])
  found = places.filter((p) => wanted.includes(p.id))
  return normaliseTarget(b)
}
const seenIn = async (district?: number) => (await adsForDistrict(district)).map((r) => r.ad.sponsor)

beforeEach(async () => {
  adRows = [
    { ad: { sponsor: 'everywhere', ...(await area({ targetScope: 'all' })) } },
    { ad: { sponsor: 'state 1', ...(await area({ targetScope: 'state', targetStateId: 1 })) } },
    { ad: { sponsor: 'only 11', ...(await area({ targetScope: 'district', targetDistrictIds: [11] })) } },
    { ad: { sponsor: '11 and 21', ...(await area({ targetScope: 'district', targetDistrictIds: [11, 21, 21] })) } },
    // saved before several districts were possible
    { ad: { sponsor: 'older ad for 12', targetScope: 'district', targetStateId: 1, targetDistrictId: 12, targetDistrictIds: null } },
  ]
})

describe('ads by area', () => {
  it('shows each ad only in its own state or districts', async () => {
    expect(await seenIn(11)).toEqual(['everywhere', 'state 1', 'only 11', '11 and 21'])
    expect(await seenIn(12)).toEqual(['everywhere', 'state 1', 'older ad for 12'])
    expect(await seenIn(21)).toEqual(['everywhere', '11 and 21'])
    expect(await seenIn(22)).toEqual(['everywhere'])
    expect(await seenIn()).toEqual(['everywhere'])
  })

  it('still accepts the single district sent by older apps', async () => {
    expect(await area({ targetScope: 'district', targetDistrictId: 12 })).toMatchObject({ targetDistrictId: 12, targetDistrictIds: [12], targetStateId: 1 })
  })

  it('refuses an area without a place, or with the wrong kind of place', async () => {
    await expect(area({ targetScope: 'district', targetDistrictIds: [] })).rejects.toThrow('Choose a district')
    await expect(area({ targetScope: 'district', targetDistrictIds: [11, 1] })).rejects.toThrow('Unknown district')
    await expect(area({ targetScope: 'state' })).rejects.toThrow('Choose a state')
  })

  it('leaves the area alone when an ad is only paused', async () => {
    expect(await area({})).toEqual({})
  })
})
