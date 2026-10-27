import { access, ble, constant } from '@kit.ConnectivityKit'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { BusinessError, systemDateTime } from '@kit.BasicServicesKit'
import { CubeProtocol, SmartCubeDevice, SmartCubeEvent, SmartCubeEventType, SmartCubeOrientation, SmartCubeSnapshot } from './BleTypes'
import { GanCrypto, normalizeMac } from './CryptoUtils'
import { GAN_PROFILES, ganMacFromAdvertisement } from './GanCubeProtocol'
import { GanCubeProtocol } from './GanCubeProtocol'
import { CubeState } from './CubePosition'
import { CubeOrientationTracker, identityOrientation } from '../utils/cubeOrientation'

type CubeListener = (event: SmartCubeEvent) => void

export function cubeNow(): number {
  return systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, false)
}

export class SmartCubeManager {
  private snapshot: SmartCubeSnapshot = new SmartCubeSnapshot()
  private client: ble.GattClientDevice | null = null
  private crypto: GanCrypto | null = null
  private protocol: CubeProtocol | null = null
  private writeCharacteristic: ble.BLECharacteristic | null = null
  private notifyUuid: string = ''
  private cube: CubeState | null = null
  private session: number = 0
  private scanTimer: number = -1
  private scanSession: number = 0
  private connectTimer: number = -1
  private recoveryTimer: number = -1
  private recoveryRetry: number = -1
  private recoveryEpoch: number = 0
  private resetTimer: number = -1
  private resetRetry: number = -1
  private resetEpoch: number = 0
  private resetAwaitingState: boolean = false
  private writeQueue: Promise<void> = Promise.resolve()
  private listeners: CubeListener[] = []
  private moves: string[] = []
  private initialized: boolean = false
  private orientation: SmartCubeOrientation = new SmartCubeOrientation()
  private orientationTracker: CubeOrientationTracker = new CubeOrientationTracker()
  private orientationTimer: number = -1
  private orientationPublishedAt: number = -1

  init(): void {
    if (this.initialized) return
    this.initialized = true
    if (AppStorage.get<boolean>('smartCubeAutoTiming') === undefined) AppStorage.setOrCreate<boolean>('smartCubeAutoTiming', true)
    if (AppStorage.get<boolean>('smartCubeFollowGyro') === undefined) AppStorage.setOrCreate<boolean>('smartCubeFollowGyro', true)
    this.publishOrientation()
    this.publish()
  }

  subscribe(listener: CubeListener): void {
    if (!this.listeners.includes(listener)) this.listeners.push(listener)
  }
  unsubscribe(listener: CubeListener): void {
    this.listeners = this.listeners.filter((item: CubeListener) => item !== listener)
  }

  getSnapshot(): SmartCubeSnapshot { return this.snapshot }
  currentFacelets(): string { return this.cube === null || !this.snapshot.synced ? '' : this.cube.facelets() }

  recenterOrientation(): void {
    if (!this.snapshot.connected || this.orientation.quaternion === null) return
    this.orientationTracker.recenter()
    const next = new SmartCubeOrientation()
    next.quaternion = identityOrientation()
    next.timestamp = this.orientation.timestamp
    next.epoch = this.orientation.epoch + 1
    this.orientation = next
    this.publishOrientation()
  }

  private publishOrientation(): void {
    if (this.orientationTimer !== -1) clearTimeout(this.orientationTimer)
    this.orientationTimer = -1
    this.orientationPublishedAt = cubeNow()
    AppStorage.setOrCreate<SmartCubeOrientation>('smartCubeOrientation', this.orientation)
  }

  private clearOrientation(): void {
    this.orientationTracker.reset()
    const next = new SmartCubeOrientation()
    next.epoch = this.orientation.epoch + 1
    this.orientation = next
    this.publishOrientation()
  }

