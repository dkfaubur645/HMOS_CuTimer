// Protocol layouts adapted from Andy Fedotov's gan-web-bluetooth (MIT).
// https://github.com/afedotov/gan-web-bluetooth — see THIRD_PARTY_NOTICES.md.
import { CubePosition, CubeProtocol, SmartCubeEvent, SmartCubeEventType } from './BleTypes'
import { validPosition } from './CubePosition'
import { normalizeOrientation } from '../utils/cubeOrientation'

export class GanServiceProfile {
  generation: number
  service: string
  notify: string
  write: string
  constructor(generation: number, service: string, notify: string, write: string) {
    this.generation = generation
    this.service = service
    this.notify = notify
    this.write = write
  }
}

export const GAN_PROFILES: GanServiceProfile[] = [
  new GanServiceProfile(4, '00000010-0000-fff7-fff6-fff5fff4fff0',
    '0000fff6-0000-1000-8000-00805f9b34fb', '0000fff5-0000-1000-8000-00805f9b34fb'),
  new GanServiceProfile(3, '8653000a-43e6-47b7-9cb0-5fc21d4ae340',
    '8653000b-43e6-47b7-9cb0-5fc21d4ae340', '8653000c-43e6-47b7-9cb0-5fc21d4ae340'),
  new GanServiceProfile(2, '6e400001-b5a3-f393-e0a9-e50e24dc4179',
    '28be4cb6-cd67-11e9-a32f-2a2ae2dbcce4', '28be4a4a-cd67-11e9-a32f-2a2ae2dbcce4')
]

export class BitReader {
  private data: Uint8Array
  constructor(data: Uint8Array) { this.data = data }
  get(start: number, length: number, littleEndian: boolean = false): number {
    if (start < 0 || length <= 0 || length > 32 || start + length > this.data.length * 8) {
      throw new Error('蓝牙数据包不完整')
    }
    if (littleEndian) {
      if (length % 8 !== 0) throw new Error('无效的位字段')
      let result = 0
      for (let i = 0; i < length / 8; i++) result += this.get(start + i * 8, 8) * Math.pow(256, i)
      return result
    }
    let result = 0
    for (let i = start; i < start + length; i++) result = result * 2 + ((this.data[i >> 3] >> (7 - i % 8)) & 1)
    return result
  }
}

function event(type: SmartCubeEventType, timestamp: number): SmartCubeEvent {
  return { type: type, serial: -1, move: '', timestamp: timestamp, cubeTimestamp: -1, battery: -1, position: null }
}

function position(msg: BitReader, cornerStart: number, edgeStart: number): CubePosition {
  const p: CubePosition = { cp: [], co: [], ep: [], eo: [] }
  for (let i = 0; i < 7; i++) {
    p.cp.push(msg.get(cornerStart + i * 3, 3))
    p.co.push(msg.get(cornerStart + 21 + i * 2, 2))
  }
  p.cp.push(28 - p.cp.reduce((a: number, b: number) => a + b, 0))
  p.co.push((3 - p.co.reduce((a: number, b: number) => a + b, 0) % 3) % 3)
  // Gen3/4 leave two bits after the seven corner orientations; their edge
  // fields start at 77/69, rather than immediately after the corner fields.
  for (let i = 0; i < 11; i++) {
    p.ep.push(msg.get(edgeStart + i * 4, 4))
    p.eo.push(msg.get(edgeStart + 44 + i, 1))
  }
  p.ep.push(66 - p.ep.reduce((a: number, b: number) => a + b, 0))
  p.eo.push((2 - p.eo.reduce((a: number, b: number) => a + b, 0) % 2) % 2)
  if (!validPosition(p)) throw new Error('魔方状态校验失败：收到的状态不符合三阶魔方规则')
  return p
}

export class GanCubeProtocol implements CubeProtocol {
  generation: number
  private lastSerial: number = -1
  private cubeTime: number = 0
  private pending: Map<number, SmartCubeEvent> = new Map<number, SmartCubeEvent>()
  private targetSerial: number = -1
  private pendingState: SmartCubeEvent | null = null
  private recovering: boolean = false
  private lastHostTime: number = -1
  private recentSerials: number[] = []
  constructor(generation: number) {
    if (generation < 2 || generation > 4) throw new Error('暂不支持此 GAN 协议')
    this.generation = generation
  }

