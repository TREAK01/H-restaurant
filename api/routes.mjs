import {
  str,
  text,
  bool,
  num,
  pos,
  day,
  time,
  choice,
  list,
  ref,
  obj,
  version,
  entity,
  role,
  planned,
  mode,
  status,
  dish,
  recipe,
  order,
  schedule,
  slot,
  preference,
  vote,
} from './models.mjs'

export const routes = []
let tag
function route(method, path, summary, out, body, code = 200, query = {}) {
  routes.push({ tag, method, path, summary, out, body, code, query })
}
const get = (path, title, out, q) => route('get', path, title, out, null, 200, q)
const post = (path, title, out, body, code) => route('post', path, title, out, body, code)
const put = (path, title, out, body) => route('put', path, title, out, body)
const patch = (path, title, out, body) => route('patch', path, title, out, body)
const page = { limit: { ...pos, maximum: 100, default: 20 }, cursor: str }
const result = obj({}, [], true),
  updated = obj({ version: pos }, [], true),
  change = obj(version)
const approval = { type: 'boolean', enum: [true] }
const meal = ref('Meal'),
  item = ref('Item'),
  member = ref('Member'),
  task = ref('Task')
const draft = obj(vote, ['half_units', 'note'])
const confirmation = obj({ ...version, dishes: list(dish), include_idea: bool }, ['include_idea'])
const admin = '/admin/api/v1'
tag = '身份'
get('/connection', '核验家庭', obj({ family_id: str, api_versions: list(str) }))
post(
  '/registrations',
  '注册',
  ref('Session'),
  obj({ code: str, nickname: str, device_label: str }),
  201,
)
post('/replacements', '换机', ref('Session'), obj({ code: str, device_label: str }), 201)
get(
  '/me',
  '当前身份',
  obj(
    {
      member_id: str,
      nickname: str,
      roles: list(role),
      binding_id: str,
      session_expires_at: time,
      permissions: list(str),
      version: pos,
    },
    [],
    true,
  ),
)
post('/sessions/current/renewals', '续期', obj({ expires_at: time }))
post('/bindings/current/revocations', '解绑', null, null, 204)
tag = '本机管理'
post(admin + '/sessions', '管理员登录', result, obj({ login_name: str, password: str }))
post(admin + '/sessions/current/revocations', '管理退出', null, null, 204)
get(
  admin + '/accounts',
  '账号列表',
  list(obj({ ...entity, status: choice('active', 'disabled'), member_id: str }, [], true)),
  page,
)
get(
  admin + '/codes',
  '码列表',
  list(
    obj(
      { ...entity, purpose: choice('register', 'replace'), expires_at: time, status: str },
      [],
      true,
    ),
  ),
  page,
)
post(
  admin + '/codes',
  '签发一次性码',
  obj({ code_id: str, code: str, expires_at: time }, ['code'], true),
  {
    oneOf: [
      obj({ purpose: choice('register') }),
      obj({ purpose: choice('replace'), account_id: str, ...version }),
    ],
  },
  201,
)
for (const resource of ['codes', 'bindings'])
  post(admin + '/' + resource + '/{id}/revocations', '撤销 ' + resource, null, change, 204)
patch(
  admin + '/accounts/{id}',
  '启停账号',
  updated,
  obj({ ...version, status: choice('active', 'disabled') }),
)
const restore = admin + '/restores/{id}'
get(
  restore + '/bindings',
  '恢复核对',
  list(obj({ binding_id: str, eligible: bool, reason: text, version: pos }, [], true)),
)
put(
  restore + '/bindings/{binding_id}',
  '逐台决定',
  updated,
  obj({ ...version, decision: choice('keep', 'revoke') }),
)
post(restore + '/confirmations', '确认恢复', obj({ kept: num, rebind: num }), change)
get(
  admin + '/settings',
  '系统设置',
  obj({ version: pos, purchase_photo_months: pos, backup_minute: num, backup_days: pos }),
)
patch(
  admin + '/settings',
  '系统设置仅影响后续操作',
  updated,
  obj(
    {
      ...version,
      purchase_photo_months: pos,
      backup_minute: { ...num, maximum: 1439 },
      backup_days: pos,
    },
    ['purchase_photo_months', 'backup_minute', 'backup_days'],
  ),
)

