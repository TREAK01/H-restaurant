import { createServer } from 'node:http'
import { randomUUID } from 'node:crypto'
import { pathToFileURL } from 'node:url'
import { photos, sample, checksum } from './photos.mjs'
import Ajv from 'ajv'
import formats from 'ajv-formats'
import { spec } from './contract.mjs'
import { family, handle, check, now } from './family.mjs'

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
export function server() {
  let state = { ...family(), files: [], photos: [] }
  const cache = new Map()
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
      check(endpoint && path.startsWith('/api/v1/'), 404, 'RESOURCE_NOT_FOUND')
      const user = /^Bearer (chef|guest)$/.exec(req.headers.authorization)?.[1]
      check(user, 401, 'SESSION_EXPIRED')
      check(endpoint.enabled, 501, 'MOCK_NOT_IMPLEMENTED')
      const resource = path.slice(8)
      const upload = resource === 'files'
      const download = resource.startsWith('files/') && resource.endsWith('/content')
      const photo = upload || resource.startsWith('files/') || resource.endsWith('/photos')
      check(!query || (download && query === 'variant=original'), 501, 'MOCK_NOT_IMPLEMENTED')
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
        check(req.headers['content-type'] === 'application/octet-stream', 415, 'UNSUPPORTED_MEDIA')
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
      const ref = JSON.stringify([user, method, path, key])
      const digest = JSON.stringify(canonical(body))
      const prior = cache.get(ref)
      check(!prior || prior.digest === digest, 409, 'IDEMPOTENCY_MISMATCH')
      const next = structuredClone(state)
      const data = prior
        ? prior.data
        : (photo ? photos : handle)(next, user, method, resource, body)
      if (download) {
        res.writeHead(200, {
          'Content-Type': 'application/octet-stream',
          'X-Request-Id': request_id,
          'Cache-Control': 'no-store',
        })
        return res.end(data)
      }
      const payload = {
        data,
        meta: { request_id, server_time: now, family_timezone: 'Asia/Shanghai', restore_epoch: 'mock-1' },
      }
      check(endpoint.output?.(JSON.parse(JSON.stringify(payload))), 500, 'INVALID_MOCK_RESPONSE')
      if (method !== 'get' && !prior) {
        cache.set(ref, { digest, data: structuredClone(data) })
        state = next
      }
      let location
      if (endpoint.code === 201) {
        location = upload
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
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  server().listen(8173, '127.0.0.1', () =>
    console.log('模拟服务 http://127.0.0.1:8173/api/v1/hall'),
  )
}
