import { SmartCubeEvent, SmartCubeEventType } from './BleTypes'

export class SmartSolveSession {
  armed: boolean = false
  running: boolean = false
  startedAt: number = -1
  elapsed: number = 0
  moves: string[] = []
  timestamps: number[] = []
  estimatedMoves: boolean[] = []
  initialFacelets: string = ''
  scramble: string = ''
  deviceName: string = ''
  estimated: boolean = false
  failureReason: string = ''
  private firstCubeTime: number = -1
  private lastCubeTime: number = -1

  arm(facelets: string, scramble: string, deviceName: string): void {
    this.cancel()
    this.initialFacelets = facelets
    this.scramble = scramble
    this.deviceName = deviceName
    this.armed = true
  }

  accept(event: SmartCubeEvent, solved: boolean, reliable: boolean = true): boolean {
    if (event.type === SmartCubeEventType.GAP || event.type === SmartCubeEventType.DISCONNECT) {
      this.cancel()
      this.failureReason = event.reason || (event.type === SmartCubeEventType.DISCONNECT ?
        '连接断开，本次智能计时未保存' : '转动状态不一致，本次智能计时未保存')
      return false
    }
    if (this.armed && this.running && event.type === SmartCubeEventType.RECOVERED && solved) return this.finish()
    if (!this.armed || event.type !== SmartCubeEventType.MOVE) return false
    if (event.timestamp < 0 || (this.running && event.timestamp < this.startedAt + this.elapsed)) {
      const missingStart = !this.running && event.timestamp < 0
      this.cancel()
      this.failureReason = missingStart ? '缺少首转时间，本次智能计时未保存' : '转动时间戳异常，本次智能计时未保存'
      return false
    }
    if (!this.running) {
      this.startedAt = event.timestamp
      this.running = true
      this.firstCubeTime = event.cubeTimestamp
    }
    this.moves.push(event.move)
    this.elapsed = event.timestamp - this.startedAt
    this.timestamps.push(this.elapsed)
    this.estimatedMoves.push(event.estimated === true)
    this.lastCubeTime = event.cubeTimestamp
    this.estimated = this.estimated || event.estimated === true
    if (!solved || !reliable) return false
    return this.finish()
  }

  private finish(): boolean {
    if (this.elapsed === 0 && this.firstCubeTime >= 0 && this.lastCubeTime >= 0) {
      const duration = (this.lastCubeTime - this.firstCubeTime + 4294967296) % 4294967296
      if (duration > 0 && duration < 86400000) {
        this.elapsed = duration
        this.estimated = true
        this.estimatedMoves = this.moves.map(() => true)
        this.timestamps[this.timestamps.length - 1] = duration
      }
    }
    this.armed = false
    this.running = false
    return this.moves.length > 0
  }

  cancel(): void {
    this.armed = false
    this.running = false
    this.startedAt = -1
    this.elapsed = 0
    this.moves = []
    this.timestamps = []
    this.estimatedMoves = []
    this.estimated = false
    this.failureReason = ''
    this.firstCubeTime = -1
    this.lastCubeTime = -1
  }
}
