import { createHash } from 'node:crypto'
import { check, now } from './common.mjs'

// 仅联调用已知的 1×1 测试图，不尝试解析任意用户图片。
export const sample = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  'base64',
)
export const checksum = (bytes) => createHash('sha256').update(bytes).digest('hex')
export function photos(s, user, method, path, body, clock = now) {
  const [kind, id, op] = path.split('/')
  if (kind === 'files' && !id) {
    check(body.checksum === checksum(sample), 415, 'UNSUPPORTED_MEDIA')
    const file_id = 'f' + (s.files.length + 1)
    const file = {
      file_id,
      checksum: body.checksum,
      size_bytes: sample.length,
      storage_state: 'staged',
    }
    s.files.push({ ...file, owner: user })
    return file
  }
  if (kind === 'files') {
    const file = s.files.find((f) => f.file_id === id)
    check(file, 404, 'RESOURCE_NOT_FOUND')
    if (file.storage_state === 'staged')
      check(file.owner === user && !op, 404, 'RESOURCE_NOT_FOUND')
    else
      check(
        s.members?.some((m) => m.file_id === id) ||
          s.revisions?.some((r) => r.file_id === id) ||
          s.photos.some((p) => p.file_id === id && Date.parse(p.expires_at) > Date.parse(clock)),
        410,
        'PHOTO_EXPIRED',
      )
    if (op === 'content') return sample
    const { owner, ...metadata } = file
    return metadata
  }
  const meal = s.meals.find((m) => m.id === id)
  check(meal, 404, 'RESOURCE_NOT_FOUND')
  if (method === 'get')
    return s.photos.filter((p) => p.meal_id === id && Date.parse(p.expires_at) > Date.parse(clock))
  check(!['expired', 'ended'].includes(meal.state), 409, 'MEAL_CLOSED')
  if (body.item_id)
    check(
      s.items.some((i) => i.id === body.item_id && i.meal_id === id),
      422,
      'INVALID_FIELD',
    )
  const file = s.files.find((f) => f.file_id === body.file_id && f.owner === user)
  check(file && file.storage_state === 'staged', 409, 'FILE_NOT_STAGED')
  file.storage_state = 'ready'
  const expiry = new Date(clock)
  const date = expiry.getUTCDate()
  expiry.setUTCDate(1)
  expiry.setUTCMonth(expiry.getUTCMonth() + (s.settings?.purchase_photo_months ?? 12))
  const last = new Date(expiry)
  last.setUTCMonth(last.getUTCMonth() + 1, 0)
  expiry.setUTCDate(Math.min(date, last.getUTCDate()))
  const photo = {
    ...body,
    id: 'ph' + s.photos.length,
    meal_id: id,
    uploader_id: user,
    expires_at: expiry.toISOString(),
  }
  s.photos.push(photo)
  return photo
}