  private receiveOrientation(event: SmartCubeEvent): void {
    if (!this.snapshot.connected || this.snapshot.resetting || event.quaternion === undefined) return
    const q = this.orientationTracker.update(event.quaternion)
    if (q === null) return
    const first = this.orientation.quaternion === null
    const next = new SmartCubeOrientation()
    next.quaternion = q
    next.timestamp = event.timestamp
    next.epoch = this.orientation.epoch
    this.orientation = next
    const delay = 32 - (cubeNow() - this.orientationPublishedAt)
    if (first || delay <= 0) this.publishOrientation()
    else if (this.orientationTimer === -1) {
      this.orientationTimer = setTimeout(() => this.publishOrientation(), delay)
    }
  }

  private errorMessage(stage: string, error: Error): string {
    const code = (error as BusinessError).code
    return `${stage}失败${code === undefined ? '' : '（错误 ' + code + '）'}：${error.message || '未知错误'}`
  }

  private emit(event: SmartCubeEvent): void {
    for (const listener of this.listeners.slice()) listener(event)
  }

  private publish(): void {
    // Publish a new top-level object so ArkUI observes BLE callback updates.
    const next = new SmartCubeSnapshot()
    next.scanning = this.snapshot.scanning
    next.connecting = this.snapshot.connecting
    next.connected = this.snapshot.connected
    next.synced = this.snapshot.synced
    next.recovering = this.snapshot.recovering
    next.resetting = this.snapshot.resetting
    next.name = this.snapshot.name
    next.generation = this.snapshot.generation
    next.battery = this.snapshot.battery
    next.status = this.snapshot.status
    next.recentMoves = this.moves.join(' ')
    next.moveCount = this.snapshot.moveCount
    next.solved = this.cube !== null && this.snapshot.synced && this.cube.isSolved()
    next.facelets = this.currentFacelets()
    next.devices = this.snapshot.devices.slice()
    this.snapshot = next
    AppStorage.setOrCreate<SmartCubeSnapshot>('smartCubeSnapshot', next)
  }

  private scanCallback = (results: ble.ScanResult[]): void => {
    if (!this.snapshot.scanning) return
    for (const result of results) {
      const name = result.deviceName || ''
      const gan = name.startsWith('GAN') || name.startsWith('MG') || name.startsWith('AiCube') ||
        (result.serviceUuids !== undefined && result.serviceUuids.some((id: string) =>
          GAN_PROFILES.some((profile) => profile.service === id.toLowerCase())))
      const qiyi = /^(QY|QiYi|Qiyi)/i.test(name)
      const moyu = /^(MoYu|Moyu|WCU|WCU_MY)/i.test(name)
      if (!gan && !qiyi && !moyu) continue
      const found: SmartCubeDevice = {
        id: result.deviceId, name: name || 'GAN 智能魔方', rssi: result.rssi,
        mac: ganMacFromAdvertisement(new Uint8Array(result.data)),
        brand: gan ? 'GAN 协议' : qiyi ? '奇艺' : '魔域', supported: gan
      }
      const previous = this.snapshot.devices.find((device: SmartCubeDevice) => device.id === found.id)
      if (found.mac === '' && previous !== undefined) found.mac = previous.mac
      this.snapshot.devices = this.snapshot.devices.filter((device: SmartCubeDevice) => device.id !== found.id)
      this.snapshot.devices.push(found)
      this.snapshot.devices.sort((a: SmartCubeDevice, b: SmartCubeDevice) => b.rssi - a.rssi)
    }
    this.publish()
  }

