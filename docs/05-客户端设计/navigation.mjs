// 2.6 交互规范的可执行示例，不接网络，不负责客户端持久化。
// 每个实例只属于一个家庭、成员和有效设备绑定。
const pages = new Set(['hall', 'order', 'kitchen', 'purchase', 'profile'])
const scoped = new Set(['order', 'kitchen', 'purchase'])

export function initial({ order, kitchen, purchase }) {
  return {
    page: 'hall',
    selected: { order, kitchen, purchase },
    drafts: new Map(),
    pending: null,
    detail: null,
    generation: 0,
  }
}

function visit(state, target) {
  const { page, meal } = target
  if (!pages.has(page)) throw Error('未知页面')
  const selected = { ...state.selected }
  if (scoped.has(page) && meal) selected[page] = meal
  return {
    ...state,
    page,
    selected,
    pending: null,
    detail: page === 'hall' && meal ? meal : null,
    generation: state.generation + 1,
  }
}

export function transition(state, event) {
  const source = state.selected.order
  const drafts = new Map(state.drafts)
  if (event.type === 'revoked') {
    return { ...initial({}), page: 'locked', generation: state.generation + 1 }
  }
  if (state.page === 'locked') return state
  if (event.type === 'background') return { ...state, generation: state.generation + 1 }
  if (state.pending) {
    if (event.type === 'cancel') return { ...state, pending: null }
    if (!['keep', 'discard'].includes(event.type)) return state
    if (event.type === 'discard') drafts.delete(source)
    return visit({ ...state, drafts }, state.pending)
  }
  if (event.type === 'edit') {
    if (state.page !== 'order' || !source) throw Error('缺少点餐上下文')
    // 即使清空已提交的选择，也可能有待提交的撤票意图。
    if (event.changed) drafts.set(source, structuredClone(event.selection))
    else drafts.delete(source)
    return { ...state, drafts }
  }
  if (event.type !== 'navigate') throw Error('未知动作')
  const target = { page: event.page, meal: event.meal }
  const leaving =
    state.page === 'order' && (target.page !== 'order' || (target.meal && target.meal !== source))
  if (leaving && drafts.has(source)) return { ...state, pending: target }
  return visit(state, target)
}
