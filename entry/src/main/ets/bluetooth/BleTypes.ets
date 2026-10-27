export enum SmartCubeEventType {
  STATE = 'state',
  MOVE = 'move',
  GAP = 'gap',
  BATTERY = 'battery',
  GYRO = 'gyro',
  DISCONNECT = 'disconnect',
  RECOVERING = 'recovering',
  RECOVERED = 'recovered'
}

export interface CubePosition {
  cp: number[]
  co: number[]
  ep: number[]
  eo: number[]
}

export interface CubeQuaternion { x: number; y: number; z: number; w: number }

export class SmartCubeOrientation {
  quaternion: CubeQuaternion | null = null
  timestamp: number = -1
  epoch: number = 0
}

export interface SmartCubeEvent {
  type: SmartCubeEventType
  serial: number
  move: string
  timestamp: number
  cubeTimestamp: number
  battery: number
  position: CubePosition | null
  estimated?: boolean
  reason?: string
  quaternion?: CubeQuaternion
}

export interface SmartCubeDevice {
  id: string
  name: string
  rssi: number
  mac: string
  brand: string
  supported: boolean
}

export class SmartCubeSnapshot {
  scanning: boolean = false
  connecting: boolean = false
  connected: boolean = false
  synced: boolean = false
  recovering: boolean = false
  resetting: boolean = false
  name: string = ''
  generation: number = 0
  battery: number = -1
  status: string = '未连接'
  recentMoves: string = ''
  moveCount: number = 0
  solved: boolean = false
  facelets: string = ''
  devices: SmartCubeDevice[] = []
}

// 后续品牌适配器复用同一事件和命令接口。
export interface CubeProtocol {
  generation: number
  stateRequest(): Uint8Array
  batteryRequest(): Uint8Array
  resetStateRequest(): Uint8Array
  parse(data: Uint8Array, timestamp: number): SmartCubeEvent[]
  recoveryRequests(): Uint8Array[]
  reset(): void
}
