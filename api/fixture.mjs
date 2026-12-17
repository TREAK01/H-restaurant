import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { server as createMock } from './mock.mjs'
export const covered = new Set()
export const server = () => createMock((key) => covered.add(key))
export async function fixture(t) {
  const app = server()
  await new Promise((resolve) => app.listen(0, '127.0.0.1', resolve))
  t.after(() => app.close())
  return async (path, method = 'GET', data, user = 'chef', status = 200, key = randomUUID()) => {
    const url = 'http://127.0.0.1:' + app.address().port + '/api/v1/' + path
    const r = await fetch(url, {
      method,
      body: JSON.stringify(data),
      headers: {
        Authorization: 'Bearer ' + user,
        'Content-Type': 'application/json',
        'Idempotency-Key': key,
      },
    })
    if (status === 204) {
      assert.equal(r.status, 204)
      return
    }
    const payload = await r.json()
    assert.equal(r.status, status, path + ' ' + JSON.stringify(payload))
    assert.equal(r.headers.get('x-request-id'), payload.meta?.request_id ?? payload.request_id)
    if (status === 201) assert.ok(r.headers.has('location'))
    return payload.data ?? payload
  }
}
