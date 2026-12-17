import test from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { fixture } from './fixture.mjs'

const rice = { recipe_id: 'rice', revision_id: 'rice1' }
const order = { expected_version: 0, votes: [{ ...rice, half_units: 2 }] }
const base = {
  local_date: '2026-12-17',
  booking_mode: 'special',
  slot_id: 'lunch',
  activity_name: '聚餐',
}
test('配方发布、搜索收藏、备餐、忌口、快照还原及下架', async (t) => {
  const req = await fixture(t)
  const body = {
    name: '花生汤',
    category_id: 'main',
    portion_mode: 'shared',
    parts: [
      { purpose: 'ingredient', ingredient_text: '花生', amount_scaled: 50, unit_id: 'kg' },
      { purpose: 'seasoning', ingredient_text: '糖' },
    ],
  }
  const r = await req('recipes', 'POST', body, 'guest', 201)
  const path = 'recipes/' + r.id
  const dish = { recipe_id: r.id, revision_id: r.revision_id }
  await req('me/favorites/' + r.id, 'PUT', { favorite: true })
  assert.equal(
    (await req('recipes?q=' + encodeURIComponent('花生') + '&favorite=true'))[0].id,
    r.id,
  )
  await req('meals/lunch/recommendations', 'PUT', { expected_version: 1, recipe_ids: [r.id] })
  assert.equal((await req('recipes?meal_id=lunch'))[0].id, r.id)
  await req('meals/lunch/my-votes', 'PUT', {
    expected_version: 0,
    votes: [dish, { ...rice, half_units: 2 }],
  })
  assert.equal((await req('meals/lunch/diet-warnings'))[0].member_id, 'guest')
  assert.equal((await req('meals/lunch/preparation')).members[0].votes.length, 2)
  const confirm = await req(
    'meals/lunch/confirmations',
    'POST',
    { expected_version: 3, dishes: [dish] },
    'chef',
    201,
  )
  assert.equal((await req('items'))[0].amount_scaled, 100000)
  await req(
    path + '/revisions',
    'POST',
    { ...body, name: '花生粥', expected_version: 1 },
    'chef',
    201,
  )
  const fixed = await req('meals/lunch/menus/' + confirm.menu_id)
  assert.equal((await req(path + '/revisions/' + fixed.dishes[0].revision_id)).name, body.name)
  await req('meals/dinner/my-votes', 'PUT', { expected_version: 0, votes: [dish] }, 'guest', 409)
  await req(
    path + '/restorations',
    'POST',
    { expected_version: 2, confirmed: true, revision_id: r.revision_id },
    'guest',
    201,
  )
  assert.equal((await req(path + '/revisions')).length, 3)
  assert.equal((await req(path)).name, body.name)
  await req(path + '/retirement', 'PUT', { expected_version: 3, retired: true })
  assert.equal((await req('recipes?retired=true')).length, 1)
  await req('meals/lunch/cancellations', 'POST', { expected_version: 4 })
})
test('跨餐批量购买先整体校验，撤销跳过后来被更正的项目', async (t) => {
  const req = await fixture(t)
  for (const id of ['lunch', 'dinner']) {
    await req('meals/' + id + '/my-votes', 'PUT', order)
    await req(
      'meals/' + id + '/confirmations',
      'POST',
      { expected_version: 2, dishes: [rice] },
      'chef',
      201,
    )
  }
  const rows = (await req('items')).map((i) => ({
    item_id: i.id,
    demand_id: i.demand_id,
    expected_version: i.version,
  }))
  await req(
    'batches',
    'POST',
    { items: [rows[0], { ...rows[1], expected_version: 88 }] },
    'guest',
    409,
  )
  assert.ok((await req('items')).every((i) => i.status === 'needed'))
  const { batch_id, items } = await req('batches', 'POST', { items: rows }, 'guest', 201)
  const i = items[0]
  const edit = { expected_version: i.version, demand_id: i.demand_id, action: 'missing' }
  await req('items/' + i.id + '/purchases', 'POST', edit, 'chef', 409)
  await req(
    'items/' + i.id + '/purchases',
    'POST',
    {
      ...edit,
      action: 'correct',
      corrects_id: i.operation_id,
      next_status: 'missing',
      confirmed: true,
    },
    'chef',
    201,
  )
  const result = await req(
    'batches/' + batch_id + '/reversals',
    'POST',
    { confirmed: true },
    'guest',
  )
  assert.deepEqual(result, { reversed: [items[1].id], skipped: [i.id] })
  assert.equal((await req('items/' + i.id)).status, 'missing')
})
test('特别活动不随常规餐轮换或开饭结束，允许手动结束和恢复', async (t) => {
  const req = await fixture(t)
  const event = await req('meals', 'POST', base, 'guest', 201)
  const path = 'meals/' + event.id
  await req(path + '/idea', 'PUT', { expected_version: 1, body: '即兴火锅' }, 'guest')
  await req(
    path + '/confirmations',
    'POST',
    { expected_version: 2, dishes: [], include_idea: true },
    'chef',
    201,
  )
  await req(path + '/services', 'POST', { expected_version: 3 }, 'chef', 201)
  await req(path + '/actual-attendance', 'PUT', { expected_version: 4, actual: 'home' }, 'guest')
  await req(path + '/additions', 'POST', { expected_version: 5, dishes: order.votes })
  assert.equal((await req('items?meal_id=' + event.id))[0].amount_scaled, 75000)
  const values = {
    expected_version: 1,
    lunch_to_dinner_min: 600,
    dinner_to_breakfast_min: 660,
    auto_end: true,
    end_on_next: true,
  }
  const preview = await req('schedule/previews', 'POST', values)
  await req('schedule', 'PUT', { ...values, preview_id: preview.preview_id, confirmed: true })
  assert.equal((await req('meals?scope=special'))[0].state, 'serving')
  await req(path + '/endings', 'POST', { expected_version: 6, confirmed: true }, 'guest')
  assert.equal((await req(path + '/reopenings', 'POST', { expected_version: 7 })).state, 'serving')
  const other = await req('meals', 'POST', base, 'guest', 201)
  await req(
    'meals/' + other.id + '/endings',
    'POST',
    { expected_version: 1, confirmed: true },
    'guest',
  )
  await req('meals/' + other.id + '/reopenings', 'POST', { expected_version: 2 }, 'chef', 409)
})
test('消息按人已读，通知偏好与角色独立，撤销设备后缓存不可重放', async (t) => {
  const req = await fixture(t)
  const key = randomUUID()
  await req('me/preferences', 'PUT', { expected_version: 0, topic: 'menu', mode: 'inbox' }, 'guest')
  assert.equal((await req('me/preferences')).length, 0)
  await req('meals/lunch/my-votes', 'PUT', order, 'guest', 200, key)
  await req(
    'meals/lunch/confirmations',
    'POST',
    { expected_version: 2, dishes: [rice] },
    'chef',
    201,
  )
  const msg = (await req('me/messages?unread=true', 'GET', undefined, 'guest'))[0]
  const path = 'me/messages/' + msg.id + '/read'
  await req(path, 'PUT', { read: true }, 'chef', 404)
  await req(path, 'PUT', { read: true }, 'guest')
  assert.equal((await req('hall', 'GET', undefined, 'guest')).unread_count, 0)
  assert.ok((await req('hall')).unread_count > 0)
  await req('bindings/current/revocations', 'POST', undefined, 'guest', 204)
  assert.equal(
    (await req('meals/lunch/my-votes', 'PUT', order, 'guest', 401, key)).code,
    'DEVICE_REVOKED',
  )
  await req('me', 'GET', undefined, 'guest', 401)
  assert.equal((await req('me')).member_id, 'chef')
})
test('临时大厨仅当天，不能管理其他人或越权到次日', async (t) => {
  const req = await fixture(t)
  await req('me', 'PATCH', { expected_version: 1, nickname: '小客人' }, 'guest')
  await req('me/roles', 'PUT', { expected_version: 2, roles: ['buyer'] }, 'guest')
  await req('meals/lunch/preparation', 'GET', undefined, 'guest', 403)
  await req(
    'me/duties/chef',
    'PUT',
    { local_date: base.local_date, temporary: true, busy: false, expected_version: 0 },
    'guest',
  )
  await req('meals/lunch/preparation', 'GET', undefined, 'guest')
  assert.equal((await req('duties'))[0].temporary, true)
  const next = await req('meals', 'POST', { ...base, local_date: '2026-12-18' }, 'chef', 201)
  await req('meals/' + next.id + '/preparation', 'GET', undefined, 'guest', 403)
  assert.deepEqual((await req('me', 'GET', undefined, 'guest')).roles, ['buyer'])
})
test('分类、单位、餐次类型以及自定义订单的申请人权限', async (t) => {
  const req = await fixture(t)
  for (const [path, fields] of [
    ['categories', { label: '汤', sort_order: 1 }],
    ['units', { symbol: '瓶' }],
    ['slots', { label: '夜宵', kind: 'custom' }],
  ]) {
    const row = await req(path, 'POST', fields, 'guest', 201)
    await req(path + '/' + row.id, 'PUT', { ...fields, expected_version: 1 })
    await req(path + '/' + row.id + '/retirement', 'PUT', { expected_version: 2, retired: true })
    assert.ok(!(await req(path)).some((r) => r.id === row.id))
    assert.ok((await req(path + '?include_retired=true')).some((r) => r.id === row.id))
  }
  const b = { name: '盐', amount_scaled: 100000, unit_id: 'g', due_date: base.local_date }
  const i = await req('custom-orders', 'POST', b, 'guest', 201)
  const path = 'custom-orders/' + i.id
  await req('custom-orders', 'POST', b, 'chef', 409)
  await req(path, 'PUT', { ...b, expected_version: 1 }, 'chef', 403)
  await req(path, 'PUT', { ...b, note: '细盐', expected_version: 1 }, 'guest')
  await req(path + '/archive', 'PUT', { action: 'cancel', expected_version: 2 }, 'guest')
  assert.equal((await req('custom-orders')).length, 0)
  await req(path + '/archive', 'PUT', { action: 'restore', expected_version: 3 }, 'guest')
  assert.equal((await req('custom-orders'))[0].note, '细盐')
})