  stateRequest(): Uint8Array {
    const bytes = new Uint8Array(this.generation === 3 ? 16 : 20)
    if (this.generation === 2) bytes[0] = 4
    else bytes.set(this.generation === 3 ? [0x68, 1] : [0xDD, 4, 0, 0xED, 0, 0])
    return bytes
  }

  batteryRequest(): Uint8Array {
    const bytes = new Uint8Array(this.generation === 3 ? 16 : 20)
    if (this.generation === 2) bytes[0] = 9
    else bytes.set(this.generation === 3 ? [0x68, 7] : [0xDD, 4, 0, 0xEF, 0, 0])
    return bytes
  }

  resetStateRequest(): Uint8Array {
    const bytes = new Uint8Array(this.generation === 3 ? 16 : 20)
    const solved = [0x05, 0x39, 0x77, 0, 0, 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB]
    if (this.generation === 2) bytes.set([0x0A].concat(solved))
    else bytes.set((this.generation === 3 ? [0x68, 0x05] : [0xD2, 0x0D]).concat(solved))
    return bytes
  }

  private gap(timestamp: number): SmartCubeEvent[] {
    this.reset()
    const result = event(SmartCubeEventType.GAP, timestamp)
    result.reason = '动作序号超出可补全范围，本次智能计时未保存'
    return [result]
  }

  reset(): void {
    this.lastSerial = -1
    this.pending.clear()
    this.targetSerial = -1
    this.pendingState = null
    this.recovering = false
    this.lastHostTime = -1
    this.recentSerials = []
  }

  recoveryRequests(): Uint8Array[] {
    if (!this.recovering || this.lastSerial === -1) return []
    if (this.generation === 2) return [this.stateRequest()]
    const diff = (this.targetSerial - this.lastSerial) & 255
    if (diff === 0) return [this.stateRequest()]
    // Exclude the live turns already buffered at the end of the range. In
    // particular, an even live serial must not make us request a future pair.
    let missingDistance = diff
    while (missingDistance > 0 && this.pending.has((this.lastSerial + missingDistance) & 255)) missingDistance--
    if (missingDistance === 0) return [this.stateRequest()]
    const lastMissing = (this.lastSerial + missingDistance) & 255
    const commands: Uint8Array[] = []
    // History is packed in odd/even pairs. Split at wraparound because GAN
    // firmware can return invented D turns if one request crosses 255 -> 0.
    const starts: number[] = lastMissing < this.lastSerial ? [this.lastSerial + 1, 0] : [this.lastSerial + 1]
    const ends: number[] = lastMissing < this.lastSerial ? [255, lastMissing] : [lastMissing]
    for (let i = 0; i < starts.length; i++) {
      if (starts[i] > ends[i]) continue
      const high = ends[i] % 2 === 0 ? ends[i] + 1 : ends[i]
      const count = Math.min(high + 1, Math.ceil((high - starts[i] + 1) / 2) * 2)
      const bytes = new Uint8Array(this.generation === 3 ? 16 : 20)
      bytes.set(this.generation === 3 ? [0x68, 3, high, 0, count, 0] : [0xD1, 4, high, 0, count, 0])
      commands.push(bytes)
    }
    return commands
  }

  private remember(serial: number): void {
    this.lastSerial = serial
    this.recentSerials.push(serial)
    this.recentSerials = this.recentSerials.slice(-64)
  }

  private drain(timestamp: number): SmartCubeEvent[] {
    const result: SmartCubeEvent[] = []
    while (this.pending.has((this.lastSerial + 1) & 255)) {
      const serial = (this.lastSerial + 1) & 255
      const next = this.pending.get(serial)!
      this.pending.delete(serial)
      this.remember(serial)
      result.push(next)
    }
    // Interpolate recovered host timestamps between known live timestamps.
    // Preserve the live endpoints used for elapsed time whenever available.
    for (let i = 0; i < result.length; i++) {
      const next = result[i]
      if (next.timestamp < 0) {
        let end = i + 1
        while (end < result.length && result[end].timestamp < 0) end++
        const upper = end < result.length ? result[end].timestamp :
          this.pendingState !== null ? this.pendingState.timestamp : timestamp
        if (this.lastHostTime < 0) {
          // No timing anchor for a lost first turn: retain the missing timestamp
          // so a session cannot invent an elapsed time for its start.
          next.estimated = true
          continue
        }
        const lower = this.lastHostTime
        next.timestamp = Math.max(lower, Math.round(lower + Math.max(0, upper - lower) / (end - i + 1)))
        next.estimated = true
      }
      if (this.lastHostTime > next.timestamp) {
        next.timestamp = this.lastHostTime
        next.estimated = true
      }
      this.lastHostTime = next.timestamp
    }
    if (this.recovering && this.lastSerial === this.targetSerial && this.pending.size === 0) {
      // Do not finish a recovered solve until an authoritative state agrees.
      if (this.pendingState !== null && this.pendingState.serial === this.lastSerial) {
        result.push(this.pendingState)
        result.push(event(SmartCubeEventType.RECOVERED, timestamp))
        this.pendingState = null
        this.recovering = false
      } else result.push(event(SmartCubeEventType.RECOVERING, timestamp))
    }
    return result
  }

