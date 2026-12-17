import { check, day } from './common.mjs'
export function defaults() {
  return {
    categories: [{ id: 'main', version: 1, label: '主食', sort_order: 0 }],
    units: ['g', 'kg', 'ml', 'l'].map((symbol) => ({
      id: symbol,
      symbol,
      version: 1,
      builtin: true,
    })),
    slots: ['breakfast', 'lunch', 'dinner'].map((kind, i) => ({
      id: kind,
      label: ['早餐', '午餐', '晚餐'][i],
      kind,
      version: 1,
      builtin: true,
    })),
  }
}
export function setting(s, resource, id, op, method, b, q) {
  const rows = s[resource]
  if (method === 'get') return rows.filter((x) => !x.retired || q.include_retired === 'true')
  const row = rows.find((r) => r.id === id)
  if (id) {
    check(row, 404, 'RESOURCE_NOT_FOUND')
    check(b.expected_version === row.version)
  }
  if (op) {
    check(!row.builtin, 409, 'PROTECTED_SETTING')
    row.retired = b.retired
    row.version++
    return { version: row.version }
  }
  const { expected_version, ...values } = b
  const field = resource === 'units' ? 'symbol' : 'label'
  values[field] = values[field].trim()
  check(values[field], 422, 'INVALID_FIELD')
  check(!rows.some((r) => r.id !== id && r[field] === values[field]), 409, 'DUPLICATE_SETTING')
  if (resource === 'slots') check(values.kind === (row?.kind ?? 'custom'), 422, 'INVALID_FIELD')
  if (resource === 'units' && row)
    check(
      !row.builtin &&
        !s.revisions.some((r) => r.parts.some((p) => p.unit_id === id)) &&
        !s.items.some((i) => i.unit_id === id),
      409,
      'UNIT_IN_USE',
    )
  if (row) return Object.assign(row, values, { version: row.version + 1 })
  const result = { ...values, id: resource + '-' + rows.length, version: 1 }
  rows.push(result)
  return result
}

export function custom(s, user, method, id, op, b, q) {
  const rows = s.items.filter((i) => i.kind === 'custom')
  if (method === 'get') return rows.filter((i) => !!i.archived === (q.archived === 'true'))
  const row = rows.find((i) => i.id === id)
  if (id) {
    check(row, 404, 'RESOURCE_NOT_FOUND')
    check(b.expected_version === row.version)
    check(row.member_id === user, 403, 'OWNER_REQUIRED')
    check(!row.archived || b.action === 'restore', 409, 'ARCHIVED')
  }
  const ready = ['bought', 'available'].includes(row?.status)
  if (op && b.action !== 'restore') {
    check(b.action === (ready ? 'archive' : 'cancel'), 409, 'INVALID_TRANSITION')
    row.archived = true
    row.version++
    return row
  }
  const restore = b.action === 'restore'
  if (restore) check(row.archived, 409, 'INVALID_TRANSITION')
  else check(!ready, 409, 'ALREADY_PURCHASED')
  const { name, amount_scaled, unit_id, due_date, note } = restore ? row : b
  check(
    name.trim() && due_date >= day && s.units.some((u) => u.id === unit_id && !u.retired),
    422,
    'INVALID_FIELD',
  )
  check(
    b.allow_duplicate ||
      !rows.some(
        (i) =>
          !i.archived &&
          i.id !== id &&
          i.name === name.trim() &&
          ['needed', 'missing'].includes(i.status),
      ),
    409,
    'DUPLICATE_ORDER',
  )
  const item = row ?? {
    id: 'i' + s.items.length,
    kind: 'custom',
    member_id: user,
    stage: 'confirmed',
    status: 'needed',
    version: 0,
    review_needed: false,
    has_unknown: false,
  }
  item.version++
  Object.assign(item, {
    name: name.trim(),
    ingredient_text: name.trim(),
    amount_scaled,
    unit_id,
    due_date,
    note,
    archived: false,
    demand_id: item.id + '-' + item.version,
  })
  if (!row) s.items.push(item)
  return item
}