test('日常预约防重复，自定义日常餐必须设置未来的用餐截止时间', async (t) => {
  const req = await fixture(t)
  const daily = { slot_id: 'lunch', local_date: '2026-12-18', booking_mode: 'daily' }
  await req('meals', 'POST', daily, 'chef', 201)
  await req('meals', 'POST', daily, 'guest', 409)
  assert.equal((await req('meals?scope=future')).length, 1)
  assert.equal((await req('meals?scope=current')).length, 2)
  const slot = await req('slots', 'POST', { kind: 'custom', label: '下午茶' }, 'chef', 201)
  const tea = { ...daily, slot_id: slot.id, local_date: '2026-12-17' }
  await req('meals', 'POST', tea, 'guest', 422)
  await req('meals', 'POST', { ...tea, cutoff_at: '2026-12-17T11:30:00+08:00' }, 'guest', 422)
  await req('meals', 'POST', { ...tea, cutoff_at: '2026-12-17T16:30:00+08:00' }, 'guest', 201)
  assert.equal((await req('meals?scope=custom'))[0].slot_label, '下午茶')
})
test('非推荐首单只提醒兼任掌勺采购的成员一次，后续投同菜不重复提醒', async (t) => {
  const req = await fixture(t)
  await req('me/roles', 'PUT', { expected_version: 1, roles: ['chef', 'buyer'] })
  await req('meals/lunch/my-votes', 'PUT', order, 'guest')
  await req('meals/lunch/my-votes', 'PUT', order)
  assert.equal((await req('me/messages')).length, 1)
  assert.equal((await req('me/messages', 'GET', undefined, 'guest')).length, 0)
})

