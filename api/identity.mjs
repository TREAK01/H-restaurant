// 仅内存联调，无法连接真实家庭。管理入口只由测试进程创建。
import { randomUUID } from 'node:crypto'
import { check, now } from './common.mjs'
const expires = '2027-01-01T00:00:00Z'
export function identities(members) {
  return {
    accounts: members.map((m) => ({
      id: 'a-' + m.id,
      member_id: m.id,
      status: 'active',
      version: 1,
      binding_id: 'mock-' + m.id,
    })),
    bindings: members.map((m) => ({
      id: 'mock-' + m.id,
      member_id: m.id,
      version: 1,
      token: m.id,
      expires_at: expires,
      channels: [],
    })),
    codes: [],
    admin: null,
    settings: { version: 1, purchase_photo_months: 12, backup_minute: 120, backup_days: 7 },
    epoch: 'mock-1',
    restoreVersion: 1,
    review: [],
    restored: false,
  }
}
export function authenticate(s, headers, admin, path, method) {
  if (admin) {
    if (path === 'sessions') return 'login'
    check(
      s.admin && headers.cookie === 'admin_session=' + s.admin.cookie,
      401,
      'ADMIN_LOGIN_FAILED',
    )
    if (method !== 'get') check(headers['x-csrf-token'] === s.admin.csrf, 403, 'INVALID_CSRF')
    return 'admin'
  }
  if (['connection', 'registrations', 'replacements'].includes(path)) return 'anonymous'
  const binding = s.bindings.find((b) => headers.authorization === 'Bearer ' + b.token)
  check(binding, 401, 'SESSION_EXPIRED')
  check(!binding.revoked, 401, 'DEVICE_REVOKED')
  return binding.member_id
}
function revoke(s, b) {
  b.revoked = true
  b.channels = []
  b.version++
  const account = s.accounts.find((a) => a.binding_id === b.id)
  delete account.binding_id
  account.version++
}
function invalidateCodes(s, accountId) {
  for (const c of s.codes)
    if (c.status === 'open' && (!accountId || c.account_id === accountId)) {
      c.status = 'revoked'
      c.version++
    }
}
export function identity(s, user, path, b) {
  if (path === 'connection') return { family_id: 'mock-family', api_versions: ['v1'] }
  if (path === 'registrations' || path === 'replacements') {
    const register = path === 'registrations'
    const code = s.codes.find(
      (c) =>
        c.secret === b.code &&
        c.purpose === (register ? 'register' : 'replace') &&
        c.status === 'open' &&
        c.expires_at > now,
    )
    check(code, 400, 'CODE_UNAVAILABLE')
    let account
    if (register) {
      check(b.nickname.trim(), 422, 'INVALID_FIELD')
      const id = 'm' + s.members.length
      s.members.push({ id, version: 1, nickname: b.nickname, roles: [], keywords: [] })
      s.favorites[id] = []
      for (const meal of s.meals)
        if (['open', 'confirmed'].includes(meal.state)) {
          meal.attendance.push({ member_id: id, planned: 'home' })
          meal.version++
        }
      account = { id: 'a-' + id, member_id: id, status: 'active', version: 1 }
      s.accounts.push(account)
    } else {
      account = s.accounts.find((a) => a.id === code.account_id && a.status === 'active')
      check(account, 400, 'CODE_UNAVAILABLE')
      if (account.binding_id)
        revoke(
          s,
          s.bindings.find((x) => x.id === account.binding_id),
        )
    }
    code.status = 'used'
    code.version++
    const binding_id = 'b-' + s.bindings.length
    const member_id = account.member_id
    const session_token = randomUUID()
    account.binding_id = binding_id
    account.version++
    s.bindings.push({
      id: binding_id,
      member_id,
      token: session_token,
      version: 1,
      channels: [],
      expires_at: expires,
    })
    return { member_id, binding_id, session_token, expires_at: expires }
  }
  const binding = s.bindings.find((x) => x.member_id === user && !x.revoked)
  if (path === 'bindings/current/revocations') {
    revoke(s, binding)
    return null
  }
  if (path === 'sessions/current/renewals') {
    binding.expires_at = '2027-01-16T03:30:00Z'
    return { expires_at: binding.expires_at }
  }
  if (path.startsWith('me/channels/')) {
    const provider = path.split('/')[2]
    binding.channels = binding.channels.filter((x) => x !== provider)
    if (b.endpoint_secret) binding.channels.push(provider)
    return { version: ++binding.version }
  }
}
export function manage(s, method, path, b, password) {
  const [resource, id, op, target] = path.split('/')
  if (resource === 'sessions') {
    if (id) {
      s.admin = null
      return null
    }
    check(b.login_name === 'fixture' && b.password === password, 401, 'ADMIN_LOGIN_FAILED')
    s.admin = { cookie: randomUUID(), csrf: randomUUID() }
    return { csrf_token: s.admin.csrf }
  }
  if (resource === 'settings') {
    if (method === 'get') return s.settings
    const { expected_version, ...fields } = b
    check(s.settings.version === expected_version)
    Object.assign(s.settings, fields)
    return { version: ++s.settings.version }
  }
  if (resource === 'accounts') {
    if (!id)
      return s.accounts.map((a) => ({
        ...a,
        binding_version: s.bindings.find((x) => x.id === a.binding_id)?.version,
      }))
    const account = s.accounts.find((a) => a.id === id)
    check(account, 404, 'RESOURCE_NOT_FOUND')
    check(account.version === b.expected_version)
    account.status = b.status
    if (b.status === 'disabled') {
      invalidateCodes(s, id)
      if (account.binding_id)
        revoke(
          s,
          s.bindings.find((x) => x.id === account.binding_id),
        )
    }
    return { version: ++account.version }
  }
  if (resource === 'bindings') {
    const binding = s.bindings.find((x) => x.id === id && !x.revoked)
    check(binding && binding.version === b.expected_version)
    revoke(s, binding)
    return null
  }
  if (resource === 'codes') {
    if (method === 'get') return s.codes.map(({ secret, ...row }) => row)
    if (id) {
      const code = s.codes.find((c) => c.id === id)
      check(code && code.status === 'open' && code.version === b.expected_version)
      code.status = 'revoked'
      code.version++
      return null
    }
    if (b.account_id) {
      check(
        s.accounts.some(
          (a) => a.id === b.account_id && a.version === b.expected_version && a.status === 'active',
        ),
      )
      invalidateCodes(s, b.account_id)
    }
    const code = {
      id: 'code-' + s.codes.length,
      secret: randomUUID(),
      version: 1,
      status: 'open',
      purpose: b.purpose,
      account_id: b.account_id,
      expires_at: '2026-12-17T03:45:00Z',
    }
    s.codes.push(code)
    return { code_id: code.id, code: code.secret, expires_at: code.expires_at }
  }
  // 固定恢复演练快照只包含初始两台设备。仅可在测试端口进入。
  check(resource === 'restores' && id === 'snapshot' && !s.restored, 404, 'RESOURCE_NOT_FOUND')
  const rows = ['mock-chef', 'mock-guest'].map((binding_id) => {
    const eligible = s.bindings.some((x) => x.id === binding_id && !x.revoked)
    return {
      binding_id,
      eligible,
      reason: eligible ? '匹配' : '已撤销',
      version: s.restoreVersion,
      decision: s.review.includes(binding_id) ? 'keep' : 'revoke',
    }
  })
  if (method === 'get') return rows
  check(b.expected_version === s.restoreVersion)
  if (op === 'bindings') {
    const row = rows.find((x) => x.binding_id === target)
    check(row, 404, 'RESOURCE_NOT_FOUND')
    check(row.eligible || b.decision === 'revoke', 409, 'BINDING_NOT_ELIGIBLE')
    s.review = s.review.filter((x) => x !== target)
    if (b.decision === 'keep') s.review.push(target)
    return { version: ++s.restoreVersion }
  }
  check(
    rows.every((r) => r.eligible || r.decision !== 'keep'),
    409,
    'BINDING_NOT_ELIGIBLE',
  )
  for (const binding of s.bindings.filter((x) => !x.revoked)) {
    binding.channels = []
    if (!s.review.includes(binding.id)) revoke(s, binding)
  }
  invalidateCodes(s)
  s.restored = true
  s.epoch = randomUUID()
  return { kept: s.review.length, rebind: s.accounts.length - s.review.length }
}
