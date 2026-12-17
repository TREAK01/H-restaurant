// 联调参考模型。所有时间均由调用方提供，便于模拟断线、切页及后台。
export class Refresh {
  constructor() {
    this.generation = 0
    this.next = Infinity
  }
  change(page, { foreground = true, https = true, authorized = true, wss = true }, now) {
    this.generation++
    this.page = page
    this.active = !!(page && foreground && https && authorized)
    this.poll = this.active && !wss
    this.next = this.poll ? now + 30000 : Infinity
    this.pending = false
    this.dirty = false
    return this.start()
  }
  start() {
    if (!this.active || this.pending) return
    this.pending = true
    return { page: this.page, generation: this.generation }
  }
  tick(now) {
    if (!this.poll || now < this.next) return
    this.next = now + 30000
    return this.start()
  }
  event(relevant) {
    if (!this.active || !relevant) return
    if (this.pending) this.dirty = true
    else return this.start()
  }
  finish(ticket) {
    if (ticket.generation !== this.generation) return { apply: false }
    this.pending = false
    const repeat = this.dirty
    this.dirty = false
    return { apply: true, again: repeat ? this.start() : undefined }
  }
}
export function reconcile(local, current) {
  if (['family', 'member', 'binding'].some((k) => local[k] !== current[k])) return 'isolate'
  if (!current.online) return 'wait'
  if (local.sent) {
    if (!local.restore_epoch || local.restore_epoch !== current.restore_epoch) return 'manual-check'
    return 'check-original-key'
  }
  if (local.meal !== current.meal || !['open', 'confirmed'].includes(current.state))
    return 'choose-meal'
  if (current.planned !== 'home') return 'confirm-home'
  if (local.version !== current.version || current.recipeChanged) return 'compare'
  return 'await-submit'
}
