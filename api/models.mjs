export const str = { type: 'string', minLength: 1 },
  text = { type: 'string' },
  bool = { type: 'boolean' }
export const num = { type: 'integer', minimum: 0 },
  pos = { type: 'integer', minimum: 1 }
export const day = { type: 'string', format: 'date' },
  time = { type: 'string', format: 'date-time' }
export const choice = (...values) => ({ type: 'string', enum: values })
export const list = (items) => ({ type: 'array', items })
export const ref = (name) => ({ $ref: '#/components/schemas/' + name })
export const obj = (properties, optional = [], open = false) => {
  const required = Object.keys(properties).filter((k) => !optional.includes(k))
  return {
    type: 'object',
    properties,
    additionalProperties: open,
    ...(required.length ? { required } : {}),
  }
}
export const version = { expected_version: pos },
  entity = { id: str, version: pos }
export const role = choice('chef', 'buyer'),
  mealState = choice('open', 'confirmed', 'serving', 'ended', 'expired')
export const planned = choice('home', 'away', 'pending'),
  mode = choice('daily', 'special')
export const status = choice('needed', 'bought', 'missing', 'available')
export const dish = obj({ recipe_id: str, revision_id: str })
export const part = obj(
  {
    ingredient_text: str,
    purpose: choice('ingredient', 'seasoning'),
    amount_scaled: pos,
    unit_id: str,
  },
  ['amount_scaled', 'unit_id'],
)
export const recipe = {
  name: str,
  category_id: str,
  portion_mode: choice('shared', 'individual'),
  parts: list(part),
  instructions: text,
  notes: text,
  file_id: str,
}
export const order = { name: str, amount_scaled: pos, unit_id: str, due_date: day, note: text }
export const schedule = {
  lunch_to_dinner_min: { ...num, maximum: 1438 },
  dinner_to_breakfast_min: { ...pos, maximum: 1439 },
  auto_end: bool,
  end_on_next: bool,
}
export const slot = {
  label: str,
  kind: choice('breakfast', 'lunch', 'dinner', 'custom'),
  window_start_min: { ...num, maximum: 1439 },
  window_end_min: { ...num, maximum: 1439 },
  duration_min: pos,
}
export const preference = {
  topic: str,
  mode: choice('normal', 'quiet', 'inbox'),
  quiet_from_min: { ...num, maximum: 1439 },
  quiet_to_min: { ...num, maximum: 1439 },
}
export const vote = { ...dish.properties, half_units: pos, note: text }
export const models = {
  Meta: obj(
    {
      request_id: str,
      server_time: time,
      family_timezone: str,
      restore_epoch: str,
      next_cursor: { ...str, nullable: true },
    },
    ['next_cursor', 'restore_epoch'],
    true,
  ),
  Problem: obj(
    { type: str, title: str, status: pos, detail: str, code: str, request_id: str },
    [],
    true,
  ),
  Change: obj({ event_id: str, kind: str, object_type: str, object_id: str, object_version: pos }),
  Member: obj(
    { ...entity, nickname: str, roles: list(role), keywords: list(str), file_id: str },
    ['file_id'],
    true,
  ),
  Duty: obj({
    member_id: str,
    local_date: day,
    role_key: role,
    temporary: bool,
    busy: bool,
    version: pos,
  }),
  Recipe: obj({ ...entity, ...recipe, revision_id: str, retired: bool }, ['file_id'], true),
  Vote: obj(
    {
      ...vote,
      display_name: str,
      member_id: str,
      decision: choice('pending', 'accepted', 'skipped'),
    },
    ['half_units', 'note', 'member_id', 'decision', 'display_name'],
    true,
  ),
  Meal: obj(
    {
      ...entity,
      local_date: day,
      slot_label: str,
      booking_mode: mode,
      state: mealState,
      votes: list(ref('Vote')),
      idea: text,
      menu_version: num,
      active_menu_id: { ...str, nullable: true },
      recommended_recipe_ids: list(str),
      allowed_actions: list(str),
      service_impact: obj({
        other_date: bool,
        pending_count: num,
        previous_meal_id: { ...str, nullable: true },
      }),
      attendance: list(obj({ member_id: str, planned, actual: planned }, ['actual'])),
    },
    [
      'idea',
      'attendance',
      'menu_version',
      'active_menu_id',
      'recommended_recipe_ids',
      'allowed_actions',
      'service_impact',
    ],
    true,
  ),
  Menu: obj(
    {
      meal_id: str,
      version: pos,
      menu_id: str,
      menu_version: pos,
      state: mealState,
      dishes: list(dish),
      idea: text,
    },
    ['dishes', 'idea'],
    true,
  ),
  Item: obj(
    {
      ...entity,
      kind: choice('auto', 'custom'),
      ingredient_text: str,
      stage: choice('confirmed', 'pending'),
      status,
      review_needed: bool,
      amount_scaled: pos,
      unit_id: str,
      has_unknown: bool,
      buyer_id: str,
      buyer_name: str,
      operation_id: str,
      operator_name: str,
      history: list(
        obj({ operation_id: str, actor: str, actor_name: str, status }, ['actor_name'], true),
      ),
      meal_id: str,
      demand_id: str,
    },
    [
      'amount_scaled',
      'unit_id',
      'buyer_id',
      'buyer_name',
      'operator_name',
      'operation_id',
      'history',
      'meal_id',
      'demand_id',
    ],
    true,
  ),
  Task: obj({ ...entity, title: str, state: choice('open', 'done'), member_id: str }, [], true),
  Message: obj(
    {
      id: str,
      title: str,
      body: text,
      read_at: time,
      target: obj(
        {
          page: choice('hall', 'order', 'kitchen', 'purchase', 'profile'),
          meal_id: str,
          menu_id: str,
          item_id: str,
          task_id: str,
        },
        ['meal_id', 'menu_id', 'item_id', 'task_id'],
      ),
    },
    ['read_at', 'target'],
    true,
  ),
  File: obj(
    {
      file_id: str,
      checksum: str,
      size_bytes: pos,
      storage_state: choice('staged', 'ready', 'removed'),
    },
    [],
    true,
  ),
  Impact: obj({
    preview_id: str,
    affected: list(
      obj({
        meal_id: str,
        local_date: day,
        slot_label: str,
        version: pos,
        from_state: mealState,
        to_state: choice('ended', 'expired'),
      }),
    ),
  }),
  Schedule: obj({ ...schedule, version: pos, timezone: str }, [], true),
  Slot: obj({ ...entity, ...slot }, ['window_start_min', 'window_end_min', 'duration_min'], true),
  Session: obj({ member_id: str, binding_id: str, session_token: str, expires_at: time }),
  Preference: obj({ ...preference, version: pos }, ['quiet_from_min', 'quiet_to_min']),
}
