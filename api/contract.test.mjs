import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'
import SwaggerParser from '@apidevtools/swagger-parser'
import { server } from './mock.mjs'
import { spec } from './contract.mjs'
import { Refresh, reconcile } from './client.mjs'

test('生成物、OpenAPI 结构与管理端隔离', async () => {
  const json = JSON.parse(readFileSync(new URL('openapi.json', import.meta.url)))
  assert.deepEqual(json, spec)
  await SwaggerParser.validate(json)
  for (const [path, methods] of Object.entries(spec.paths)) {
    for (const op of Object.values(methods)) {
      if (op.security.length)
        assert.equal('AdminCookie' in op.security[0], path.startsWith('/admin/'))
    }
  }
})
async function fixture(t) {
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
    const payload = await r.json()
    assert.equal(r.status, status, path + ' ' + JSON.stringify(payload))
    assert.equal(r.headers.get('x-request-id'), payload.meta?.request_id ?? payload.request_id)
    if (status === 201) assert.ok(r.headers.has('location'))
    return payload.data ?? payload
  }
}
const dish = { recipe_id: 'rice', revision_id: 'rice1' }
const vote = (n) => ({ expected_version: 0, votes: [{ ...dish, half_units: n }] })
const votes = 'meals/lunch/my-votes',
  confirm = 'meals/lunch/confirmations'
test('多人点餐、去重、角色、确认、采购、开饭及撤销', async (t) => {
  const req = await fixture(t)
  const key = randomUUID()
  await Promise.all([
    req(votes, 'PUT', vote(2), 'chef', 200, key),
    req(votes, 'PUT', vote(3), 'guest'),
  ])
  await req(votes, 'PUT', vote(2), 'chef', 200, key)
  assert.equal((await req(votes, 'PUT', vote(4), 'chef', 409, key)).code, 'IDEMPOTENCY_MISMATCH')
  assert.equal((await req('meals/lunch')).votes.length, 2)
  const body = { expected_version: 3, dishes: [dish] }
  await req(confirm, 'POST', body, 'guest', 403)
  const k = randomUUID()
  await req(confirm, 'POST', body, 'chef', 201, k)
  await req(confirm, 'POST', body, 'chef', 201, k)
  await req(confirm, 'POST', body, 'chef', 409)
  assert.equal((await req('meals/lunch/menus')).length, 1)
  const items = await req('items')
  assert.equal(items.length, 1)
  const i = items[0]
  assert.equal(i.stage, 'confirmed')
  assert.equal(i.amount_scaled, 187500)
  const purchase = { expected_version: i.version, action: 'buy', demand_id: i.demand_id }
  const p = 'items/' + i.id + '/purchases'
  assert.equal((await req(p, 'POST', purchase, 'guest', 201)).buyer_id, 'guest')
  await req(p, 'POST', purchase, 'chef', 409)
  const start = 'meals/lunch/services'
  await req(start, 'POST', { expected_version: 4 }, 'chef', 409)
  await req(start, 'POST', { expected_version: 4, confirm_impact: true }, 'chef', 201)
  assert.equal((await req('meals/breakfast')).state, 'ended')
  await req('meals/lunch/service-cancellations', 'POST', { expected_version: 5 })
  assert.equal((await req('meals/breakfast')).state, 'serving')
  await req(start, 'POST', { expected_version: 6, confirm_impact: true }, 'chef', 201)
  await req('meals/lunch/endings', 'POST', { expected_version: 7, confirmed: true }, 'guest')
  assert.equal((await req('items')).length, 0)
  assert.equal((await req('me/messages')).length, 4)
})
test('校验半份和未知字段，离席仅删除本人投票', async (t) => {
  const req = await fixture(t)
  for (const bad of [vote(1.5), vote(0), { ...vote(2), member_id: 'guest' }])
    await req(votes, 'PUT', bad, 'chef', 422)
  await req(votes, 'PUT', vote(1))
  await req(votes, 'PUT', vote(2), 'guest')
  const path = 'meals/lunch/attendance',
    away = { planned: 'pending', expected_version: 1 }
  await req(path, 'PUT', away, 'chef', 409)
  assert.equal((await req('meals/lunch')).votes.length, 2)
  const m = await req(path, 'PUT', { ...away, confirm_removal: true })
  assert.deepEqual(
    m.votes.map((x) => x.member_id),
    ['guest'],
  )
})
test('全家查看忌口、仅改本人', async (t) => {
  const req = await fixture(t)
  await req('me/diets', 'PUT', { expected_version: 1, keywords: ['香菜'] }, 'guest')
  assert.deepEqual(
    (await req('members')).map((x) => x.keywords),
    [[], ['香菜']],
  )
  await req('members', 'GET', undefined, 'bad', 401)
})
test('立即生效、过期预览被拒、禁止复活已归档餐', async (t) => {
  const req = await fixture(t)
  const settings = {
    expected_version: 1,
    lunch_to_dinner_min: 600,
    dinner_to_breakfast_min: 660,
    auto_end: true,
    end_on_next: true,
  }
  const preview = () => req('schedule/previews', 'POST', settings)
  const old = await preview()
  assert.deepEqual(
    old.affected.map((x) => x.to_state),
    ['ended', 'expired'],
  )
  assert.equal((await req('meals/lunch')).state, 'open')
  await req(votes, 'PUT', vote(2))
  const save = (preview_id) => ({ ...settings, preview_id, confirmed: true })
  await req('schedule', 'PUT', save(old.preview_id), 'chef', 409)
  const next = await preview()
  await req('schedule', 'PUT', { ...save(next.preview_id), confirmed: false }, 'chef', 422)
  await req('schedule', 'PUT', save(next.preview_id))
  await req(votes, 'PUT', vote(1), 'guest', 409)
  Object.assign(settings, {
    expected_version: 2,
    lunch_to_dinner_min: 720,
    dinner_to_breakfast_min: 1080,
  })
  await req('schedule', 'PUT', save((await preview()).preview_id))
  assert.equal((await req('meals/lunch')).state, 'expired')
})
test('普通任务可由其他成员完成和重新打开', async (t) => {
  const req = await fixture(t)
  const task = await req('tasks', 'POST', { title: '浇花' }, 'guest', 201)
  await req('tasks/' + task.id, 'PUT', { expected_version: 1, state: 'done' })
  await req('tasks/' + task.id, 'PUT', { expected_version: 2, state: 'open' }, 'guest')
  assert.equal((await req('hall')).tasks[0].version, 3)
})
test('前台降级、事件合并及切页隔离', () => {
  const r = new Refresh()
  const a = r.change('meal', { wss: false }, 0)
  assert.equal(r.tick(30000), undefined)
  r.event(true)
  const b = r.finish(a).again
  r.finish(b)
  assert.equal(r.tick(59999), undefined)
  const late = r.tick(60000)
  const current = r.change('hall', {}, 61000)
  assert.equal(r.finish(late).apply, false)
  r.finish(current)
  assert.equal(r.tick(99999), undefined)
  assert.equal(r.change('hall', { foreground: false, wss: false }, 100000), undefined)
  assert.equal(r.tick(140000), undefined)
})
test('离线草稿与发送结果未知分开处理', () => {
  const local = { restore_epoch: 'a', family: 'a', binding: 'b', member: 'm', meal: 'lunch', version: 3 }
  const current = { ...local, online: true, state: 'open', planned: 'home' }
  for (const [patch, expected] of [
    [{}, 'await-submit'],
    [{ state: 'expired' }, 'choose-meal'],
    [{ binding: 'c' }, 'isolate'],
    [{ version: 4 }, 'compare'],
    [{ planned: 'pending' }, 'confirm-home'],
  ]) {
    assert.equal(reconcile(local, { ...current, ...patch }), expected)
  }
  assert.equal(reconcile({ ...local, sent: true }, current), 'check-original-key')
  assert.equal(reconcile({ ...local, sent: true }, { ...current, restore_epoch: 'b' }), 'manual-check')
})

