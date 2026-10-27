import { CubeQuaternion, SmartCubeOrientation, SmartCubeSnapshot } from '../bluetooth/BleTypes'
import { createCubeMesh, CubeSurface, projectCube, validFacelets } from '../utils/cube3d'
import { identityOrientation, interpolateOrientation, orientationDot } from '../utils/cubeOrientation'
import { cubeNow, smartCubeManager } from '../bluetooth/SmartCubeManager'

interface CubeTransition { from: string; to: string; move: string }

@Component
export default struct SmartCube3D {
  @Prop @Watch('onSnapshotChanged') snapshot: SmartCubeSnapshot = new SmartCubeSnapshot()
  @Prop viewHeight: number = 220
  @Prop liveOrientation: boolean = true
  @StorageProp('smartCubeOrientation') @Watch('onOrientationChanged') orientation: SmartCubeOrientation = new SmartCubeOrientation()
  @StorageProp('smartCubeFollowGyro') @Watch('onOrientationChanged') followGyro: boolean = true
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private ready: boolean = false
  private widthVp: number = 320
  private yaw: number = -0.6
  private pitch: number = 0.42
  private dragYaw: number = -0.6
  private dragPitch: number = 0.42
  private mesh: CubeSurface[] = []
  private accepted: string = ''
  private acceptedCount: number = -1
  private queue: CubeTransition[] = []
  private active: CubeTransition | null = null
  private startedAt: number = 0
  private duration: number = 90
  private frameTimer: number = -1
  private renderedOrientation: CubeQuaternion = identityOrientation()
  private targetOrientation: CubeQuaternion = identityOrientation()
  private orientationEpoch: number = -1
  private lastFrameAt: number = -1

  aboutToDisappear(): void {
    this.stopAnimation()
    this.mesh = createCubeMesh(this.accepted)
    this.ready = false
    this.lastFrameAt = -1
  }

  private stopAnimation(): void {
    if (this.frameTimer !== -1) clearInterval(this.frameTimer)
    this.frameTimer = -1
    this.active = null
    this.queue = []
  }