tag = '成员与设置'
get('/members', '家庭名片', list(member), page)
patch(
  '/me',
  '编辑本人',
  member,
  obj({ ...version, nickname: str, file_id: { ...str, nullable: true } }, ['nickname', 'file_id']),
)
put(
  '/me/roles',
  '本人常设分工',
  member,
  obj({ ...version, roles: { ...list(role), uniqueItems: true } }),
)
get('/me/diets', '本人忌口', obj({ version: pos, keywords: list(str) }))
put(
  '/me/diets',
  '替换本人忌口',
  updated,
  obj({ ...version, keywords: { ...list(str), uniqueItems: true } }),
)
get('/duties', '当日分工', list(ref('Duty')), { local_date: day })
put(
  '/me/duties/{role_key}',
  '今日状态或临时掌勺',
  ref('Duty'),
  obj({ local_date: day, busy: bool, temporary: bool, expected_version: num }),
)
get('/schedule', '家庭时段', ref('Schedule'))
post('/schedule/previews', '预览立即调整的影响', ref('Impact'), obj({ ...version, ...schedule }))
put(
  '/schedule',
  '确认后立即调整时段',
  ref('Schedule'),
  obj({ ...version, ...schedule, preview_id: str, confirmed: approval }),
)
for (const [name, title, fields, optional] of [
  ['slots', '餐次类型', slot, ['window_start_min', 'window_end_min', 'duration_min']],
  ['categories', '分类', { label: str, sort_order: num }, []],
  ['units', '单位', { symbol: str }, []],
]) {
  const out = name === 'slots' ? ref('Slot') : obj({ ...entity, ...fields }, [], true)
  get('/' + name, title + '列表', list(out), { include_retired: bool })
  post('/' + name, '新增' + title, out, obj(fields, optional), 201)
  put('/' + name + '/{id}', '编辑' + title, out, obj({ ...version, ...fields }, optional))
  put(
    '/' + name + '/{id}/retirement',
    '停用或恢复' + title,
    updated,
    obj({ ...version, retired: bool }),
  )
}
tag = '菜谱'
get('/recipes', '检索与排序', list(ref('Recipe')), {
  ...page,
  q: str,
  category_id: str,
  meal_id: str,
  sort: choice('recommended', 'recent', 'popular'),
  favorite: bool,
  retired: bool,
})
get('/recipes/{id}', '当前配方', ref('Recipe'))
get('/recipes/{id}/revisions', '历史配方', list(ref('Recipe')), page)
get('/recipes/{id}/revisions/{revision_id}', '指定快照', ref('Recipe'))
post('/recipes', '新建菜谱', ref('Recipe'), obj(recipe, ['instructions', 'notes', 'file_id']), 201)
post(
  '/recipes/{id}/revisions',
  '发布新版',
  ref('Recipe'),
  obj({ ...version, ...recipe }, ['instructions', 'notes', 'file_id']),
  201,
)
post(
  '/recipes/{id}/restorations',
  '预览差异后复制旧版',
  ref('Recipe'),
  obj({ ...version, revision_id: str, confirmed: approval }),
  201,
)
put('/recipes/{id}/retirement', '下架或上架', updated, obj({ ...version, retired: bool }))
put('/me/favorites/{recipe_id}', '收藏或取消', obj({ favorite: bool }), obj({ favorite: bool }))
tag = '餐次与点餐'
const m = '/meals/{id}'
get('/meals', '当前、未来、特别活动与历史', list(meal), {
  ...page,
  local_date: day,
  scope: choice('current', 'future', 'special', 'history', 'custom'),
})
post(
  '/meals',
  '预约餐次',
  meal,
  obj({ local_date: day, slot_id: str, booking_mode: mode, activity_name: str, cutoff_at: time }, [
    'activity_name',
    'cutoff_at',
  ]),
  201,
)
get(m, '家庭餐桌详情', meal)
get(
  m + '/attendance',
  '本人就餐登记及影响预览',
  obj({ planned, version: num, remove_recipe_ids: list(str) }),
)
put(
  m + '/attendance',
  '开饭前本人登记',
  meal,
  obj({ planned, expected_version: num, confirm_removal: bool }, ['confirm_removal']),
)
put(m + '/actual-attendance', '开饭后本人实际出席', meal, obj({ ...version, actual: planned }))
get(m + '/my-votes', '自己本餐的完整选择', obj({ version: num, votes: list(draft) }))
put(
  m + '/my-votes',
  '按本人版本替换，空数组撤票',
  meal,
  obj({ expected_version: num, votes: list(draft) }),
)
put(m + '/idea', '随心菜，空串清除', meal, obj({ ...version, body: { ...text, maxLength: 160 } }))
put(
  m + '/recommendations',
  '掌勺推荐，不替家人投票',
  meal,
  obj({ ...version, recipe_ids: { ...list(str), uniqueItems: true } }),
)
get(
  m + '/diet-warnings',
  '全家可见具体忌口冲突',
  list(obj({ recipe_id: str, member_id: str, keyword: str })),
)
tag = '厨房'
get(
  m + '/preparation',
  '掌勺按人备餐',
  obj(
    { version: pos, members: list(obj({ member_id: str, votes: list(ref('Vote')) }, [], true)) },
    [],
    true,
  ),
)
get(m + '/menus', '菜单版本', list(ref('Menu')), page)
get(m + '/menus/{menu_id}', '已确认菜单详情', ref('Menu'))
post(m + '/confirmations', '确认或更新菜单', ref('Menu'), confirmation, 201)
post(m + '/cancellations', '取消确认', meal, change)
post(
  m + '/services',
  '开饭',
  meal,
  obj({ ...version, confirm_impact: bool }, ['confirm_impact']),
  201,
)
post(m + '/service-cancellations', '取消开饭', meal, change)
post(
  m + '/additions',
  '用餐中掌勺追加',
  meal,
  obj({ ...version, dishes: { ...list(draft), minItems: 1 } }),
)
post(m + '/endings', '确认结束', meal, obj({ ...version, confirmed: approval }))
post(m + '/reopenings', '恢复手动结束的用餐', meal, change)
tag = '采购'
get('/items', '清单及来源', list(item), { ...page, meal_id: str, archived: bool })
get('/items/{id}', '需求与操作记录', item)
const action = choice('buy', 'supplement', 'missing', 'available', 'undo', 'correct', 'review')
post(
  '/items/{id}/purchases',
  '标记或更正',
  item,
  obj(
    {
      ...version,
      action,
      demand_id: str,
      corrects_id: str,
      next_status: status,
      confirmed: approval,
      detail: text,
    },
    ['corrects_id', 'next_status', 'confirmed', 'detail'],
  ),
  201,
)
const batchRow = obj({ item_id: str, demand_id: str, ...version })
post(
  '/batches',
  '合并采购',
  obj({ batch_id: str, items: list(item) }),
  obj({ items: { ...list(batchRow), minItems: 2 } }),
  201,
)
post(
  '/batches/{id}/reversals',
  '撤销未被改动的批次行',
  obj({ reversed: list(str), skipped: list(str) }),
  obj({ confirmed: approval }),
)
get(
  '/custom-orders',
  '跨餐订单',
  list(obj({ ...entity, ...order, member_id: str, status }, ['note'], true)),
  { ...page, archived: bool },
)
post(
  '/custom-orders',
  '新增订单',
  item,
  obj({ ...order, allow_duplicate: bool }, ['note', 'allow_duplicate']),
  201,
)
put(
  '/custom-orders/{id}',
  '申请人修改待买订单',
  item,
  obj({ ...version, ...order, allow_duplicate: bool }, ['note', 'allow_duplicate']),
)
put(
  '/custom-orders/{id}/archive',
  '取消、归档或恢复',
  item,
  obj({ ...version, action: choice('cancel', 'archive', 'restore') }),
)
tag = '大厅与消息'
get(
  '/hall',
  '大厅分区',
  obj(
    {
      meals: list(meal),
      tasks: list(task),
      unread_count: num,
      current_meal_id: { ...str, nullable: true },
      default_order_meal_id: { ...str, nullable: true },
    },
    ['current_meal_id', 'default_order_meal_id'],
    true,
  ),
)
get('/tasks', '普通任务列表', list(task), { ...page, state: choice('open', 'done') })
post('/tasks', '发布任务', task, obj({ title: str }), 201)
put('/tasks/{id}', '完成或重新打开', task, obj({ ...version, state: choice('open', 'done') }))
get('/me/messages', '本人收件箱', list(ref('Message')), { ...page, unread: bool })
put('/me/messages/{id}/read', '按人已读', ref('Message'), obj({ read: approval }))
get('/me/preferences', '提醒偏好', list(ref('Preference')))
put(
  '/me/preferences',
  '更新一个主题',
  ref('Preference'),
  obj({ ...preference, expected_version: num }, ['quiet_from_min', 'quiet_to_min']),
)
put(
  '/me/channels/{provider}',
  '登记或关闭本机推送',
  updated,
  obj({ endpoint_secret: { ...str, nullable: true } }),
)
tag = '文件'
post('/files', '暂存原件', ref('File'), 'binary', 201)
get('/files/{id}', '文件状态', ref('File'))
get('/files/{id}/content', '授权读取文件', 'binary', {
  variant: choice('original', 'preview', 'thumbnail'),
})
get(
  m + '/photos',
  '本餐实拍',
  list(obj({ id: str, file_id: str, uploader_id: str, expires_at: time }, [], true)),
  page,
)
post(
  m + '/photos',
  '绑定本餐实拍',
  obj({ id: str, file_id: str, meal_id: str, item_id: str, uploader_id: str, expires_at: time }, [
    'item_id',
  ]),
  obj({ file_id: str, item_id: str }, ['item_id']),
  201,
)
