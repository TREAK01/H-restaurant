import './identity.test.mjs'
import './contract.test.mjs'
import './scenarios.test.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import { covered } from './fixture.mjs'
import { spec } from './contract.mjs'

test('所有标记支持模拟的操作都必须通过 HTTP 成功调用', (t) => {
  const expected = new Set()
  for (const [path, operations] of Object.entries(spec.paths))
    for (const [method, op] of Object.entries(operations))
      if (op['x-mock']) expected.add(method + ' ' + path)
  assert.equal(expected.size, Object.values(spec.paths).flatMap(Object.values).length)
  const missing = [...expected].filter((key) => !covered.has(key))
  t.diagnostic('成功调用 ' + covered.size + ' / ' + expected.size)
  assert.deepEqual(missing, [])
})