  private onSnapshotChanged(): void {
    if (!this.ready) return
    if (!validFacelets(this.snapshot.facelets)) {
      if (!this.snapshot.connected) {
        this.stopAnimation()
        this.mesh = []
        this.accepted = ''
        this.acceptedCount = -1
        this.draw()
      }
      return
    }
    const next = this.snapshot.facelets
    if (next === this.accepted && this.snapshot.moveCount === this.acceptedCount) return
    const moves = this.snapshot.recentMoves.trim().split(/\s+/)
    const move = moves[moves.length - 1]
    const continuous = this.accepted !== '' && this.snapshot.moveCount === this.acceptedCount + 1 &&
      /^[URFDLB](2|')?$/.test(move)
    if (continuous && this.queue.length < 4) {
      this.queue.push({ from: this.accepted, to: next, move: move })
    } else {
      this.stopAnimation()
      this.mesh = createCubeMesh(next)
    }
    this.accepted = next
    this.acceptedCount = this.snapshot.moveCount
    if (this.active === null) this.nextTransition()
    this.draw()
  }

  private nextTransition(): void {
    if (this.queue.length === 0) {
      this.active = null
      return
    }
    this.active = this.queue.shift()!
    this.mesh = createCubeMesh(this.active.from)
    this.startedAt = cubeNow()
    this.duration = this.queue.length > 1 ? 40 : 90
    this.ensureFrames()
  }

  private ensureFrames(): void {
    if (this.ready && this.frameTimer === -1) this.frameTimer = setInterval(() => this.draw(), 16)
  }

  private onOrientationChanged(): void {
    if (!this.ready || !this.liveOrientation) return
    this.targetOrientation = this.followGyro && this.orientation.quaternion !== null ?
      this.orientation.quaternion : identityOrientation()
    if (this.orientationEpoch !== this.orientation.epoch) {
      this.orientationEpoch = this.orientation.epoch
      this.renderedOrientation = this.targetOrientation
      this.yaw = -0.6
      this.pitch = 0.42
    }
    this.draw()
  }

  private resetView(): void {
    this.yaw = -0.6
    this.pitch = 0.42
    if (this.liveOrientation && this.followGyro && this.orientation.quaternion !== null) smartCubeManager.recenterOrientation()
    this.draw()
  }

  private draw(): void {
    if (!this.ready) return
    const ctx = this.ctx
    ctx.clearRect(0, 0, this.widthVp, this.viewHeight)
    const now = cubeNow()
    const delta = this.lastFrameAt < 0 ? 16 : Math.max(1, Math.min(64, now - this.lastFrameAt))
    this.lastFrameAt = now
    let moving = Math.abs(orientationDot(this.renderedOrientation, this.targetOrientation)) < 0.999999
    this.renderedOrientation = moving ? interpolateOrientation(this.renderedOrientation, this.targetOrientation,
      1 - Math.exp(-delta / 40)) : this.targetOrientation
    moving = Math.abs(orientationDot(this.renderedOrientation, this.targetOrientation)) < 0.999999
    let progress = this.active === null ? 0 : Math.min(1, (cubeNow() - this.startedAt) / this.duration)
    if (this.active !== null && progress >= 1) {
      this.mesh = createCubeMesh(this.active.to)
      this.active = null
      this.nextTransition()
      progress = 0
    }
    if (this.active !== null || (moving && this.mesh.length > 0)) this.ensureFrames()
    else if (this.frameTimer !== -1) {
      clearInterval(this.frameTimer)
      this.frameTimer = -1
    }
    if (this.mesh.length === 0) return
    const eased = progress * progress * (3 - 2 * progress)
    const polygons = projectCube(this.mesh, this.yaw, this.pitch, this.widthVp, this.viewHeight,
      this.active === null ? '' : this.active.move, eased, this.renderedOrientation)
    ctx.lineJoin = 'round'
    for (const polygon of polygons) {
      ctx.beginPath()
      ctx.moveTo(polygon.points[0].x, polygon.points[0].y)
      for (let i = 1; i < polygon.points.length; i++) ctx.lineTo(polygon.points[i].x, polygon.points[i].y)
      ctx.closePath()
      ctx.fillStyle = polygon.color
      ctx.fill()
      if (polygon.sticker >= 0) {
        ctx.strokeStyle = 'rgba(0,0,0,0.18)'
        ctx.lineWidth = 0.7
        ctx.stroke()
      }
    }
  }

  build() {
    Column() {
      Row() {
        Text(!this.liveOrientation ? '步骤回放' : this.snapshot.recovering ? '实时状态 · 补步中' :
          this.snapshot.synced ? '实时状态' : '等待状态同步')
          .fontSize(12).fontColor($r('app.color.text_secondary'))
        Blank()
        Text(this.liveOrientation && this.followGyro && this.orientation.quaternion !== null ? '校准姿态' : '复位视角')
          .fontSize(12).fontColor($r('app.color.primary_blue'))
          .padding(4)
          .onClick(() => this.resetView())
      }.width('100%').padding({ left: 12, right: 12, top: 4 })
      Canvas(this.ctx)
        .width('100%').height(this.viewHeight)
        .onReady(() => {
          this.ready = true
          this.onOrientationChanged()
          this.onSnapshotChanged()
          this.draw()
        })
        .onAreaChange((_oldArea: Area, area: Area) => {
          this.widthVp = Number(area.width)
          this.draw()
        })
        .gesture(PanGesture({ direction: PanDirection.All })
          .onActionStart(() => {
            this.dragYaw = this.yaw
            this.dragPitch = this.pitch
          })
          .onActionUpdate((event: GestureEvent) => {
            this.yaw = this.dragYaw + event.offsetX * 0.008
            this.pitch = Math.max(-1.4, Math.min(1.4, this.dragPitch + event.offsetY * 0.008))
            this.draw()
          }))
      Row({ space: 6 }) {
        Text(!this.liveOrientation ? '拖动调整回放视角' : this.orientation.quaternion === null ? '尚未收到姿态数据，可拖动旋转' :
          this.followGyro ? '姿态跟随 · 拖动可调整视角' : '姿态跟随已关闭 · 可拖动旋转')
          .fontSize(10).fontColor($r('app.color.text_hint')).layoutWeight(1)
      }.width('100%').padding({ left: 12, right: 12, bottom: 6 })
    }
    .width('100%')
    .onTouch((event: TouchEvent) => event.stopPropagation())
    .accessibilityText('智能魔方三维实时状态，支持陀螺仪姿态跟随和拖动旋转视角')
  }
}
