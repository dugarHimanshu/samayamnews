import { describe, expect, it } from 'vitest'
import { mp4DurationMs, stripMp4Metadata } from '../src/lib/mp4.js'
import { posterRawKey } from '../src/services/storage.js'

const box = (type: string, ...body: Buffer[]) => {
  const b = Buffer.concat(body)
  const head = Buffer.alloc(8)
  head.writeUInt32BE(b.length + 8)
  head.write(type, 4, 'latin1')
  return Buffer.concat([head, b])
}
const mvhd = (scale: number, units: number) => {
  const b = Buffer.alloc(100)
  b.writeUInt32BE(scale, 12)
  b.writeUInt32BE(units, 16)
  return box('mvhd', b)
}
const gps = Buffer.from('+17.3850+078.4867/', 'latin1')
const file = (...moov: Buffer[]) => Buffer.concat([box('ftyp', Buffer.from('isom')), box('moov', ...moov), box('mdat', Buffer.from('frames'))])

describe('video files', () => {
  it('reads the length', () => {
    expect(mp4DurationMs(file(mvhd(600, 18_000)))).toBe(30_000)
    expect(mp4DurationMs(Buffer.from('not a video at all'))).toBeNull()
    expect(mp4DurationMs(Buffer.alloc(0))).toBeNull()
  })

  it('removes the GPS position and leaves the video itself alone', () => {
    const f = file(mvhd(1000, 12_000), box('udta', box('\xa9xyz', gps)), box('trak', box('tkhd', Buffer.from('keep')), box('udta', gps)))
    const size = f.length
    stripMp4Metadata(f)
    expect(f.includes(gps)).toBe(false)
    expect(f.length).toBe(size)
    expect(mp4DurationMs(f)).toBe(12_000)
    expect(f.includes(Buffer.from('keep'))).toBe(true)
    expect(f.includes(Buffer.from('frames'))).toBe(true)
  })

  it('survives a damaged file', () => {
    const f = Buffer.concat([Buffer.from([0xff, 0xff, 0xff, 0xff]), Buffer.from('moov'), Buffer.alloc(20)])
    expect(() => stripMp4Metadata(f)).not.toThrow()
  })

  it('keeps the cover photo next to its video', () => {
    expect(posterRawKey('user/abc.mp4')).toBe('user/abc-cover.jpg')
  })
})
