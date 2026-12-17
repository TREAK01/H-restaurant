import { check } from './common.mjs'

export function revision(s, dish) {
  const row = s.revisions.find((r) => r.id === dish.recipe_id && r.revision_id === dish.revision_id)
  check(row, 409, 'RECIPE_CHANGED')
  return row
}

export function validateDishes(s, meal, dishes, voting = false) {
  check(new Set(dishes.map((d) => d.recipe_id)).size === dishes.length, 422, 'DUPLICATE_RECIPE')
  for (const d of dishes) {
    const r = revision(s, d)
    const current = s.recipes.find((x) => x.id === r.id)
    const fixed = meal.dishes?.find((x) => x.recipe_id === r.id)
    check(
      fixed
        ? fixed.revision_id === d.revision_id
        : !current.retired && current.revision_id === d.revision_id,
      409,
      'RECIPE_CHANGED',
    )
    if (voting)
      check(
        (r.portion_mode === 'individual') === (d.half_units !== undefined),
        422,
        'INVALID_FIELD',
      )
  }
}

export function catalog(s, me, method, path, b, q) {
  const [, id, action, revisionId] = path.split('/')
  const row = s.recipes.find((r) => r.id === id)
  if (id) check(row, 404, 'RESOURCE_NOT_FOUND')
  if (method === 'get') {
    if (action === 'revisions') {
      const all = s.revisions.filter((r) => r.id === id)
      if (!revisionId) return all
      const selected = all.find((r) => r.revision_id === revisionId)
      check(selected, 404, 'RESOURCE_NOT_FOUND')
      return selected
    }
    if (id) return row
    const search = (q.q ?? '').trim().toLowerCase()
    const recommendations = s.meals.find((m) => m.id === q.meal_id)?.recommendations ?? []
    const score = (r) =>
      s.meals.reduce((count, m) => count + m.votes.filter((v) => v.recipe_id === r.id).length, 0)
    const recent = (r) =>
      s.meals
        .filter((m) => m.was_served && m.dishes?.some((d) => d.recipe_id === r.id))
        .map((m) => m.local_date)
        .sort()
        .at(-1)
    return s.recipes
      .filter(
        (r) =>
          r.retired === (q.retired === 'true') &&
          (!q.category_id || r.category_id === q.category_id) &&
          (!q.favorite || me.favorites.includes(r.id) === (q.favorite === 'true')) &&
          [r.name, ...r.parts.map((p) => p.ingredient_text)].some((x) =>
            x.toLowerCase().includes(search),
          ) &&
          (q.sort !== 'recent' || recent(r)),
      )
      .sort((a, b) =>
        q.sort === 'popular'
          ? score(b) - score(a)
          : q.sort === 'recent'
            ? recent(b).localeCompare(recent(a))
            : Number(recommendations.includes(b.id)) - Number(recommendations.includes(a.id)),
      )
  }
  if (row) check(row.version === b.expected_version)
  if (action === 'retirement') {
    row.retired = b.retired
    row.version++
    return { version: row.version }
  }
  const source =
    action === 'restorations' ? revision(s, { recipe_id: id, revision_id: b.revision_id }) : b
  const { name, category_id, portion_mode, parts, notes = '', instructions = '', file_id } = source
  check(
    s.categories.some((c) => !c.retired && c.id === category_id) &&
      parts.every((p) => !p.unit_id || s.units.some((u) => u.id === p.unit_id && !u.retired)),
    422,
    'INVALID_FIELD',
  )
  check(
    name.trim() &&
      parts.every((p) => p.ingredient_text.trim() && (p.amount_scaled === undefined || p.unit_id)),
    422,
    'INVALID_FIELD',
  )
  if (file_id && action !== 'restorations' && file_id !== row?.file_id) {
    const file = s.files.find(
      (f) => f.file_id === file_id && f.owner === me.id && f.storage_state === 'staged',
    )
    check(file, 409, 'FILE_NOT_STAGED')
    file.storage_state = 'ready'
  }
  const next = {
    name,
    category_id,
    portion_mode,
    parts,
    notes,
    instructions,
    file_id,
    id: id ?? 'recipe-' + s.recipes.length,
    revision_id: 'rev-' + s.revisions.length,
    version: (row?.version ?? 0) + 1,
    retired: row?.retired ?? false,
  }
  s.revisions.push(structuredClone(next))
  if (row) Object.assign(row, next)
  else s.recipes.push(next)
  return next
}

export function warnings(s, m) {
  const dishes = [...(m.dishes ?? []), ...m.votes]
  const warnings = []
  for (const member of s.members)
    for (const keyword of member.keywords) {
      const matches = new Set(
        dishes
          .filter((d) => revision(s, d).parts.some((p) => p.ingredient_text.includes(keyword)))
          .map((d) => d.recipe_id),
      )
      for (const recipe_id of matches) warnings.push({ member_id: member.id, recipe_id, keyword })
    }
  return warnings
}
