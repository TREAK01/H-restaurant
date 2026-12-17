import { check } from './common.mjs'
import { revision } from './catalog.mjs'

export function syncDemand(s, m) {
  const groups = new Map()
  const dishes = new Map()
  for (const v of m.votes) if (v.decision !== 'skipped') dishes.set(v.recipe_id, v)
  for (const d of m.dishes ?? []) dishes.set(d.recipe_id, d)
  const extra = (m.additions ?? []).flat()
  for (const dish of [...dishes.values(), ...extra]) {
    const r = revision(s, dish)
    const stage =
      extra.includes(dish) || m.dishes?.some((d) => d.recipe_id === r.id) ? 'confirmed' : 'pending'
    const halves =
      dish.half_units && extra.includes(dish)
        ? dish.half_units
        : r.portion_mode === 'shared'
          ? 2 * m.attendance.filter((a) => a.planned === 'home').length
          : m.votes
              .filter((v) => v.recipe_id === r.id && v.decision !== 'skipped')
              .reduce((n, v) => n + v.half_units, 0)
    for (const p of r.parts.filter((p) => p.purpose === 'ingredient')) {
      const unit = p.unit_id === 'kg' ? 'g' : p.unit_id === 'l' ? 'ml' : p.unit_id
      const key = JSON.stringify([p.ingredient_text, unit, stage])
      const group = groups.get(key) ?? {
        ingredient_text: p.ingredient_text,
        unit_id: unit,
        stage,
        total: 0,
        has_unknown: false,
      }
      if (!halves || !p.amount_scaled) group.has_unknown = true
      else group.total += p.amount_scaled * halves * (unit === p.unit_id ? 1 : 1000)
      groups.set(key, group)
    }
  }
  const previous = s.items.filter((i) => i.meal_id === m.id && !i.archived)
  for (const g of groups.values()) {
    const { total, ...fields } = g
    const amount = total ? Math.ceil(total / 2) : undefined
    const old = previous.find(
      (i) =>
        i.ingredient_text === g.ingredient_text && i.unit_id === g.unit_id && i.stage === g.stage,
    )
    if (old) {
      previous.splice(previous.indexOf(old), 1)
      if (old.amount_scaled === amount && old.has_unknown === g.has_unknown) continue
    }
    const id = old?.id ?? 'i' + s.items.length
    const version = (old?.version ?? 0) + 1
    const next = {
      id,
      version,
      meal_id: m.id,
      kind: 'auto',
      status: old?.status ?? 'needed',
      ...fields,
      demand_id: id + '-' + version,
      amount_scaled: amount,
      review_needed: Boolean(old?.operator),
    }
    if (old) Object.assign(old, next)
    else s.items.push(next)
  }
  for (const i of previous) {
    i.archived = true
    i.version++
  }
}
export function activeItems(s) {
  return s.items
    .filter(
      (i) =>
        !i.archived &&
        (i.kind === 'custom' ||
          s.meals.some((m) => m.id === i.meal_id && !['ended', 'expired'].includes(m.state))),
    )
    .sort((a, b) => a.stage.localeCompare(b.stage))
}
function snapshot(i) {
  return {
    status: i.status,
    buyer_id: i.buyer_id,
    operator: i.operator,
    operator_name: i.operator_name,
    buyer_name: i.buyer_name,
    operation_id: i.operation_id,
  }
}
export function mark(s, i, user, status) {
  const actor_name = s.members.find((m) => m.id === user).nickname
  i.history ??= []
  i.history.push({
    operation_id: i.id + '-p' + (i.version + 1),
    before: snapshot(i),
    actor: user,
    actor_name,
    status,
    demand_id: i.demand_id,
    amount_scaled: i.amount_scaled,
  })
  i.status = status
  i.buyer_id = status === 'bought' ? user : undefined
  i.operator_name = actor_name
  i.buyer_name = status === 'bought' ? actor_name : undefined
  i.operator = user
  i.version++
  i.operation_id = i.id + '-p' + i.version
}
export function batch(s, user, id, b) {
  const active = activeItems(s)
  if (id) {
    const record = s.batches.find((x) => x.id === id)
    check(record, 404, 'RESOURCE_NOT_FOUND')
    const result = { reversed: [], skipped: [] }
    for (const row of record.rows) {
      const i = active.find((x) => x.id === row.id)
      if (!i || row.version !== i.version) {
        result.skipped.push(row.id)
        continue
      }
      Object.assign(i, row.before, { version: i.version + 1, corrected_by: user })
      result.reversed.push(i.id)
    }
    return result
  }
  const items = b.items.map((r) => {
    const i = active.find((x) => x.id === r.item_id)
    check(
      i && i.demand_id === r.demand_id && i.version === r.expected_version,
      409,
      'PURCHASE_CHANGED',
    )
    check(
      i.kind === 'auto' && i.stage === 'confirmed' && ['needed', 'missing'].includes(i.status),
      409,
      'NOT_MERGEABLE',
    )
    return i
  })
  check(
    new Set(items.map((i) => i.meal_id)).size === items.length &&
      items.every(
        (i) => i.ingredient_text === items[0].ingredient_text && i.unit_id === items[0].unit_id,
      ),
    409,
    'NOT_MERGEABLE',
  )
  const batch_id = 'batch-' + s.batches.length
  const rows = items.map((i) => {
    const before = snapshot(i)
    mark(s, i, user, 'bought')
    return { id: i.id, version: i.version, before }
  })
  s.batches.push({ id: batch_id, rows })
  return { batch_id, items }
}

export function purchase(s, i, user, b) {
  if (b.action === 'review') {
    check(i.review_needed, 409, 'REVIEW_NOT_REQUIRED')
    i.review_needed = false
    i.version++
    i.reviewed_by = user
    return i
  }
  const other = i.operator && i.operator !== user
  check(!other || (b.confirmed && b.action === 'correct'), 409, 'CORRECTION_REQUIRED')
  if (b.action === 'correct' || b.action === 'undo') {
    check(i.operation_id && b.corrects_id === i.operation_id, 409, 'PURCHASE_CHANGED')
    if (b.action === 'undo') {
      const prior = i.history.findLast((h) => h.operation_id === i.operation_id)
      check(prior, 409, 'PURCHASE_CHANGED')
      Object.assign(i, prior.before, { version: i.version + 1, corrected_by: user })
      return i
    }
    check(b.next_status, 422, 'INVALID_FIELD')
  }
  const status = {
    buy: 'bought',
    supplement: 'bought',
    missing: 'missing',
    available: 'available',
    correct: b.next_status,
  }[b.action]
  mark(s, i, user, status)
  return i
}
