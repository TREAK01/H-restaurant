import { check, now, day } from './common.mjs'
export function canCook(s, user, date) {
  return (
    s.members.some((m) => m.id === user && m.roles.includes('chef')) ||
    (date === day &&
      s.duties.some(
        (d) =>
          d.member_id === user && d.local_date === date && d.role_key === 'chef' && d.temporary,
      ))
  )
}
export function personal(s, me, method, id, op, b, q) {
  const user = me.id
  const binding = s.bindings.find((x) => x.member_id === user && !x.revoked)
  if (!id && method === 'get')
    return {
      ...me,
      member_id: user,
      binding_id: binding.id,
      session_expires_at: binding.expires_at,
      permissions: canCook(s, user, day) ? ['purchase', 'cook_today'] : ['purchase'],
    }
  if (id === 'messages') {
    const mine = s.messages.filter((x) => x.member_id === user)
    if (!op) return mine.filter((x) => !q.unread || Boolean(!x.read_at) === (q.unread === 'true'))
    const msg = mine.find((x) => x.id === op)
    check(msg, 404, 'RESOURCE_NOT_FOUND')
    msg.read_at ??= now
    return msg
  }
  if (id === 'preferences') {
    const mine = s.preferences.filter((p) => p.user === user)
    if (method === 'get') return mine.map((p) => p.value)
    const entry = mine.find((p) => p.value.topic === b.topic)
    const { expected_version, ...data } = b
    check((entry?.value.version ?? 0) === expected_version)
    check(
      (data.quiet_from_min === undefined) === (data.quiet_to_min === undefined),
      422,
      'INVALID_FIELD',
    )
    const value = { ...data, version: expected_version + 1 }
    if (entry) entry.value = value
    else s.preferences.push({ user, value })
    return value
  }
  if (id === 'favorites') {
    check(
      s.recipes.some((r) => r.id === op),
      404,
      'RESOURCE_NOT_FOUND',
    )
    s.favorites[user] = s.favorites[user].filter((x) => x !== op)
    if (b.favorite) s.favorites[user].push(op)
    return b
  }
  if (id === 'duties') {
    check(b.local_date === day, 422, 'INVALID_FIELD')
    check(b.temporary ? op === 'chef' : me.roles.includes(op), 403, 'ROLE_REQUIRED')
    const previous = s.duties.find(
      (d) => d.member_id === user && d.role_key === op && d.local_date === day,
    )
    check((previous?.version ?? 0) === b.expected_version)
    const row = {
      member_id: user,
      role_key: op,
      local_date: day,
      busy: b.busy,
      temporary: b.temporary,
      version: b.expected_version + 1,
    }
    if (previous) Object.assign(previous, row)
    else s.duties.push(row)
    return row
  }
  if (id === 'diets' && method === 'get') return { version: me.version, keywords: me.keywords }
  check(me.version === b.expected_version)
  me.version++
  if (id === 'diets') {
    me.keywords = b.keywords
    return { version: me.version }
  }
  if (id === 'roles') {
    me.roles = b.roles
    s.duties = s.duties.filter(
      (d) => d.member_id !== user || d.temporary || me.roles.includes(d.role_key),
    )
  } else {
    if (b.nickname !== undefined) {
      check(b.nickname.trim(), 422, 'INVALID_FIELD')
      me.nickname = b.nickname
    }
    if (b.file_id !== undefined) {
      if (b.file_id === null) delete me.file_id
      else {
        const file = s.files.find(
          (f) => f.file_id === b.file_id && f.owner === user && f.storage_state === 'staged',
        )
        check(file, 409, 'FILE_NOT_STAGED')
        file.storage_state = 'ready'
        me.file_id = b.file_id
      }
    }
  }
  return me
}