test('重连后从服务端读取本人、时段、投票、离席影响和最新任务', async (t) => {
  const req = await fixture(t)
  assert.deepEqual((await req('me/diets', 'GET', undefined, 'guest')).keywords, ['花生'])
  assert.equal((await req('schedule')).lunch_to_dinner_min, 720)
  await req('meals/lunch/my-votes', 'PUT', order, 'guest')
  const path = 'meals/lunch/'
  const mine = await req(path + 'my-votes', 'GET', undefined, 'guest')
  const preview = await req(path + 'attendance', 'GET', undefined, 'guest')
  assert.equal(mine.version, preview.version)
  assert.deepEqual(preview.remove_recipe_ids, ['rice'])
  assert.deepEqual(mine.votes, order.votes)
  await req('tasks', 'POST', { title: '拿碗筷' }, 'chef', 201)
  assert.equal((await req('tasks', 'GET', undefined, 'guest'))[0].title, '拿碗筷')
})
test('购买后数量变化仍保留购买人，可复核并撤销本人标记', async (t) => {
  const req = await fixture(t)
  await req('meals/lunch/my-votes', 'PUT', order)
  await req(
    'meals/lunch/confirmations',
    'POST',
    { expected_version: 2, dishes: [rice] },
    'chef',
    201,
  )
  const [row] = await req('items')
  const mark = (i, action) =>
    req(
      'items/' + i.id + '/purchases',
      'POST',
      {
        action,
        expected_version: i.version,
        demand_id: i.demand_id,
        ...(action === 'undo' ? { corrects_id: i.operation_id } : {}),
      },
      'guest',
      201,
    )
  await mark(row, 'buy')
  await req('meals/lunch/my-votes', 'PUT', order, 'guest')
  const [changed] = await req('items')
  assert.equal(changed.review_needed, true)
  assert.equal(changed.buyer_id, 'guest')
  assert.equal(changed.history[0].amount_scaled, 75000)
  const checked = await mark(changed, 'review')
  assert.equal(checked.review_needed, false)
  assert.equal((await mark(checked, 'undo')).status, 'needed')
})

