/** Small helpers for MP4 / MOV / 3GP files. They only read box headers, so no video tools are needed on the server. */

interface Box {
  type: string
  start: number // offset of the box header
  body: number // offset of the box content
  end: number
}

function boxes(b: Buffer, from: number, to: number): Box[] {
  const out: Box[] = []
  let p = from
  while (p + 8 <= to) {
    let size = b.readUInt32BE(p)
    let body = p + 8
    if (size === 1) {
      if (p + 16 > to) break
      size = Number(b.readBigUInt64BE(p + 8))
      body = p + 16
    } else if (size === 0) size = to - p // runs to the end of the file
    if (size < body - p || p + size > to) break
    out.push({ type: b.toString('latin1', p + 4, p + 8), start: p, body, end: p + size })
    p += size
  }
  return out
}

/** Length of the video in milliseconds, or null when the file does not say. */
export function mp4DurationMs(b: Buffer): number | null {
  const moov = boxes(b, 0, b.length).find((x) => x.type === 'moov')
  const mvhd = moov && boxes(b, moov.body, moov.end).find((x) => x.type === 'mvhd')
  if (!mvhd) return null
  const v1 = b[mvhd.body] === 1
  if (mvhd.body + (v1 ? 32 : 20) > mvhd.end) return null
  const scale = b.readUInt32BE(mvhd.body + (v1 ? 20 : 12))
  const units = v1 ? Number(b.readBigUInt64BE(mvhd.body + 24)) : b.readUInt32BE(mvhd.body + 16)
  return scale ? Math.round((units / scale) * 1000) : null
}

/**
 * Hides the extra-information boxes (phones write the GPS position there) by renaming them to `free`, which players skip.
 * Changes the buffer in place and keeps every offset, so the video itself is untouched.
 */
export function stripMp4Metadata(b: Buffer): void {
  const hide = (from: number, to: number) => {
    for (const x of boxes(b, from, to)) {
      if (x.type === 'udta' || x.type === 'meta') {
        b.write('free', x.start + 4, 'latin1')
        b.fill(0, x.body, x.end)
      } else if (x.type === 'trak') hide(x.body, x.end)
    }
  }
  for (const x of boxes(b, 0, b.length)) {
    if (x.type === 'moov') hide(x.body, x.end)
    else if (x.type === 'udta' || x.type === 'meta') hide(x.start, x.end)
  }
}
