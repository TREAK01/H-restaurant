import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync, existsSync } from 'node:fs'
import { transition, initial } from './navigation.mjs'

const read = (name) => readFileSync(new URL(name, import.meta.url), 'utf8')
const api = JSON.parse(read('../../api/openapi.json'))
const map = read('页面动作与接口.md')
  .split(/\r?\n/)
  .filter((l) => l.startsWith('| ') && !l.startsWith('| 入口') && !l.startsWith('| ---'))
  .map((l) =>
    l
      .split('|')
      .slice(1, -1)
      .map((x) => x.trim()),
  )

test('接口基线、页面动作、权限边界', (t) => {
  const expected = new Set(),
    names = new Set()
  let admin = 0
  assert.equal(api.info.version, '1.1.0')
  for (const [path, methods] of Object.entries(api.paths)) {
    for (const [method, op] of Object.entries(methods)) {
      if (path.startsWith('/admin/')) {
        admin++
        continue
      }
      assert.ok(path.startsWith('/api/v1/'))
      assert.ok(!op.security.some((s) => 'AdminCookie' in s))
      expected.add(method.toUpperCase() + ' ' + path.slice(8))
    }
  }
  t.diagnostic('手机端 ' + expected.size + ' 项，隔离管理端 ' + admin + ' 项')
  assert.equal(expected.size, 81)
  assert.equal(admin, 13)
  for (const [entry, name, method, path, hint] of map) {
    assert.ok(['大厅', '点餐', '厨房', '采购', '我的', '消息', '系统'].includes(entry))
    assert.ok(hint && name && !names.has(name), name)
    names.add(name)
    assert.ok(expected.delete(method + ' ' + path), name)
  }
  assert.deepEqual([...expected], [])
})

test('客户端文档的相对链接可用', () => {
  for (const doc of ['页面动作与接口.md', '客户端架构.md', '视觉协作与迁移.md']) {
    for (const [, link] of read(doc).matchAll(/\]\(([^)]+)\)/g)) {
      if (!link.startsWith('https://')) assert.ok(existsSync(new URL(link, import.meta.url)), link)
    }
  }
})

const nav = (page, meal) => ({ type: 'navigate', page, meal })
const run = (state, ...events) => events.reduce(transition, state)
const start = () =>
  run(initial({ order: 'tomorrow', kitchen: 'tonight', purchase: 'lunch' }), nav('order'))
const edited = () => transition(start(), { type: 'edit', changed: true, selection: ['rice'] })
test('普通切页记住各自选择，明确跳转只修改目标页', () => {
  const s = run(start(), nav('kitchen'), nav('purchase', 'tonight'), nav('order'))
  assert.deepEqual(s.selected, { order: 'tomorrow', kitchen: 'tonight', purchase: 'tonight' })
  const detail = transition(s, nav('hall', 'old'))
  assert.equal(detail.detail, 'old')
  assert.deepEqual(detail.selected, s.selected)
})
test('消息跳转需确认，二次点击不覆盖目标，取消留在原餐', () => {
  const s = run(edited(), nav('kitchen', 'special'), nav('purchase', 'other'))
  assert.equal(s.pending.page, 'kitchen')
  assert.equal(s.selected.kitchen, 'tonight')
  assert.deepEqual(transition(s, { type: 'cancel' }), edited())
  const next = transition(s, { type: 'keep' })
  assert.equal(next.selected.kitchen, 'special')
  assert.deepEqual(next.drafts.get('tomorrow'), ['rice'])
})
test('丢弃只影响离开的餐，空数组也可代表待撤票', () => {
  const s = run(
    edited(),
    nav('order', 'other'),
    { type: 'keep' },
    { type: 'edit', changed: true, selection: [] },
    nav('order', 'tomorrow'),
  )
  assert.ok(s.pending)
  const next = transition(s, { type: 'discard' })
  assert.equal(next.drafts.size, 1)
  assert.deepEqual(next.drafts.get('tomorrow'), ['rice'])
})
test('重选当前餐和进入后台均不丢草稿，撤销设备时隔离旧状态', () => {
  const s = run(edited(), nav('order', 'tomorrow'), { type: 'background' })
  assert.equal(s.pending, null)
  assert.equal(s.drafts.size, 1)
  const locked = run(s, nav('profile'), { type: 'revoked' }, { type: 'keep' })
  assert.equal(locked.page, 'locked')
  assert.equal(locked.drafts.size, 0)
})
