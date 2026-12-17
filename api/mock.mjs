import { createServer } from 'node:http'
import { randomUUID, createHash } from 'node:crypto'
import { pathToFileURL } from 'node:url'
import { photos, sample, checksum } from './photos.mjs'
import Ajv from 'ajv'
import formats from 'ajv-formats'
import { spec } from './contract.mjs'
import { check, now } from './common.mjs'
import { identities, authenticate, identity, manage } from './identity.mjs'
import { family, handle } from './family.mjs'

const ajv = new Ajv({ strict: false })
formats(ajv)
const compile = (schema) => ajv.compile({ components: spec.components, ...schema })
const problem = compile(spec.components.schemas.Problem)
const uuid = compile({ type: 'string', format: 'uuid' })
const endpoints = []
for (const [path, methods] of Object.entries(spec.paths)) {
  for (const [method, op] of Object.entries(methods)) {
    const [code, success] = Object.entries(op.responses)[0]
    const schema = op.requestBody?.content['application/json']?.schema
    const response = success.content?.['application/json']?.schema
    endpoints.push({
      enabled: op['x-mock'],
      method,
      path,
      code: Number(code),
      match: new RegExp('^' + path.replace(/{[^}]+}/g, '[^/]+') + '$'),
      validate: schema ? compile(schema) : null,
      output: response ? compile(response) : null,
    })
  }
}
function canonical(value) {
  if (Array.isArray(value)) return value.map(canonical)
  if (value && typeof value === 'object')
    return Object.fromEntries(
      Object.keys(value)
        .sort()
        .map((k) => [k, canonical(value[k])]),
    )
  return value
}
export function simulation(onSuccess) {
  let state = { ...family(), files: [], photos: [] }
  Object.assign(state, identities(state.members))
  const password = randomUUID()
  const cache = new Map()
  function listener(admin) {
    return createServer(async (req, res) => {
      const request_id = randomUUID()
      function send(status, body, location) {
        const headers = {
          'Content-Type': status >= 400 ? 'application/problem+json' : 'application/json',
          'X-Request-Id': request_id,
          'Cache-Control': 'no-store',
        }
        if (location) headers.Location = location
        res.writeHead(status, headers)
        res.end(JSON.stringify(body))
      }
      try {
        const method = req.method.toLowerCase()
        const [path, query] = req.url.split('?')
        const endpoint = endpoints.find((e) => e.method === method && e.match.test(path))
        const prefix = admin ? '/admin/api/v1/' : '/api/v1/'
        check(endpoint && path.startsWith(prefix), 404, 'RESOURCE_NOT_FOUND')
        const resource = path.slice(prefix.length)
        check(endpoint.enabled, 501, 'MOCK_NOT_IMPLEMENTED')
        if (onSuccess)
          res.once('finish', () => {
            if (res.statusCode >= 200 && res.statusCode < 300)
              onSuccess(method + ' ' + endpoint.path)
          })

        const upload = resource === 'files'
        const download = resource.startsWith('files/') && resource.endsWith('/content')
        const photo = upload || resource.startsWith('files/') || resource.endsWith('/photos')
        const q = Object.fromEntries(new URLSearchParams(query))
        const supported = {
          slots: ['include_retired'],
          categories: ['include_retired'],
          units: ['include_retired'],
          'custom-orders': ['archived'],
          recipes: ['q', 'category_id', 'retired', 'favorite', 'sort', 'meal_id'],
          meals: ['local_date', 'scope'],
          items: ['meal_id'],
          duties: ['local_date'],
          'me/messages': ['unread'],
        }
        check(
          !query ||
            (download && query === 'variant=original') ||
            (method === 'get' && Object.keys(q).every((k) => supported[resource]?.includes(k))),
          501,
          'MOCK_NOT_IMPLEMENTED',
        )
        for (const k of ['favorite', 'retired', 'unread', 'archived', 'include_retired'])
          if (k in q) check(['true', 'false'].includes(q[k]), 422, 'INVALID_FIELD')
        const chunks = []
        let size = 0
        for await (const chunk of req) {
          size += chunk.length
          check(size <= 65536, 413, 'FILE_TOO_LARGE')
          chunks.push(chunk)
        }
        const raw = Buffer.concat(chunks)
        const key = req.headers['idempotency-key']
        if (method !== 'get') check(key && uuid(key), 400, 'INVALID_KEY')
        let body
        if (upload) {
          check(
            req.headers['content-type'] === 'application/octet-stream',
            415,
            'UNSUPPORTED_MEDIA',
          )
          check(checksum(raw) === req.headers['x-content-sha256'], 422, 'CHECKSUM_MISMATCH')
          check(raw.equals(sample), 415, 'UNSUPPORTED_MEDIA')
          body = { checksum: checksum(raw) }
        } else {
          if (size) {
            check(
              req.headers['content-type']?.split(';')[0] === 'application/json',
              415,
              'UNSUPPORTED_MEDIA',
            )
            try {
              body = JSON.parse(raw.toString())
            } catch {
              check(false, 400, 'MALFORMED_REQUEST')
            }
          }
          check(endpoint.validate ? endpoint.validate(body) : !size, 422, 'INVALID_FIELD')
        }
        const user = authenticate(state, req.headers, admin, resource, method)
        const binding = state.bindings.find((x) => x.member_id === user && !x.revoked)
        const bindingCall = resource === 'registrations' || resource === 'replacements'
        const login = admin && resource === 'sessions'
        const ref = JSON.stringify([state.epoch, binding?.id ?? user, method, path, key])
        const digest = createHash('sha256')
          .update(JSON.stringify(canonical(body)) ?? '')
          .digest('hex')
        const prior = cache.get(ref)
        check(!prior || prior.digest === digest, 409, 'IDEMPOTENCY_MISMATCH')
        check(!prior || !bindingCall, 409, 'BINDING_RESULT_UNAVAILABLE')
        const next = structuredClone(state)
        const data = prior
          ? prior.data
          : admin
            ? manage(next, method, resource, body, password)
            : photo
              ? photos(next, user, method, resource, body)
              : (identity(next, user, resource, body) ??
                (resource === 'bindings/current/revocations'
                  ? null
                  : handle(next, user, method, resource, body, q)))
        if (login)
          res.setHeader(
            'Set-Cookie',
            'admin_session=' + next.admin.cookie + '; HttpOnly; SameSite=Strict',
          )
        if (download) {
          res.writeHead(200, {
            'Content-Type': 'application/octet-stream',
            'X-Request-Id': request_id,
            'Cache-Control': 'no-store',
          })
          return res.end(data)
        }
        if (endpoint.code === 204) {
          if (!prior && admin && resource !== 'sessions/current/revocations')
            cache.set(ref, { digest, data: null })
          state = next
          res.writeHead(204, { 'X-Request-Id': request_id })
          return res.end()
        }
        const payload = {
          data,
          meta: {
            request_id,
            server_time: now,
            family_timezone: 'Asia/Shanghai',
            restore_epoch: next.epoch,
          },
        }
        check(endpoint.output?.(JSON.parse(JSON.stringify(payload))), 500, 'INVALID_MOCK_RESPONSE')
        if (method !== 'get' && !prior) {
          if (!login) {
            const cached = bindingCall ? null : structuredClone(data)
            if (admin && resource === 'codes') delete cached.code
            cache.set(ref, { digest, data: cached })
          }
          state = next
        }
        let location
        if (endpoint.code === 201) {
          location = bindingCall
            ? '/api/v1/me'
            : admin && resource === 'codes'
              ? path + '/' + data.code_id
              : resource === 'batches'
                ? path + '/' + data.batch_id
                : resource.endsWith('/revisions')
                  ? path + '/' + data.revision_id
                  : resource.endsWith('/restorations')
                    ? path.replace(/restorations$/, 'revisions/' + data.revision_id)
                    : upload
                      ? path + '/' + data.file_id
                      : path.endsWith('/confirmations')
                        ? path.replace(/confirmations$/, 'menus/' + data.menu_id)
                        : path.endsWith('/services') || path.endsWith('/purchases')
                          ? path.slice(0, path.lastIndexOf('/'))
                          : path + '/' + data.id
        }
        send(endpoint.code, payload, location)
      } catch (error) {
        const { status = 500, code = 'MOCK_FAILURE' } = error
        const payload = {
          status,
          code,
          request_id,
          type: 'urn:hejiali:problem:' + code.toLowerCase().replaceAll('_', '-'),
          title: code,
          detail: '模拟请求未完成，请核对当前状态和输入。',
        }
        if (!problem(payload)) throw error
        send(status, payload)
      }
    })
  }
  return { phone: listener(false), admin: () => listener(true), password }
}
export const server = (onSuccess) => simulation(onSuccess).phone
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  server().listen(8173, '127.0.0.1', () =>
    console.log('模拟服务 http://127.0.0.1:8173/api/v1/hall'),
  )
}