  parse(data: Uint8Array, timestamp: number): SmartCubeEvent[] {
    if (data.length < 16) throw new Error('蓝牙数据包长度不足')
    const msg = new BitReader(data)
    const gen2 = this.generation === 2
    const gen3 = this.generation === 3
    if (gen3 && data[0] !== 0x55) throw new Error('GAN 数据校验失败，请检查蓝牙地址')
    const type = msg.get(gen3 ? 8 : 0, gen2 ? 4 : 8)
    const stateType = gen2 ? 4 : gen3 ? 2 : 0xED
    const batteryType = gen2 ? 9 : gen3 ? 0x10 : 0xEF
    const moveType = gen2 ? 2 : 1
    if ((gen2 && type === 1) || (this.generation === 4 && type === 0xEC)) {
      const start = gen2 ? 4 : 16
      const values: number[] = []
      for (let i = 0; i < 4; i++) {
        const value = msg.get(start + i * 16, 16)
        values.push((value & 0x8000 ? -1 : 1) * (value & 0x7FFF) / 0x7FFF)
      }
      const q = normalizeOrientation({ w: values[0], x: values[1], y: values[2], z: values[3] })
      // Invalid optional sensor samples must not interrupt a timed solve.
      if (q === null) return []
      const result = event(SmartCubeEventType.GYRO, timestamp)
      result.quaternion = q
      return [result]
    }
    if (type === stateType) {
      const result = event(SmartCubeEventType.STATE, timestamp)
      const serial = msg.get(gen2 ? 4 : gen3 ? 24 : 16, gen2 ? 8 : 16, !gen2) & 255
      result.serial = serial
      result.position = position(msg, gen2 ? 12 : gen3 ? 40 : 32, gen2 ? 47 : gen3 ? 77 : 69)
      if (this.lastSerial !== -1) {
        const diff = (serial - this.lastSerial) & 255
        if (diff > 127 && this.recentSerials.includes(serial)) return []
        if (diff > 32) return this.gap(timestamp)
        if (diff > 0) {
          if (gen2 && diff > 7) {
            this.remember(serial)
            return [event(SmartCubeEventType.GAP, timestamp), result]
          }
          this.pendingState = result
          if (!this.recovering || ((serial - this.lastSerial) & 255) > ((this.targetSerial - this.lastSerial) & 255)) {
            this.targetSerial = serial
          }
          this.recovering = true
          return [event(SmartCubeEventType.RECOVERING, timestamp)]
        }
      }
      this.remember(serial)
      if (this.recovering && this.pending.size === 0 && this.targetSerial === serial) {
        this.recovering = false
        this.pendingState = null
        return [result, event(SmartCubeEventType.RECOVERED, timestamp)]
      }
      return [result]
    }
    if (type === batteryType) {
      const result = event(SmartCubeEventType.BATTERY, timestamp)
      const offset = gen2 ? 8 : gen3 ? 24 : 8 + data[1] * 8
      result.battery = msg.get(offset, 8)
      if (result.battery > 100) throw new Error('电量数据校验失败')
      return [result]
    }
    if (type === (gen2 ? 0xD : gen3 ? 0x11 : 0xEA)) return [event(SmartCubeEventType.DISCONNECT, timestamp)]
    if (!gen2 && type === (gen3 ? 6 : 0xD1) && this.recovering && this.lastSerial !== -1) {
      const length = data[gen3 ? 2 : 1]
      const count = (length - 1) * 2
      const offset = gen3 ? 32 : 24
      if (count <= 0 || offset + count * 4 > data.length * 8) throw new Error('转动历史数据包不完整')
      const first = msg.get(gen3 ? 24 : 16, 8)
      for (let i = 0; i < count; i++) {
        const serial = (first - i) & 255
        const distance = (serial - this.lastSerial) & 255
        if (distance === 0 || distance > ((this.targetSerial - this.lastSerial) & 255) || this.pending.has(serial)) continue
        const face = [1, 5, 3, 0, 4, 2].indexOf(msg.get(offset + i * 4, 3))
        if (face === -1) throw new Error('转动历史面标记无效')
        const next = event(SmartCubeEventType.MOVE, -1)
        next.serial = serial
        next.move = 'URFDLB'.charAt(face) + (msg.get(offset + i * 4 + 3, 1) ? "'" : '')
        next.estimated = true
        this.pending.set(serial, next)
      }
      return this.drain(timestamp)
    }
    if (type !== moveType || this.lastSerial === -1) return []
    const serial = msg.get(gen2 ? 4 : gen3 ? 56 : 48, gen2 ? 8 : 16, !gen2) & 255
    const diff = (serial - this.lastSerial) & 255
    if (diff === 0) return []
    if (diff > 127 && this.recentSerials.includes(serial)) return []
    if (diff > 127) return this.gap(timestamp)
    // Gen2 carries seven recent moves; Gen3/4 need a fresh snapshot after a gap.
    // Never guess missing turns or finish a solve from a repaired snapshot.
    if (diff > (gen2 ? 7 : 32)) return this.gap(timestamp)
    const results: SmartCubeEvent[] = []
    for (let i = gen2 ? diff - 1 : 0; i >= 0; i--) {
      const face = gen2 ? msg.get(12 + 5 * i, 4) :
        [2, 32, 8, 1, 16, 4].indexOf(msg.get(gen3 ? 74 : 66, 6))
      const direction = msg.get(gen2 ? 16 + 5 * i : gen3 ? 72 : 64, gen2 ? 1 : 2)
      if (face < 0 || face > 5 || direction > 1) throw new Error('转动数据校验失败')
      const result = event(SmartCubeEventType.MOVE, timestamp)
      result.serial = (serial - i) & 255
      result.move = 'URFDLB'.charAt(face) + (direction === 1 ? "'" : '')
      if (gen2) {
        this.cubeTime += msg.get(47 + 16 * i, 16)
        result.cubeTimestamp = this.cubeTime
      } else result.cubeTimestamp = msg.get(gen3 ? 24 : 16, 32, true)
      if (gen2 && diff > 1) {
        let newerElapsed = 0
        for (let newer = 0; newer < i; newer++) newerElapsed += msg.get(47 + 16 * newer, 16)
        result.timestamp = Math.max(this.lastHostTime, timestamp - newerElapsed)
        result.estimated = i > 0
      }
      results.push(result)
    }
    if (gen2) {
      const recoverBatch = this.recovering || diff > 1
      if (recoverBatch) {
        this.recovering = true
        this.targetSerial = serial
        results.unshift(event(SmartCubeEventType.RECOVERING, timestamp))
      }
      for (const next of results) {
        if (next.type === SmartCubeEventType.MOVE) this.remember(next.serial)
      }
      this.lastHostTime = timestamp
      return recoverBatch ? results.concat(this.drain(timestamp)) : results
    }
    if (!this.pending.has(serial)) this.pending.set(serial, results[0])
    if (this.recovering || diff > 1) {
      // Contiguous live turns can continue while we wait for state verification.
      // Keep the target current, or target-last wraps to 255 after the next turn.
      if (!this.recovering || diff > ((this.targetSerial - this.lastSerial) & 255)) this.targetSerial = serial
      this.recovering = true
    }
    const drained = this.drain(timestamp)
    if (this.recovering && !drained.some((item: SmartCubeEvent) => item.type === SmartCubeEventType.RECOVERING)) {
      drained.unshift(event(SmartCubeEventType.RECOVERING, timestamp))
    }
    return drained
  }
}

// Raw advertising data includes the two-byte company identifier before the nine-byte GAN payload.
export function ganMacFromAdvertisement(raw: Uint8Array): string {
  for (let offset = 0; offset < raw.length;) {
    const length = raw[offset]
    if (length === 0) break
    if (offset + length >= raw.length) break
    if (raw[offset + 1] === 0xFF && length >= 9 && raw[offset + 2] === 1) {
      const start = offset + 4
      const end = Math.min(offset + length + 1, start + 9)
      if (end - start >= 6) {
        const parts: string[] = []
        for (let i = end - 1; i >= end - 6; i--) parts.push(raw[i].toString(16).padStart(2, '0').toUpperCase())
        return parts.join(':')
      }
    }
    offset += length + 1
  }
  return ''
}
