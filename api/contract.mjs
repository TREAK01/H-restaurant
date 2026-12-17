import { writeFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { routes } from './routes.mjs'
import { models, ref, str, obj, choice } from './models.mjs'

const content = (schema, type = 'application/json') => ({ [type]: { schema } })
const file = content({ type: 'string', format: 'binary' }, 'application/octet-stream')
const header = (name, schema = str) => ({ name, in: 'header', required: true, schema })
const open = ['/connection', '/registrations', '/replacements', '/admin/api/v1/sessions']
// 明确标记能由内存模拟器处理的操作，字段和查询限制见 README。
const simulated = new Set([
  ...routes
    .filter((r) => r.tag === '本机管理' || r.tag === '身份')
    .map((r) => r.method + ' ' + r.path),
  'put /me/channels/{provider}',
  'get /me',
  'patch /me',
  'put /me/roles',
  'get /duties',
  'put /me/duties/{role_key}',
  'post /bindings/current/revocations',
  'put /me/messages/{id}/read',
  'get /me/preferences',
  'put /me/preferences',
  'post /recipes',
  'post /recipes/{id}/revisions',
  'get /recipes/{id}/revisions',
  'get /recipes/{id}/revisions/{revision_id}',
  'post /recipes/{id}/restorations',
  'put /recipes/{id}/retirement',
  'put /me/favorites/{recipe_id}',
  'post /batches',
  'post /batches/{id}/reversals',
  'post /meals',
  ...['slots', 'categories', 'units'].flatMap((n) => [
    'get /' + n,
    'post /' + n,
    'put /' + n + '/{id}',
    'put /' + n + '/{id}/retirement',
  ]),
  'get /custom-orders',
  'post /custom-orders',
  'put /custom-orders/{id}',
  'put /custom-orders/{id}/archive',
  'put /meals/{id}/actual-attendance',
  'post /meals/{id}/additions',
  'get /members',
  'get /me/diets',
  'put /me/diets',
  'get /me/messages',
  'get /schedule',
  'post /schedule/previews',
  'put /schedule',
  'get /recipes',
  'get /recipes/{id}',
  'get /meals',
  'get /meals/{id}',
  'get /items',
  'get /items/{id}',
  'post /items/{id}/purchases',
  'get /hall',
  'get /tasks',
  'post /tasks',
  'put /tasks/{id}',
  'post /files',
  'get /files/{id}',
  'get /files/{id}/content',
  ...[
    'get diet-warnings',
    'get preparation',
    'put recommendations',
    'post cancellations',
    'post reopenings',
    'get attendance',
    'put attendance',
    'get my-votes',
    'put my-votes',
    'put idea',
    'post confirmations',
    'get menus',
    'get menus/{menu_id}',
    'post services',
    'post service-cancellations',
    'post endings',
    'get photos',
    'post photos',
  ].map((pair) => pair.replace(' ', ' /meals/{id}/')),
])
export const spec = {
  openapi: '3.0.3',
  info: {
    title: '合家里 · 接口评审稿',
    version: '1.0.0-rc.1',
    description: '本文件合并展示两套服务。管理端仅本机独立监听。WSS /api/v1/changes 帧见 Change。',
  },
  paths: {},
  components: {
    schemas: models,
    securitySchemes: {
      MemberToken: { type: 'http', scheme: 'bearer' },
      AdminCookie: { type: 'apiKey', in: 'cookie', name: 'admin_session' },
    },
  },
}
for (const { method, path, summary, out, body, code, query, tag } of routes) {
  const admin = path.startsWith('/admin/')
  const url = admin ? path : '/api/v1' + path
  const parameters = [...path.matchAll(/{(\w+)}/g)].map(([, name]) => ({
    name,
    in: 'path',
    required: true,
    schema: name === 'role_key' ? choice('chef', 'buyer') : str,
  }))
  for (const [name, schema] of Object.entries(query)) parameters.push({ name, in: 'query', schema })
  if (method !== 'get') {
    parameters.push(header('Idempotency-Key', { ...str, format: 'uuid' }))
    if (admin && !open.includes(path)) parameters.push(header('X-CSRF-Token'))
  }
  if (body === 'binary')
    parameters.push(header('X-Content-SHA256', { type: 'string', pattern: '^[a-f0-9]{64}$' }))
  const success = { description: summary, headers: { 'X-Request-Id': { schema: str } } }
  if (code === 201) success.headers.Location = { schema: str }
  if (out)
    success.content = out === 'binary' ? file : content(obj({ data: out, meta: ref('Meta') }))
  const operation = {
    'x-mock': simulated.has(method + ' ' + path),
    summary,
    tags: [tag],
    parameters,
    operationId: method + url.replace(/[^a-zA-Z0-9]+/g, '_'),
    security: open.includes(path) ? [] : admin ? [{ AdminCookie: [] }] : [{ MemberToken: [] }],
    responses: {
      [code]: success,
      default: {
        description: '按业务码处理错误',
        content: content(ref('Problem'), 'application/problem+json'),
      },
    },
  }
  if (body)
    operation.requestBody = { required: true, content: body === 'binary' ? file : content(body) }
  const methods = (spec.paths[url] ??= {})
  if (methods[method]) throw Error('重复路由 ' + url)
  methods[method] = operation
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  writeFileSync(new URL('openapi.json', import.meta.url), JSON.stringify(spec, null, 2) + '\n')
  console.log(routes.length + ' operations')
}
