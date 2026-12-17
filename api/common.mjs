export const now = '2026-12-17T03:30:00Z'
export const day = '2026-12-17'
export function check(ok, status = 409, code = 'VERSION_CONFLICT') {
  if (!ok) throw Object.assign(new Error(code), { status, code })
}
