// Runtime bindings for the embedded QuickJS worker. Only the native bridge has I/O.
globalThis.global = globalThis
globalThis.window = globalThis
globalThis.self = globalThis
require("fast-text-encoding")
Object.assign(globalThis, require("web-streams-polyfill"))
Object.assign(globalThis, require("abort-controller/dist/abort-controller.js"))
const { URL, URLSearchParams } = require("whatwg-url")
Object.assign(globalThis, { URL, URLSearchParams })
require("whatwg-fetch")

// whatwg-url 14 returns a private implementation object from the static method.
URL.parse = (url, base) => {
  try { return new URL(url, base) } catch { return null }
}
globalThis.queueMicrotask = fn => Promise.resolve().then(fn)
globalThis.performance = { now: () => Date.now() }

export function device(action, value = {}) {
  const result = JSON.parse(globalThis.__device(action, JSON.stringify(value)))
  if (result.error) throw new Error(result.error)
  return result.data
}

let serial = 0
const timers = new Map()
globalThis.setTimeout = (fn, delay = 0, ...args) => {
  const id = ++serial
  timers.set(id, { time:Date.now() + Math.max(0,Number(delay)||0), fn:()=>fn(...args) })
  return id
}
globalThis.clearTimeout = id => timers.delete(id)
globalThis.setImmediate = globalThis.setTimeout
globalThis.clearImmediate = globalThis.clearTimeout
globalThis.__tick = () => {
  let nearest = Infinity
  for (const [id, timer] of timers) {
    if (timer.time <= Date.now()) {
      timers.delete(id)
      timer.fn()
      return 0
    }
    nearest = Math.min(nearest, timer.time)
  }
  return nearest === Infinity ? -1 : Math.max(0, nearest - Date.now())
}

// Native receives return only complete UTF-8 lines or the final complete body.
globalThis.TextDecoder = class extends TextDecoder {
  decode(bytes) { return bytes ? super.decode(bytes) : "" }
}
globalThis.Response = class {
  constructor(value, init = {}) {
    this.status = init.status || 200
    this.statusText = init.statusText || ""
    this.ok = this.status >= 200 && this.status < 300
    this.headers = new Headers(init.headers)
    this.url = init.url || ""
    this.body = value == null ? null : value.getReader ? value : new ReadableStream({
      start(c) {
        c.enqueue(typeof value === "string" ? new TextEncoder().encode(value) : new Uint8Array(value))
        c.close()
      }
    })
  }
  async text() { return new TextDecoder().decode(await this.arrayBuffer()) }
  async json() { return JSON.parse(await this.text()) }
  async arrayBuffer() {
    if (!this.body) return new ArrayBuffer(0)
    const reader = this.body.getReader()
    const chunks = []
    let size = 0
    for (;;) {
      const item = await reader.read()
      if (item.done) break
      chunks.push(item.value)
      size += item.value.length
    }
    const out = new Uint8Array(size)
    let offset = 0
    for (const chunk of chunks) {
      out.set(chunk, offset)
      offset += chunk.length
    }
    return out.buffer
  }
}

globalThis.fetch = async (url, options) => {
  if (options.signal?.aborted) throw new Error("Cancelled")
  const headers = {}
  new Headers(options.headers).forEach((value, name) => { headers[name] = value })
  const body = typeof options.body === "string" ? options.body : new TextDecoder().decode(options.body)
  const meta = device("open", { url:String(url), method:options.method, body, headers })
  return new Response(new ReadableStream({
    pull(c) {
      if (options.signal?.aborted) throw new Error("Cancelled")
      const chunk = device("receive")
      if (chunk === null) c.close()
      else c.enqueue(new TextEncoder().encode(chunk))
    }
  }), meta)
}
