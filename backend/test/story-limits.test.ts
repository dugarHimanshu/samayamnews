import { describe, expect, it, vi } from 'vitest'
import { z } from 'zod'

// Client's limits: headline 70, description 400. Needs no database.
let stored: Record<string, unknown> = {}
const transaction = vi.fn(async () => {
  throw new Error('reached the database')
})
vi.mock('../src/db/client.js', () => ({
  db: { select: () => ({ from: () => ({ where: () => ({ limit: async () => [stored] }) }) }), transaction },
  sqlClient: {},
}))
const { errorHandler } = await import('../src/lib/errors.js')
const { publishSubmission, storyFields } = await import('../src/services/newsroom.js')

const story = {
  title: 'అ'.repeat(70), summary: 'అ'.repeat(400), body: 'అ'.repeat(400), language: 'te',
  categoryId: 1, stateId: 1, districtId: 1, authorName: 'Ravi',
}

describe('story limits', () => {
  it('accepts exactly 70 and 400 characters', () => {
    expect(storyFields.safeParse(story).success).toBe(true)
  })

  it.each([['title', 71], ['summary', 401], ['body', 401]])('refuses a %s of %i, when sent and when edited', (field, n) => {
    const over = { [field]: 'అ'.repeat(n) }
    const sent = storyFields.safeParse({ ...story, ...over })
    expect(sent.success).toBe(false)
    expect(sent.error?.issues[0]?.message).toMatch(/at most (70|400) characters/)
    expect(storyFields.partial().safeParse(over).success).toBe(false)
  })

  it.each([['title', 71], ['summary', 401], ['body', 401]])('does not publish an older stored story with a %s of %i', async (field, n) => {
    stored = { ...story, [field]: 'అ'.repeat(n) }
    const go = (edits?: object) => publishSubmission({ id: 'e', role: 'editor' } as never, 's', { version: 1, isBreaking: false, edits })
    await expect(go()).rejects.toThrow(/at most (70|400) characters/)
    expect(transaction).not.toHaveBeenCalled()
  })

  it('lets a story within the limits go on to be published', async () => {
    stored = story
    await expect(publishSubmission({ id: 'e', role: 'editor' } as never, 's', { version: 1, isBreaking: false })).rejects.toThrow('reached the database')
  })

  it('tells the person why, also inside an edit', () => {
    const { error } = z.object({ edits: storyFields.partial() }).safeParse({ edits: { title: 'అ'.repeat(71) } })
    const json = vi.fn()
    const res = { locals: {}, headersSent: false, status: () => res, json, getHeader: () => undefined }
    errorHandler(error as never, { id: 'r' } as never, res as never, (() => {}) as never)
    expect(json.mock.calls[0]![0].error.message).toBe('The headline can be at most 70 characters. Please shorten it.')
  })
})