  async startScan(context: common.UIAbilityContext): Promise<void> {
    this.init()
    if (this.snapshot.connecting || this.snapshot.connected || this.snapshot.scanning) return
    const token = ++this.scanSession
    this.snapshot.scanning = true
    this.snapshot.status = '正在请求蓝牙权限'
    this.publish()
    let stage = '请求蓝牙权限'
    try {
      const result = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context,
        ['ohos.permission.ACCESS_BLUETOOTH'])
      if (token !== this.scanSession || !this.snapshot.scanning) return
      if (result.authResults.length !== 1 || result.authResults[0] !== 0) {
        throw new Error('蓝牙权限未获允许，请在系统设置中授权后重试')
      }
      stage = '检查蓝牙状态'
      if (access.getState() !== access.BluetoothState.STATE_ON) throw new Error('请先在系统设置中开启蓝牙')
      this.snapshot.devices = []
      this.snapshot.scanning = true
      this.snapshot.status = '正在搜索，转动魔方唤醒设备'
      stage = '订阅扫描结果'
      ble.on('BLEDeviceFind', this.scanCallback)
      stage = '搜索智能魔方'
      // 无过滤扫描必须传 null；空数组会被部分系统版本判为无效参数（401）。
      ble.startBLEScan(null, { interval: 0, dutyMode: ble.ScanDuty.SCAN_MODE_LOW_LATENCY })
      this.scanTimer = setTimeout(() => this.stopScan(), 15000)
      this.publish()
    } catch (error) {
      if (token !== this.scanSession) return
      this.stopScan()
      this.snapshot.status = this.errorMessage(stage, error as Error)
      this.publish()
    }
  }

  stopScan(): void {
    this.scanSession++
    if (this.scanTimer !== -1) clearTimeout(this.scanTimer)
    this.scanTimer = -1
    if (!this.snapshot.scanning) return
    this.snapshot.scanning = false
    try { ble.stopBLEScan() } catch (_) {}
    try { ble.off('BLEDeviceFind', this.scanCallback) } catch (_) {}
    this.snapshot.status = this.snapshot.devices.length > 0 ? '请选择要连接的魔方' : '未发现魔方，请唤醒后重新搜索'
    this.publish()
  }

  connect(device: SmartCubeDevice, address: string): void {
    if (!device.supported) return
    this.disconnect()
    const token = this.session
    const mac = normalizeMac(address) || device.mac || normalizeMac(device.id)
    if (mac === '') {
      this.snapshot.status = '未能读取魔方地址，请输入 CubeStation 中的蓝牙地址'
      this.publish()
      return
    }
    let stage = '准备魔方加密'
    try {
      if (address.trim() !== '' && normalizeMac(address) === '') throw new Error('蓝牙地址格式不正确')
      this.crypto = new GanCrypto(mac, device.name.startsWith('AiCube'))
      stage = '创建蓝牙客户端'
      const client = ble.createGattClientDevice(device.id)
      this.client = client
      this.snapshot.name = device.name
      this.snapshot.connecting = true
      this.snapshot.status = '正在连接并同步魔方'
      let discoveryStarted = false
      stage = '订阅蓝牙事件'
      client.on('BLEConnectionStateChange', (state: ble.BLEConnectionChangeState) => {
        if (token !== this.session) return
        if (state.state === constant.ProfileConnectionState.STATE_CONNECTED) {
          if (discoveryStarted) return
          discoveryStarted = true
          this.discover(client, token).catch((error: Error) => this.fail(token, error.message))
        } else if (state.state === constant.ProfileConnectionState.STATE_DISCONNECTED) {
          this.fail(token, '连接已断开，请唤醒魔方后重新连接')
        }
      })
      client.on('BLECharacteristicChange', (characteristic: ble.BLECharacteristic) => {
        if (token !== this.session || characteristic.characteristicUuid.toLowerCase() !== this.notifyUuid) return
        this.receive(characteristic.characteristicValue, token)
      })
      this.connectTimer = setTimeout(() => this.fail(token,
        '连接或同步超时，请关闭 CubeStation 连接，并检查魔方蓝牙地址后重试'), 15000)
      stage = '建立蓝牙连接'
      client.connect()
      this.publish()
    } catch (error) { this.fail(token, this.errorMessage(stage, error as Error)) }
  }

  private async discover(client: ble.GattClientDevice, token: number): Promise<void> {
    let stage = '发现魔方服务'
    try {
      const services = await client.getServices()
      if (token !== this.session) return
      stage = '识别魔方协议'
      for (const profile of GAN_PROFILES) {
        const service = services.find((item: ble.GattService) => item.serviceUuid.toLowerCase() === profile.service)
        if (service === undefined) continue
        if (this.snapshot.name.startsWith('AiCube') && profile.generation !== 2) {
          throw new Error('当前仅适配 AiCube 的 GAN Gen2 兼容协议')
        }
        const notify = service.characteristics.find((item: ble.BLECharacteristic) =>
          item.characteristicUuid.toLowerCase() === profile.notify)
        const write = service.characteristics.find((item: ble.BLECharacteristic) =>
          item.characteristicUuid.toLowerCase() === profile.write)
        if (notify === undefined || write === undefined) throw new Error('魔方蓝牙特征不完整，暂不支持此固件')
        this.notifyUuid = profile.notify
        this.protocol = new GanCubeProtocol(profile.generation)
        this.writeCharacteristic = write
        this.snapshot.generation = profile.generation
        stage = '订阅魔方转动通知'
        await client.setCharacteristicChangeNotification(notify, true)
        if (token !== this.session) return
        stage = '同步魔方状态'
        await this.send(this.protocol.stateRequest(), token)
        stage = '读取魔方电量'
        await this.send(this.protocol.batteryRequest(), token)
        return
      }
      throw new Error('未找到支持的 GAN Gen2/3/4 服务，此型号或固件暂未适配')
    } catch (error) {
      throw new Error(this.errorMessage(stage, error as Error))
    }
  }

  private send(bytes: Uint8Array, token: number): Promise<void> {
    const operation = this.writeQueue.then(async () => {
      if (token !== this.session || this.client === null || this.crypto === null || this.writeCharacteristic === null) return
      const source = this.writeCharacteristic
      const encrypted = this.crypto.encrypt(bytes)
      const characteristic: ble.BLECharacteristic = {
        serviceUuid: source.serviceUuid, characteristicUuid: source.characteristicUuid,
        characteristicValue: encrypted.buffer as ArrayBuffer, descriptors: source.descriptors
      }
      const writeType = source.properties?.write === false && source.properties?.writeNoResponse === true ?
        ble.GattWriteType.WRITE_NO_RESPONSE : ble.GattWriteType.WRITE
      try {
        await this.client.writeCharacteristicValue(characteristic, writeType)
      } catch (error) {
        throw new Error(this.errorMessage('发送魔方命令', error as Error))
      }
    })
    this.writeQueue = operation.catch(() => {})
    return operation
  }

  refresh(): void {
    if (this.protocol === null || !this.snapshot.connected || this.snapshot.resetting) return
    const token = this.session
    this.send(this.protocol.stateRequest(), token)
      .then(async () => {
        if (this.protocol !== null && token === this.session) await this.send(this.protocol.batteryRequest(), token)
      }).catch((error: Error) => this.fail(token, error.message))
  }

  async resetState(): Promise<void> {
    if (this.protocol === null || !this.snapshot.connected || this.snapshot.resetting) return
    const token = this.session
    this.clearRecovery()
    this.clearReset()
    this.clearOrientation()
    const epoch = this.resetEpoch
    this.protocol.reset()
    this.snapshot.resetting = true
    this.snapshot.synced = false
    this.snapshot.status = '正在重置魔方状态，请保持魔方静止'
    this.moves = []
    this.snapshot.moveCount = 0
    this.publish()
    this.emit({ type: SmartCubeEventType.GAP, serial: -1, move: '', timestamp: cubeNow(),
      cubeTimestamp: -1, battery: -1, position: null, reason: '已请求重置魔方状态，本次智能计时已取消' })
    this.resetTimer = setTimeout(() => {
      if (token === this.session && epoch === this.resetEpoch) this.fail(token, '魔方状态重置超时，请重新连接后重试')
    }, 5000)
    try {
      await this.send(this.protocol.resetStateRequest(), token)
      if (token !== this.session || epoch !== this.resetEpoch || this.protocol === null) return
      this.protocol.reset()
      this.resetAwaitingState = true
      this.requestResetState(token, epoch)
    } catch (error) {
      if (epoch === this.resetEpoch) this.fail(token, (error as Error).message)
    }
  }

  private async requestResetState(token: number, epoch: number): Promise<void> {
    if (token !== this.session || epoch !== this.resetEpoch || this.protocol === null || !this.snapshot.resetting) return
    this.resetRetry = -1
    try {
      await this.send(this.protocol.stateRequest(), token)
      if (token === this.session && epoch === this.resetEpoch && this.snapshot.resetting) {
        this.resetRetry = setTimeout(() => { this.requestResetState(token, epoch) }, 500)
      }
    } catch (error) {
      if (epoch === this.resetEpoch) this.fail(token, (error as Error).message)
    }
  }

  private clearReset(): void {
    this.resetEpoch++
    if (this.resetTimer !== -1) clearTimeout(this.resetTimer)
    if (this.resetRetry !== -1) clearTimeout(this.resetRetry)
    this.resetTimer = -1
    this.resetRetry = -1
    this.resetAwaitingState = false
    this.snapshot.resetting = false
  }

  onBackground(): void {
    this.stopScan()
    if (this.snapshot.connecting) {
      this.disconnect('连接已取消，请返回后重新连接')
      return
    }
    this.emit({ type: SmartCubeEventType.GAP, serial: -1, move: '', timestamp: cubeNow(),
      cubeTimestamp: -1, battery: -1, position: null, reason: '应用进入后台，本次智能计时未保存' })
  }

  private receive(bytes: ArrayBuffer, token: number): void {
    if (this.crypto === null || this.protocol === null) return
    // Ignore notifications queued before the reset write completes. A fresh
    // state read afterwards must confirm the device's solved calibration.
    if (this.snapshot.resetting && !this.resetAwaitingState) return
    try {
      const events = this.protocol.parse(this.crypto.decrypt(new Uint8Array(bytes)), cubeNow())
      for (const event of events) {
        if (token !== this.session) return
        if (event.type === SmartCubeEventType.DISCONNECT) {
          this.fail(token, '魔方主动断开了连接')
          return
        }
        // Pose samples use a separate, throttled store; never publish cube state
        // or notify solve listeners for the high-rate gyro stream.
        if (event.type === SmartCubeEventType.GYRO) {
          this.receiveOrientation(event)
          continue
        }
        if (event.type === SmartCubeEventType.STATE && event.position !== null) {
          const next = new CubeState(event.position)
          const wasResetting = this.snapshot.resetting
          if (wasResetting) {
            if (!next.isSolved()) {
              this.protocol.reset()
              continue
            }
            this.clearReset()
          }
          if (this.cube !== null && this.snapshot.synced && this.cube.facelets() !== next.facelets()) {
            this.emit({ type: SmartCubeEventType.GAP, serial: event.serial, move: '', timestamp: event.timestamp,
              cubeTimestamp: -1, battery: -1, position: null,
              reason: '魔方状态与转动记录不一致，本次智能计时未保存' })
          }
          this.cube = next
          this.snapshot.connected = true
          this.snapshot.connecting = false
          this.snapshot.synced = true
          this.snapshot.status = wasResetting ? '魔方状态已重置为已还原' : '已连接'
          if (this.connectTimer !== -1) clearTimeout(this.connectTimer)
          this.connectTimer = -1
        } else if (this.snapshot.resetting) {
          continue
        } else if (event.type === SmartCubeEventType.MOVE && this.cube !== null && this.snapshot.synced) {
          this.cube.apply(event.move)
          this.moves.push(event.move)
          this.moves = this.moves.slice(-20)
          this.snapshot.moveCount++
          if (this.snapshot.recovering) this.resetRecoveryTimeout(token)
        } else if (event.type === SmartCubeEventType.BATTERY) {
          this.snapshot.battery = event.battery
        } else if (event.type === SmartCubeEventType.RECOVERING) {
          if (!this.snapshot.recovering) {
            this.snapshot.recovering = true
            this.startRecovery(token)
          }
          this.snapshot.status = '正在补全转动记录'
        } else if (event.type === SmartCubeEventType.RECOVERED) {
          this.clearRecovery()
          this.snapshot.status = '已连接'
        } else if (event.type === SmartCubeEventType.GAP) {
          this.clearRecovery()
          this.snapshot.synced = false
          this.snapshot.status = '检测到丢步，正在重新同步'
          if (this.protocol !== null) {
            this.send(this.protocol.stateRequest(), token).catch((error: Error) => this.fail(token, error.message))
          }
        }
        this.publish()
        this.emit(event)
      }
    } catch (error) { this.fail(token, (error as Error).message || '魔方数据解析失败') }
  }

  private clearRecovery(): void {
    this.recoveryEpoch++
    if (this.recoveryTimer !== -1) clearTimeout(this.recoveryTimer)
    if (this.recoveryRetry !== -1) clearTimeout(this.recoveryRetry)
    this.recoveryTimer = -1
    this.recoveryRetry = -1
    this.snapshot.recovering = false
  }

  private async requestRecovery(token: number, epoch: number): Promise<void> {
    if (token !== this.session || epoch !== this.recoveryEpoch || this.protocol === null || !this.snapshot.recovering) return
    this.recoveryRetry = -1
    try {
      for (const command of this.protocol.recoveryRequests()) {
        if (token !== this.session || epoch !== this.recoveryEpoch || !this.snapshot.recovering) return
        await this.send(command, token)
      }
    } catch (error) {
      if (epoch === this.recoveryEpoch) this.fail(token, (error as Error).message)
      return
    }
    // Wait for the GATT writes to complete before scheduling a retry, so a slow
    // radio cannot accumulate obsolete history requests in the write queue.
    if (token === this.session && epoch === this.recoveryEpoch && this.snapshot.recovering) {
      this.recoveryRetry = setTimeout(() => { this.requestRecovery(token, epoch) }, 350)
    }
  }

  private startRecovery(token: number): void {
    this.recoveryEpoch++
    this.requestRecovery(token, this.recoveryEpoch)
    this.resetRecoveryTimeout(token)
  }

  private resetRecoveryTimeout(token: number): void {
    if (this.recoveryTimer !== -1) clearTimeout(this.recoveryTimer)
    const epoch = this.recoveryEpoch
    // Time out only if no ordered moves make progress. Duplicate packets and
    // repeated snapshots do not extend this deadline.
    this.recoveryTimer = setTimeout(() => {
      if (token !== this.session || epoch !== this.recoveryEpoch || this.protocol === null || !this.snapshot.recovering) return
      this.clearRecovery()
      this.protocol.reset()
      this.snapshot.synced = false
      this.snapshot.status = '动作补全超时，正在重新同步'
      this.publish()
      this.emit({ type: SmartCubeEventType.GAP, serial: -1, move: '', timestamp: cubeNow(),
        cubeTimestamp: -1, battery: -1, position: null, reason: '转动记录补全超时，本次智能计时未保存' })
      this.send(this.protocol.stateRequest(), token).catch((error: Error) => this.fail(token, error.message))
    }, 2500)
  }

  private fail(token: number, message: string): void {
    if (token !== this.session) return
    this.disconnect(message)
  }

  disconnect(message: string = '未连接'): void {
    this.stopScan()
    this.clearRecovery()
    this.clearReset()
    this.session++
    this.clearOrientation()
    if (this.connectTimer !== -1) clearTimeout(this.connectTimer)
    this.connectTimer = -1
    const client = this.client
    this.client = null
    this.protocol = null
    this.crypto = null
    this.writeCharacteristic = null
    this.notifyUuid = ''
    this.cube = null
    this.moves = []
    this.writeQueue = Promise.resolve()
    this.snapshot.connected = false
    this.snapshot.connecting = false
    this.snapshot.synced = false
    this.snapshot.battery = -1
    this.snapshot.moveCount = 0
    this.snapshot.status = message
    if (client !== null) {
      try { client.disconnect() } catch (_) {}
      try { client.close() } catch (_) {}
    }
    this.publish()
    this.emit({ type: SmartCubeEventType.DISCONNECT, serial: -1, move: '', timestamp: cubeNow(),
      cubeTimestamp: -1, battery: -1, position: null })
  }
}

export const smartCubeManager = new SmartCubeManager()
