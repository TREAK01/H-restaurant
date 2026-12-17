import { defaults, setting, custom } from './settings.mjs'
import { createHash } from 'node:crypto'
import { check, day, now } from './common.mjs'
import { catalog, validateDishes, warnings } from './catalog.mjs'
import { syncDemand, batch, activeItems, purchase } from './procurement.mjs'
import { personal, canCook } from './members.mjs'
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
    slot_id: id,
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
    ...defaults(),
    members: structuredClone(members),
    favorites: { chef: [], guest: [] },
    preferences: [],
    duties: [],
    batches: [],
    recipes: [structuredClone(recipe)],
    revisions: [structuredClone(recipe)],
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
const key = (m, user) => m.id + ':' + user
function own(s, m, user) {
  return {
    version: s.votes[key(m, user)] ?? 0,
    votes: m.votes
      .filter((v) => v.member_id === user)
      .map(({ member_id, decision, display_name, ...v }) => v),
  }
}
function notify(s, m, title, eligible = () => true) {
  for (const member of s.members.filter(eligible))
    s.messages.push({
      id: 'msg' + s.messages.length,
      member_id: member.id,
      title,
      body: m.slot_label,
      target: {
        page: 'hall',
        meal_id: m.id,
        ...(m.active_menu_id ? { menu_id: m.active_menu_id } : {}),
      },
    })
}
function notifyOrder(s, m, newRecipes, idea = false) {
  const first = !m.orderNotified
  const extra = newRecipes.some(
    (id) => !m.recommendations?.includes(id) && !m.dishes?.some((d) => d.recipe_id === id),
  )
  if (!newRecipes.length && !idea) return
  m.orderNotified = true
  if (first || extra || idea)
    notify(
      s,
      m,
      extra ? '追加待确认菜品' : idea ? '随心菜' : '有人点餐',
      (member) => canCook(s, member.id, m.local_date) || (extra && member.roles.includes('buyer')),
    )
}
function mealAction(s, m, user, op, b) {
  const mine = own(s, m, user)
  const attendance = m.attendance.find((a) => a.member_id === user)
  if (op === 'diet-warnings:get') return warnings(s, m)
  if (op === 'preparation:get') {
    check(canCook(s, user, m.local_date), 403, 'ROLE_REQUIRED')
    return {
      version: m.version,
      members: m.attendance.map((a) => ({
        ...a,
        votes: m.votes.filter((v) => v.member_id === a.member_id),
      })),
    }
  }
  if (op === 'read') return m
  if (op === 'my-votes:get') return mine
  if (op === 'attendance:get')
    return {
      planned: attendance.planned,
      version: mine.version,
      remove_recipe_ids: mine.votes.map((v) => v.recipe_id),
    }
  if (op === 'menus') return s.menus.filter((x) => x.meal_id === m.id)
  if (op === 'reopenings') {
    check(canCook(s, user, m.local_date), 403, 'ROLE_REQUIRED')
    check(m.version === b.expected_version)
    check(canReopen(s, m), 409, 'CANNOT_REOPEN')
    m.state = 'serving'
    m.version++
    return m
  }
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
      validateDishes(s, m, b.votes, true)
      notifyOrder(
        s,
        m,
        b.votes.map((v) => v.recipe_id).filter((id) => !m.votes.some((v) => v.recipe_id === id)),
      )
      m.votes = m.votes
        .filter((v) => v.member_id !== user)
        .concat(
          b.votes.map((v) => ({
            ...v,
            member_id: user,
            display_name: s.members.find((x) => x.id === user).nickname,
            decision: m.dishes?.some((d) => d.recipe_id === v.recipe_id) ? 'accepted' : 'pending',
          })),
        )
    }
    s.votes[key(m, user)] = mine.version + 1
    m.version++
    syncDemand(s, m)
    return m
  }
  if (op === 'actual-attendance') {
    check(m.state === 'serving', 409, 'NOT_SERVING')
    check(m.version === b.expected_version)
    attendance.actual = b.actual
    m.version++
    return m
  }
  check(canCook(s, user, m.local_date) || ['idea', 'endings'].includes(op), 403, 'ROLE_REQUIRED')
  check(b.expected_version === m.version)
  if (op === 'idea') {
    check(
      m.state === 'open' && (!m.author || m.author === user || canCook(s, user, m.local_date)),
      403,
      'ROLE_REQUIRED',
    )
    if (b.body && b.body !== m.idea) notifyOrder(s, m, [], true)
    m.author = b.body ? m.author || user : null
    m.idea = b.body
  } else if (op === 'confirmations') {
    check(m.state !== 'serving', 409, 'MEAL_CLOSED')
    validateDishes(s, m, b.dishes)
    check(b.dishes.length || (b.include_idea && m.idea), 422, 'EMPTY_MENU')
    m.dishes = b.dishes
    m.state = 'confirmed'
    m.version++
    m.menu_version++
    for (const v of m.votes)
      v.decision = m.dishes.some((d) => d.recipe_id === v.recipe_id) ? 'accepted' : 'skipped'
    syncDemand(s, m)
    m.active_menu_id = m.id + '-' + m.menu_version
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
  } else if (op === 'additions') {
    check(m.state === 'serving', 409, 'NOT_SERVING')
    validateDishes(s, m, b.dishes, true)
    m.additions ??= []
    m.additions.push(b.dishes)
    syncDemand(s, m)
  } else if (op === 'recommendations') {
    check(m.state === 'open', 409, 'MEAL_CLOSED')
    check(
      b.recipe_ids.every((id) => s.recipes.some((r) => r.id === id && !r.retired)),
      409,
      'RECIPE_CHANGED',
    )
    m.recommendations = b.recipe_ids
  } else if (op === 'cancellations') {
    check(m.state === 'confirmed', 409, 'NOT_CONFIRMED')
    m.state = 'open'
    m.active_menu_id = null
    delete m.dishes
    for (const v of m.votes) v.decision = 'pending'
    syncDemand(s, m)
    notify(s, m, '取消确认')
  } else if (op === 'services') {
    check(m.state === 'confirmed', 409, 'NOT_CONFIRMED')
    if (m.local_date !== day || m.votes.some((v) => v.decision === 'pending'))
      check(b.confirm_impact, 409, 'IMPACT_CONFIRMATION_REQUIRED')
    const previous = previousMeal(s, m)
    if (previous && s.schedule.end_on_next) {
      check(b.confirm_impact, 409, 'IMPACT_CONFIRMATION_REQUIRED')
      previous.state = 'ended'
      previous.version++
      m.previous = { id: previous.id, version: previous.version }
    }
    m.was_served = true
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
    m.was_served = false
    m.state = 'confirmed'
    notify(s, m, '取消开饭')
  } else if (op === 'endings') {
    check(m.state === 'serving' || m.booking_mode === 'special', 409, 'NOT_SERVING')
    m.manual = true
    m.state = 'ended'
  } else check(false, 501, 'MOCK_NOT_IMPLEMENTED')
  m.version++
  return m
}
function mealView(s, user, m) {
  const chef = canCook(s, user, m.local_date)
  const actions = []
  if (!closed(m)) {
    if (m.state === 'serving') {
      actions.push('actualAttendance', 'endMeal')
      if (chef) actions.push('cancelService', 'addDish')
    } else {
      actions.push('setAttendance')
      if (m.attendance.some((a) => a.member_id === user && a.planned === 'home'))
        actions.push('submitVotes')
      if (m.booking_mode === 'special') actions.push('endMeal')
      if (m.state === 'open' && (!m.author || m.author === user || chef)) actions.push('editIdea')
      if (chef)
        actions.push(
          'confirmMenu',
          ...(m.state === 'open' ? ['recommend'] : ['cancelMenu', 'serve']),
        )
    }
  } else if (chef && canReopen(s, m)) actions.push('reopenMeal')
  return {
    ...m,
    allowed_actions: actions,
    active_menu_id: m.active_menu_id ?? null,
    recommended_recipe_ids: m.recommendations ?? [],
    ...(m.state === 'confirmed'
      ? {
          service_impact: {
            other_date: m.local_date !== day,
            pending_count: m.votes.filter((v) => v.decision === 'pending').length,
            previous_meal_id: previousMeal(s, m)?.id ?? null,
          },
        }
      : {}),
  }
}
function previousMeal(s, m) {
  if (!s.schedule.end_on_next || m.booking_mode !== 'daily' || m.custom) return
  return s.meals.find((x) => x.state === 'serving' && x.booking_mode === 'daily' && !x.custom)
}
function canReopen(s, m) {
  const outside = [s.schedule.lunch_to_dinner_min, s.schedule.dinner_to_breakfast_min].filter(
    (t) => 690 >= t,
  ).length
  return (
    m.manual &&
    m.was_served &&
    m.state === 'ended' &&
    !s.meals.some((x) => x.state === 'serving') &&
    (m.booking_mode === 'special' || s.meals.indexOf(m) >= outside)
  )
}
export function handle(s, user, method, path, b, q = {}) {
  const data = dispatch(s, user, method, path, b, q)
  if (path === 'hall') {
    const preferred =
      s.schedule.lunch_to_dinner_min > 690
        ? 'lunch'
        : s.schedule.dinner_to_breakfast_min > 690
          ? 'dinner'
          : null
    const next =
      s.meals.find((m) => m.id === preferred && !closed(m) && m.state !== 'serving') ??
      (preferred === 'lunch'
        ? s.meals.find((m) => m.id === 'dinner' && !closed(m) && m.state !== 'serving')
        : undefined) ??
      s.meals.find(
        (m) =>
          m.local_date === '2026-12-18' &&
          m.slot_id === 'breakfast' &&
          m.booking_mode === 'daily' &&
          !closed(m) &&
          m.state !== 'serving',
      )
    return {
      ...data,
      meals: data.meals.map((m) => mealView(s, user, m)),
      current_meal_id:
        (data.meals.find((m) => m.state === 'serving') ?? next ?? data.meals[0])?.id ?? null,
      default_order_meal_id: next?.id ?? null,
    }
  }
  if (path === 'meals' && Array.isArray(data)) return data.map((m) => mealView(s, user, m))
  return data?.booking_mode ? mealView(s, user, data) : data
}
function dispatch(s, user, method, path, b, q = {}) {
  const me = s.members.find((x) => x.id === user)
  check(me, 401, 'SESSION_EXPIRED')
  const [resource, id, op] = path.split('/')
  const current = () => s.meals.filter((m) => !closed(m))
  switch (resource) {
    case 'slots':
    case 'categories':
    case 'units':
      return setting(s, resource, id, op, method, b, q)
    case 'custom-orders':
      return custom(s, user, method, id, op, b, q)
    case 'hall':
      return {
        meals: current()
          .filter((m) => m.local_date === day)
          .filter((m) => m.id !== 'dinner' || s.schedule.lunch_to_dinner_min <= 690),
        tasks: s.tasks,
        unread_count: s.messages.filter((x) => x.member_id === user && !x.read_at).length,
      }
    case 'members':
      return s.members
    case 'duties':
      return s.duties.filter((d) => d.local_date === (q.local_date ?? day))
    case 'me':
      return personal(s, me, method, id, op, b, q)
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
      return catalog(s, { ...me, favorites: s.favorites[user] }, method, path, b, q)
    case 'meals': {
      if (!id && method === 'get')
        return s.meals.filter(
          (m) =>
            (!q.local_date || q.local_date === m.local_date) &&
            (!q.scope ||
              (q.scope === 'history'
                ? closed(m)
                : !closed(m) &&
                  (q.scope === 'special'
                    ? m.booking_mode === 'special'
                    : q.scope === 'custom'
                      ? m.custom && m.booking_mode === 'daily'
                      : q.scope === 'current'
                        ? m.local_date === day &&
                          !m.custom &&
                          m.booking_mode === 'daily' &&
                          (m.id !== 'dinner' || s.schedule.lunch_to_dinner_min <= 690)
                        : q.scope === 'future' && m.local_date > day))),
        )
      if (!id) {
        const slot = s.slots.find((x) => x.id === b.slot_id && !x.retired)
        check(slot && b.local_date >= day, 422, 'INVALID_FIELD')
        const custom = slot.kind === 'custom'
        if (b.booking_mode === 'daily') {
          check(
            !s.meals.some(
              (x) =>
                x.slot_id === slot.id &&
                x.local_date === b.local_date &&
                x.booking_mode === 'daily',
            ),
            409,
            'ALREADY_BOOKED',
          )
          if (custom)
            check(
              b.cutoff_at &&
                Date.parse(b.cutoff_at) > Date.parse(now) &&
                Date.parse(b.cutoff_at) >= Date.parse(b.local_date + 'T00:00:00+08:00'),
              422,
              'INVALID_CUTOFF',
            )
        }
        const event = {
          ...fixture(b.booking_mode + '-' + s.meals.length, slot.label, 'open'),
          ...b,
          custom,
          attendance: s.members.map((member) => ({ member_id: member.id, planned: 'home' })),
        }
        s.meals.push(event)
        return event
      }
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
    case 'batches':
      return batch(s, user, id, b)
    case 'items': {
      const active = activeItems(s).filter((i) => !q.meal_id || i.meal_id === q.meal_id)
      if (!id) return active
      const i = active.find((x) => x.id === id)
      check(i, 404, 'RESOURCE_NOT_FOUND')
      if (!op) return i
      check(
        i.version === b.expected_version && b.demand_id === i.demand_id,
        409,
        'PURCHASE_CHANGED',
      )
      return purchase(s, i, user, b)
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
