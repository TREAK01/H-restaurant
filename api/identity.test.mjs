import test from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { simulation } from './mock.mjs'
import { photos, checksum, sample } from './photos.mjs'
import { covered } from './fixture.mjs'

async function pair(t) {
  const sim = simulation((k) => covered.add(k))
  async function open(app) {
    await new Promise((resolve) => app.listen(0, '127.0.0.1', resolve))
    t.after(() => app.close())
    const url = 'http://127.0.0.1:' + app.address().port
    const session = {}
    return async (
      path,
      body,
      method = body ? 'POST' : 'GET',
      status = 200,
      token,
      key = randomUUID(),
    ) => {
      const response = await fetch(url + path, {
        method,
        body: body ? JSON.stringify(body) : undefined,
        headers: {
          ...session,
          'Idempotency-Key': key,
          'Content-Type': 'application/json',
          ...(token ? { Authorization: 'Bearer ' + token } : {}),
        },
      })
      const payload = response.status === 204 ? {} : await response.json()
      assert.equal(response.status, status, path + ' ' + JSON.stringify(payload))
      if (response.headers.has('set-cookie')) {
        session.Cookie = response.headers.get('set-cookie').split(';')[0]
        session['X-CSRF-Token'] = payload.data.csrf_token
      }
      return payload.data ?? payload
    }
  }
  const raw = await open(sim.admin())
  const mobile = await open(sim.phone)
  const admin = (path, ...rest) => raw('/admin/api/v1/' + path, ...rest)
  const phone = (path, ...rest) => mobile('/api/v1/' + path, ...rest)
  await raw('/api/v1/members', null, 'GET', 404, 'chef')
  await mobile('/admin/api/v1/accounts', null, 'GET', 404, 'chef')
  await admin('accounts', null, 'GET', 401, 'chef')
  await admin('sessions', { login_name: 'fixture', password: sim.password })
  return { admin, phone }
}

test('独立管理入口、邀请码单次显示、注册换机、续期和设备停用', async (t) => {
  const { admin, phone } = await pair(t)
  assert.equal((await phone('connection')).family_id, 'mock-family')
  const key = randomUUID()
  const issued = await admin('codes', { purpose: 'register' }, 'POST', 201, null, key)
  assert.ok(!(await admin('codes', { purpose: 'register' }, 'POST', 201, null, key)).code)
  const input = { nickname: '新成员', device_label: '手机一', code: issued.code }
  const op = randomUUID()
  const old = await phone('registrations', input, 'POST', 201, null, op)
  await phone('registrations', input, 'POST', 409, null, op)
  await phone('registrations', input, 'POST', 400)
  const expires = await phone('sessions/current/renewals', null, 'POST', 200, old.session_token)
  assert.equal(
    (await phone('me', null, 'GET', 200, old.session_token)).session_expires_at,
    expires.expires_at,
  )
  await phone('me/channels/sample', { endpoint_secret: 'demo' }, 'PUT', 200, old.session_token)
  const account = async () => (await admin('accounts')).find((a) => a.member_id === old.member_id)
  const a = await account()
  const replacement = await admin(
    'codes',
    { purpose: 'replace', account_id: a.id, expected_version: a.version },
    'POST',
    201,
  )
  const next = await phone(
    'replacements',
    { code: replacement.code, device_label: '手机二' },
    'POST',
    201,
  )
  assert.equal(next.member_id, old.member_id)
  await phone('me', null, 'GET', 401, old.session_token)
  const current = await account()
  await admin(
    'bindings/' + current.binding_id + '/revocations',
    { expected_version: current.binding_version },
    'POST',
    204,
  )
  await phone('me', null, 'GET', 401, next.session_token)
  await admin(
    'accounts/' + a.id,
    { expected_version: (await account()).version, status: 'disabled' },
    'PATCH',
  )
  const unused = await admin('codes', { purpose: 'register' }, 'POST', 201)
  await admin('codes/' + unused.code_id + '/revocations', { expected_version: 1 }, 'POST', 204)
  assert.ok((await admin('codes')).every((c) => !c.secret && !c.code))
  await phone('registrations', { ...input, code: unused.code }, 'POST', 400)
  await admin('sessions/current/revocations', undefined, 'POST', 204)
  await admin('accounts', null, 'GET', 401)
})
test('系统设置与恢复核对，已撤销设备不能保留，其他设备逐台确认', async (t) => {
  const { phone, admin } = await pair(t)
  const settings = await admin('settings')
  await admin('settings', { expected_version: settings.version, purchase_photo_months: 6 }, 'PATCH')
  assert.equal((await admin('settings')).purchase_photo_months, 6)
  const prefix = 'restores/snapshot/'
  await phone('bindings/current/revocations', undefined, 'POST', 204, 'guest')
  const rows = await admin(prefix + 'bindings')
  assert.equal(rows.find((r) => r.binding_id === 'mock-guest').eligible, false)
  const keep = { decision: 'keep', expected_version: 1 }
  await admin(prefix + 'bindings/mock-guest', keep, 'PUT', 409)
  const result = await admin(prefix + 'bindings/mock-chef', keep, 'PUT')
  const done = await admin(prefix + 'confirmations', { expected_version: result.version })
  assert.deepEqual(done, { kept: 1, rebind: 1 })
  await phone('me', null, 'GET', 200, 'chef')
  await phone('me', null, 'GET', 401, 'guest')
})

test('实拍期限只作用于新挂接，月末按目标月末计算', () => {
  const state = {
    settings: { purchase_photo_months: 12 },
    files: [],
    photos: [],
    meals: [{ id: 'm', state: 'open' }],
  }
  function attach() {
    const file = photos(state, 'chef', 'post', 'files', { checksum: checksum(sample) })
    return photos(
      state,
      'chef',
      'post',
      'meals/m/photos',
      { file_id: file.file_id },
      '2026-08-31T02:00:00Z',
    )
  }
  const old = attach()
  state.settings.purchase_photo_months = 6
  const fresh = attach()
  assert.equal(fresh.expires_at, '2027-02-28T02:00:00.000Z')
  assert.equal(old.expires_at, '2027-08-31T02:00:00.000Z')
})