import { sample, checksum, photos } from './photos.mjs'
test('实拍分步传输、校验、幂等挂接和上传人隔离', async (t) => {
  const app = server()
  await new Promise((resolve) => app.listen(0, '127.0.0.1', resolve))
  t.after(() => app.close())
  const root = 'http://127.0.0.1:' + app.address().port + '/api/v1/'
  const send = (path, user, body, key = randomUUID(), digest = checksum(sample)) =>
    fetch(root + path, {
      method: body ? 'POST' : 'GET',
      headers: {
        Authorization: 'Bearer ' + user,
        'Idempotency-Key': key,
        'Content-Type': Buffer.isBuffer(body) ? 'application/octet-stream' : 'application/json',
        'X-Content-SHA256': digest,
      },
      body: Buffer.isBuffer(body) ? body : JSON.stringify(body),
    })
  assert.equal((await send('files', 'guest', sample, randomUUID(), '0'.repeat(64))).status, 422)
  const path = 'meals/lunch/photos'
  for (const user of ['chef', 'guest']) {
    const resp = await send('files', user, sample)
    assert.equal(resp.status, 201)
    const { file_id } = (await resp.json()).data
    const key = randomUUID()
    if (user === 'chef') assert.equal((await send(path, 'guest', { file_id })).status, 409)
    for (let i = 0; i < 2; i++) assert.equal((await send(path, user, { file_id }, key)).status, 201)
    const raw = await send('files/' + file_id + '/content', user)
    assert.deepEqual(Buffer.from(await raw.arrayBuffer()), sample)
  }
  assert.deepEqual(
    (await (await send(path, 'guest')).json()).data.map((p) => p.uploader_id),
    ['chef', 'guest'],
  )
})
test('到期瞬间拒绝原件、移除列表记录', () => {
  const s = {
    files: [{ file_id: 'f', storage_state: 'ready' }],
    photos: [{ file_id: 'f', meal_id: 'm', expires_at: '2026-12-17T03:30:00Z' }],
    meals: [{ id: 'm' }],
  }
  assert.throws(() => photos(s, 'chef', 'get', 'files/f/content'), { status: 410 })
  assert.deepEqual(photos(s, 'chef', 'get', 'meals/m/photos'), [])
})

test('未模拟的接口明确报错，本机管理入口隔离', async (t) => {
  const req = await fixture(t)
  await req('slots', 'GET', undefined, 'chef', 501)
  await req('admin/api/v1/accounts', 'GET', undefined, 'chef', 404)
})
