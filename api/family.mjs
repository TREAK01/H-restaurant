import { createHash } from 'node:crypto'
export const now = '2026-12-17T03:30:00Z'
const day = '2026-12-17'
export function check(ok, status = 409, code = 'VERSION_CONFLICT') {
  if (!ok) throw Object.assign(new Error(code), { status, code })
}
const recipe = {
  id: 'rice',
  revision_id: 'rice1',
  name: '白米饭',
  version: 1,
  category_id: 'main',
  portion_mode: 'individual',
  retired: false,
  notes: '',
  instructions: '淘洗后蒸熟',
  parts: [
    { ingredient_text: '大米', purpose: 'ingredient', unit_id: 'g', amount_scaled: 75000 },
    { ingredient_text: '盐', purpose: 'seasoning' },
  ],
}
const members = ['chef', 'guest'].map((id, i) => ({
  id,
  version: 1,
  nickname: ['小林', '阿远'][i],
  roles: i ? [] : ['chef'],
  keywords: i ? ['花生'] : [],
}))
function fixture(id, slot_label, state) {
  return {
    id,
    slot_label,
    state,
    local_date: day,
    booking_mode: 'daily',
    version: 1,
    votes: [],
    menu_version: 0,
    attendance: members.map((m) => ({ member_id: m.id, planned: 'home' })),
  }
}
export function family() {
  return {
    members: structuredClone(members),
    meals: [
      fixture('breakfast', '早餐', 'serving'),
      fixture('lunch', '午餐', 'open'),
      fixture('dinner', '晚餐', 'open'),
    ],
    schedule: {
      version: 1,
      timezone: 'Asia/Shanghai',
      lunch_to_dinner_min: 720,
      dinner_to_breakfast_min: 1080,
      auto_end: true,
      end_on_next: true,
    },
    votes: {},
    items: [],
    tasks: [],
    menus: [],
    messages: [],
  }
}
function impact(s, b) {
  const { preview_id, confirmed, ...input } = b
  check(b.expected_version === s.schedule.version)
  check(b.lunch_to_dinner_min < b.dinner_to_breakfast_min, 422, 'INVALID_FIELD')
  const minute = 690 // 固定为家庭时间 11:30
  const outside = [b.lunch_to_dinner_min, b.dinner_to_breakfast_min].filter(
    (t) => minute >= t,
  ).length
  const affected = s.meals
    .slice(0, outside)
    .filter((m) => !closed(m))
    .map((m) => ({
      meal_id: m.id,
      local_date: m.local_date,
      slot_label: m.slot_label,
      version: m.version,
      from_state: m.state,
      to_state: m.state === 'serving' ? 'ended' : 'expired',
    }))
  const key = JSON.stringify([
    Object.keys(input)
      .sort()
      .map((k) => [k, input[k]]),
    affected,
  ])
  return { preview_id: createHash('sha256').update(key).digest('hex'), affected }
}
const closed = (m) => ['ended', 'expired'].includes(m.state)
function syncDemand(s, m) {
  const votes = m.votes.filter((v) => v.recipe_id === 'rice' && v.decision !== 'skipped')
  const id = m.id + '-rice'
  const old = s.items.find((i) => i.id === id)
  const confirmed = m.selected === true
  if (!votes.length && !confirmed) {
    s.items = s.items.filter((i) => i.id !== id)
    return
  }
  const total = votes.reduce((n, v) => n + v.half_units, 0)
  const amount = total * 37500
  const version = (old?.version ?? 0) + 1
  const row = {
    id,
    meal_id: m.id,
    version,
    ingredient_text: '大米',
    unit_id: 'g',
    kind: 'auto',
    stage: confirmed ? 'confirmed' : 'pending',
    status: old?.status ?? 'needed',
    demand_id: id + '-' + version,
    review_needed: Boolean(old?.review_needed || (old?.buyer_id && old.amount_scaled !== amount)),
    has_unknown: !total,
    ...(total ? { amount_scaled: amount } : {}),
    buyer_id: old?.buyer_id,
  }
  s.items = s.items.filter((i) => i.id !== id).concat(row)
}
const key = (m, user) => m.id + ':' + user
function own(s, m, user) {
  return {
    version: s.votes[key(m, user)] ?? 0,
    votes: m.votes.filter((v) => v.member_id === user).map(({ member_id, decision, ...v }) => v),
  }
}
function notify(s, m, title) {
  for (const member of s.members)
    s.messages.push({
      id: 'msg' + s.messages.length,
      member_id: member.id,
      title,
      body: m.slot_label,
    })
}
function mealAction(s, m, user, op, b) {
  const mine = own(s, m, user)
  const attendance = m.attendance.find((a) => a.member_id === user)
  if (op === 'read') return m
  if (op === 'my-votes:get') return mine
  if (op === 'attendance:get')
    return {
      planned: attendance.planned,
      version: mine.version,
      remove_recipe_ids: mine.votes.map((v) => v.recipe_id),
    }
  if (op === 'menus') return s.menus.filter((x) => x.meal_id === m.id)
  check(!closed(m), 409, 'MEAL_CLOSED')
  if (['attendance', 'my-votes'].includes(op)) {
    check(m.state !== 'serving', 409, 'MEAL_CLOSED')
    check(mine.version === b.expected_version)
    if (op === 'attendance') {
      if (b.planned !== 'home' && mine.votes.length) {
        check(b.confirm_removal, 409, 'REMOVAL_CONFIRMATION_REQUIRED')
        m.votes = m.votes.filter((v) => v.member_id !== user)
      }
      attendance.planned = b.planned
    } else {
      check(attendance.planned === 'home', 409, 'NOT_HOME')
      check(
        b.votes.length <= 1 &&
          b.votes.every((v) => v.recipe_id === 'rice' && v.revision_id === 'rice1' && v.half_units),
        422,
        'INVALID_FIELD',
      )
      m.votes = m.votes
        .filter((v) => v.member_id !== user)
        .concat(
          b.votes.map((v) => ({
            ...v,
            member_id: user,
            decision: m.selected ? 'accepted' : 'pending',
          })),
        )
    }
    s.votes[key(m, user)] = mine.version + 1
    m.version++
    syncDemand(s, m)
    return m
  }
  check(user === 'chef' || ['idea', 'endings'].includes(op), 403, 'ROLE_REQUIRED')
  check(b.expected_version === m.version)
  if (op === 'idea') {
    check(
      m.state === 'open' && (!m.author || m.author === user || user === 'chef'),
      403,
      'ROLE_REQUIRED',
    )
    m.author = b.body ? m.author || user : null
    m.idea = b.body
  } else if (op === 'confirmations') {
    check(m.state !== 'serving', 409, 'MEAL_CLOSED')
    check(
      b.dishes.length <= 1 &&
        b.dishes.every((d) => d.recipe_id === 'rice' && d.revision_id === 'rice1'),
      409,
      'RECIPE_CHANGED',
    )
    check(b.dishes.length || (b.include_idea && m.idea), 422, 'EMPTY_MENU')
    m.selected = !!b.dishes.length
    m.state = 'confirmed'
    m.version++
    m.menu_version++
    for (const v of m.votes) v.decision = m.selected ? 'accepted' : 'skipped'
    syncDemand(s, m)
    notify(s, m, '菜单已确认')
    const menu = {
      meal_id: m.id,
      version: m.version,
      menu_version: m.menu_version,
      menu_id: m.id + '-' + m.menu_version,
      state: m.state,
      dishes: b.dishes,
      idea: b.include_idea ? m.idea || '' : '',
    }
    s.menus.push(menu)
    return menu
  } else if (op === 'services') {
    check(m.state === 'confirmed', 409, 'NOT_CONFIRMED')
    const previous = s.meals.find((x) => x.state === 'serving')
    if (previous && s.schedule.end_on_next) {
      check(b.confirm_impact, 409, 'IMPACT_CONFIRMATION_REQUIRED')
      previous.state = 'ended'
      previous.version++
      m.previous = { id: previous.id, version: previous.version }
    }
    m.state = 'serving'
    notify(s, m, '开饭啦')
  } else if (op === 'service-cancellations') {
    check(m.state === 'serving', 409, 'NOT_SERVING')
    const previous = s.meals.find((x) => x.id === m.previous?.id)
    const outside = [s.schedule.lunch_to_dinner_min, s.schedule.dinner_to_breakfast_min].filter(
      (t) => 690 >= t,
    ).length
    if (
      previous &&
      s.meals.indexOf(previous) >= outside &&
      previous.version === m.previous.version &&
      previous.state === 'ended'
    ) {
      previous.state = 'serving'
      previous.version++
    }
    delete m.previous
    m.state = 'confirmed'
    notify(s, m, '取消开饭')
  } else if (op === 'endings') {
    check(m.state === 'serving', 409, 'NOT_SERVING')
    m.state = 'ended'
  } else check(false, 501, 'MOCK_NOT_IMPLEMENTED')
  m.version++
  return m
}
export function handle(s, user, method, path, b) {
  const me = s.members.find((x) => x.id === user)
  check(me, 401, 'SESSION_EXPIRED')
  const [resource, id, op] = path.split('/')
  const current = () => s.meals.filter((m) => !closed(m))
  switch (resource) {
    case 'hall':
      return {
        meals: current().filter((m) => m.id !== 'dinner' || s.schedule.lunch_to_dinner_min <= 690),
        tasks: s.tasks,
        unread_count: s.messages.filter((x) => x.member_id === user && !x.read_at).length,
      }
    case 'members':
      return s.members
    case 'me':
      if (id === 'diets') {
        if (method === 'put') {
          check(b.expected_version === me.version)
          me.keywords = b.keywords
          me.version++
        }
        return { version: me.version, keywords: me.keywords }
      }
      if (id === 'messages' && !op) return s.messages.filter((x) => x.member_id === user)
      break
    case 'schedule': {
      if (method === 'get') return s.schedule
      const preview = impact(s, b)
      if (id === 'previews') return preview
      check(preview.preview_id === b.preview_id, 409, 'PREVIEW_STALE')
      for (const change of preview.affected) {
        const m = s.meals.find((x) => x.id === change.meal_id)
        m.state = change.to_state
        m.version++
      }
      const { preview_id, confirmed, expected_version, ...settings } = b
      Object.assign(s.schedule, settings, { version: s.schedule.version + 1 })
      return s.schedule
    }
    case 'recipes':
      if (method === 'get' && !op && (!id || id === 'rice')) return id ? recipe : [recipe]
      break
    case 'meals': {
      if (!id && method === 'get') return s.meals
      if (!id) break
      const m = s.meals.find((x) => x.id === id)
      check(m, 404, 'RESOURCE_NOT_FOUND')
      if (op === 'menus' && path.split('/')[3]) {
        const menu = s.menus.find((x) => x.meal_id === id && x.menu_id === path.split('/')[3])
        check(menu, 404, 'RESOURCE_NOT_FOUND')
        return menu
      }
      return mealAction(
        s,
        m,
        user,
        !op ? 'read' : method === 'get' && op !== 'menus' ? op + ':get' : op,
        b,
      )
    }
    case 'items': {
      const active = s.items.filter((x) => current().some((m) => m.id === x.meal_id))
      if (!id) return active
      const i = active.find((x) => x.id === id)
      check(i, 404, 'RESOURCE_NOT_FOUND')
      if (!op) return i
      check(
        i.version === b.expected_version && b.demand_id === i.demand_id,
        409,
        'PURCHASE_CHANGED',
      )
      check(['buy', 'missing', 'available'].includes(b.action), 501, 'MOCK_NOT_IMPLEMENTED')
      check(!i.operator || i.operator === user || b.confirmed, 409, 'CORRECTION_REQUIRED')
      i.status = { buy: 'bought', missing: 'missing', available: 'available' }[b.action]
      i.operator = user
      i.buyer_id = b.action === 'buy' ? user : undefined
      i.version++
      return i
    }
    case 'tasks': {
      if (method === 'get') return s.tasks
      if (!id) {
        const task = {
          id: 't' + s.tasks.length,
          member_id: user,
          state: 'open',
          version: 1,
          title: b.title,
        }
        s.tasks.push(task)
        return task
      }
      const task = s.tasks.find((t) => t.id === id)
      check(task, 404, 'RESOURCE_NOT_FOUND')
      check(task.version === b.expected_version)
      task.version++
      task.state = b.state
      return task
    }
  }
  check(false, 501, 'MOCK_NOT_IMPLEMENTED')
}