test('1.1 大厅分餐、角色动作、消息定位和历史署名', async (t) => {
  const req = await fixture(t)
  const hall = await req('hall')
  assert.equal(hall.current_meal_id, 'breakfast')
  assert.equal(hall.default_order_meal_id, 'lunch')
  await req('meals/lunch/recommendations', 'PUT', { expected_version: 1, recipe_ids: ['rice'] })
  const vote = await req('meals/lunch/my-votes', 'PUT', order, 'guest')
  assert.deepEqual(vote.recommended_recipe_ids, ['rice'])
  assert.ok(!vote.allowed_actions.includes('confirmMenu'))
  const confirm = await req(
    'meals/lunch/confirmations',
    'POST',
    { expected_version: 3, dishes: [rice] },
    'chef',
    201,
  )
  const meal = await req('meals/lunch')
  assert.equal(meal.active_menu_id, confirm.menu_id)
  assert.ok(meal.allowed_actions.includes('serve'))
  assert.equal(meal.service_impact.previous_meal_id, 'breakfast')
  const msg = (await req('me/messages', 'GET', undefined, 'guest'))[0]
  assert.deepEqual(msg.target, { page: 'hall', meal_id: 'lunch', menu_id: confirm.menu_id })
  const [row] = await req('items')
  const bought = await req(
    'items/' + row.id + '/purchases',
    'POST',
    { action: 'buy', expected_version: row.version, demand_id: row.demand_id },
    'guest',
    201,
  )
  await req('me', 'PATCH', { expected_version: 1, nickname: '新昵称' }, 'guest')
  const history = await req('items/' + row.id)
  assert.equal(history.buyer_name, '阿远')
  assert.equal(history.history[0].actor_name, '阿远')
  assert.equal(history.operation_id, bought.operation_id)
  assert.equal((await req('meals/lunch')).votes[0].display_name, '阿远')
  await req(
    'meals/lunch/services',
    'POST',
    { expected_version: 4, confirm_impact: true },
    'chef',
    201,
  )
  assert.equal((await req('hall')).default_order_meal_id, 'dinner')
})
