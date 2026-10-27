import { CubeType, Penalty, TimerState, SolveRecord, SmartSolveDetails } from '../models/types'
import { ScrambleConfig, PRE_SCRAMBLES, PRE_SCRAMBLE_LABELS, generateScrambleWithConfig, getDefaultLength } from '../utils/scramble'
import { storageHelper } from '../utils/storage'
import { toSunNotation } from '../utils/notation'
import ScrambleVisual from './ScrambleVisual'
import { pasteboard } from '@kit.BasicServicesKit'
import { setKeepScreenOn } from '../utils/windowHelper'
import { SmartCubeEvent, SmartCubeEventType, SmartCubeSnapshot } from '../bluetooth/BleTypes'
import { smartCubeManager, cubeNow } from '../bluetooth/SmartCubeManager'
import { SmartSolveSession } from '../bluetooth/SmartSolveSession'
import { CubeState } from '../bluetooth/CubePosition'
import SmartCube3D from './SmartCube3D'
import { SmartScrambleTracker } from '../bluetooth/SmartScrambleTracker'
import { immersiveButton } from '../utils/immersiveMaterial'

const allCubeTypes: CubeType[] = [
  CubeType.TWO,
  CubeType.THREE,
  CubeType.FOUR,
  CubeType.FIVE,
  CubeType.PYRA,
  CubeType.MEGA,
  CubeType.SKEWB,
  CubeType.SQ1
]

const cubeTypeOptions: SelectOption[] = [
  { value: CubeType.TWO },
  { value: CubeType.THREE },
  { value: CubeType.FOUR },
  { value: CubeType.FIVE },
  { value: CubeType.PYRA },
  { value: CubeType.MEGA },
  { value: CubeType.SKEWB },
  { value: CubeType.SQ1 }
]

// 自定义打乱公式弹窗
@CustomDialog
struct CustomScrambleDialog {
  controller: CustomDialogController = new CustomDialogController({ builder: () => {} })
  onApply: (scramble: string) => void = () => {}
  @State scrambleText: string = ''

  build() {
    Column() {
      Text('自定义打乱公式')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 20 })

      TextArea({ text: this.scrambleText, placeholder: '输入或粘贴打乱公式，例如：R U R\' F R\' F\' U2 ...' })
        .width('100%')
        .height(100)
        .fontSize(14)
        .fontFamily('monospace')
        .onChange((value: string) => {
          this.scrambleText = value
        })

      Row() {
        /*
        Button('粘贴')
          .fontSize(14)
          .height(36)
          .backgroundColor($r('app.color.background_card'))
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            try {
              const sysPaste: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard()
              const pasteData: pasteboard.PasteData = sysPaste.getDataSync()
              const text: string = pasteData.getPrimaryText()
              if (text.length > 0) {
                this.scrambleText = text
              }
            } catch (e) {
              // 剪贴板无内容或读取失败，静默处理
            }
          })

        Blank()
*/
        Button('取消')
          .fontSize(14)
          .height(36)
          .backgroundColor($r('app.color.background_card'))
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            if (this.controller) {
              this.controller.close()
            }
          })
        Blank()
        Button('应用')
          .fontSize(14)
          .height(36)
          .backgroundColor($r('app.color.primary_blue'))
          .fontColor('#FFFFFF')
          .margin({ left: 8 })
          .onClick(() => {
            const trimmed: string = this.scrambleText.trim()
            if (trimmed.length > 0) {
              this.onApply(trimmed)
            }
            if (this.controller) {
              this.controller.close()
            }
          })
      }
      .width('100%')
      .margin({ top: 16 })
    }
    .padding(24)
    .width('90%')
    .borderRadius(16)
    .backgroundColor($r('app.color.dialog_bg'))
    .backdropBlur(20)
  }
}

// 公式生成设置弹窗（使用 @Prop 接收初始值，通过回调返回结果）
@CustomDialog
struct ScrambleSettingDialog {
  controller: CustomDialogController = new CustomDialogController({ builder: () => {} })
  cubeType: CubeType = CubeType.THREE
  initLength: number = 0
  initPreIndex: number = 0
  onApply: (length: number, preIndex: number) => void = () => {}

  @State editLength: number = 0
  @State editPreIndex: number = 0
  @State lengthText: string = ''

  aboutToAppear(): void {
    this.editLength = this.initLength > 0 ? this.initLength : getDefaultLength(this.cubeType)
    this.editPreIndex = this.initPreIndex
    this.lengthText = this.editLength.toString()
  }

  build() {
    Column() {
      Text('公式生成设置')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 20 })

      // 魔方类型显示（只读）
      Row() {
        Text('魔方类型')
          .fontSize(16)
        Blank()
        Text(this.cubeType)
          .fontSize(16)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .margin({ bottom: 16 })

      // 打乱步长
      Row() {
        Text('打乱步长')
          .fontSize(16)
        Blank()
        TextInput({ text: this.lengthText, placeholder: '步数' })
          .type(InputType.Number)
          .width(80)
          .height(36)
          .fontSize(16)
          .textAlign(TextAlign.Center)
          .onChange((value: string) => {
            this.lengthText = value
            const parsed: number = parseInt(value)
            if (!isNaN(parsed) && parsed > 0 && parsed <= 99) {
              this.editLength = parsed
            }
          })
      }
      .width('100%')
      .margin({ bottom: 8 })

      Text(`默认: ${getDefaultLength(this.cubeType)} 步`)
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
        .alignSelf(ItemAlign.End)
        .margin({ bottom: 16 })

      // 前缀旋转
      Row() {
        Text('前缀旋转')
          .fontSize(16)
      }
      .width('100%')
      .margin({ bottom: 8 })

      // 前缀旋转网格选择
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(PRE_SCRAMBLE_LABELS, (label: string, index: number) => {
          Text(label)
            .fontSize(13)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .margin(3)
            .borderRadius(16)
            .backgroundColor(this.editPreIndex === index ? $r('app.color.primary_blue') : $r('app.color.background_card'))
            .fontColor(this.editPreIndex === index ? '#FFFFFF' : $r('app.color.text_primary'))
            .onClick(() => {
              this.editPreIndex = index
            })
        }, (label: string, index: number) => index.toString())
      }
      .width('100%')
      .margin({ bottom: 20 })

      // 按钮
      Row() {
        Button('重置默认')
          .fontSize(14)
          .height(36)
          .backgroundColor($r('app.color.background_card'))
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            this.editLength = getDefaultLength(this.cubeType)
            this.editPreIndex = 0
            this.lengthText = this.editLength.toString()
          })

        Blank()

        Button('取消')
          .fontSize(14)
          .height(36)
          .backgroundColor($r('app.color.background_card'))
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            this.controller.close()
          })

        Button('应用')
          .fontSize(14)
          .height(36)
          .backgroundColor($r('app.color.primary_blue'))
          .fontColor('#FFFFFF')
          .margin({ left: 8 })
          .onClick(() => {
            this.onApply(this.editLength, this.editPreIndex)
            this.controller.close()
          })
      }
      .width('100%')
    }
    .padding(24)
    .width('90%')
    .borderRadius(16)
    .backgroundColor($r('app.color.dialog_bg'))
    .backdropBlur(20)
  }
}

// 惩罚选择弹窗
@CustomDialog
struct PenaltyDialog {
  controller: CustomDialogController = new CustomDialogController({ builder: () => {} })
  onPenalty: (penalty: Penalty) => void = () => {}
  onDiscard: () => void = () => {}

  @StorageProp('penaltyTimeDisplay') penaltyTimeDisplay: string = ''

  build() {
    Column() {
      Text(this.penaltyTimeDisplay)
        .fontSize(36)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .margin({ bottom: 24 })

      Row() {
        Button('无')
          .fontSize(16)
          .layoutWeight(1)
          .height(44)
          .backgroundColor($r('app.color.background_card'))
          .fontColor($r('app.color.text_primary'))
          .borderRadius(12)
          .onClick(() => {
            this.onPenalty(Penalty.NONE)
            this.controller.close()
          })

        Button('+2')
          .fontSize(16)
          .layoutWeight(1)
          .height(44)
          .backgroundColor($r('app.color.background_card'))
          .fontColor('#FF9500')
          .borderRadius(12)
          .margin({ left: 12 })
          .onClick(() => {
            this.onPenalty(Penalty.PLUS_TWO)
            this.controller.close()
          })

        Button('DNF')
          .fontSize(16)
          .layoutWeight(1)
          .height(44)
          .backgroundColor($r('app.color.background_card'))
          .fontColor('#FF3B30')
          .borderRadius(12)
          .margin({ left: 12 })
          .onClick(() => {
            this.onPenalty(Penalty.DNF)
            this.controller.close()
          })
      }
      .width('100%')
      .margin({ bottom: 16 })

      Button('放弃计时')
        .fontSize(15)
        .height(40)
        .backgroundColor($r('app.color.background_card'))
        .fontColor($r('app.color.text_secondary'))
        .borderRadius(12)
        .width('100%')
        .onClick(() => {
          this.onDiscard()
          this.controller.close()
        })
    }
    .padding(24)
    .width('82%')
    .borderRadius(16)
    .backgroundColor($r('app.color.dialog_bg'))
    .backdropBlur(20)
  }
}

@Component
export default struct TimerPage {
  @Watch('onCubeTypeChanged')
  @Link currentCubeType: CubeType
  @Link isTimerRunning: boolean
  @Prop @Watch('onActiveChanged') isActive: boolean = true
  onRecordAdded?: () => void
  @State timerState: TimerState = TimerState.IDLE
  @State @Watch('onSmartScrambleChanged') currentScramble: string = ''
  @State displayTime: string = '0.000'
  @State timerColor: ResourceColor = $r('app.color.timer_default')
  @State lastTimeHint: string = ''
  @StorageProp('observationEnabled') observationEnabled: boolean = true
  @StorageProp('showScramble') @Watch('onSmartModeChanged') showScramble: boolean = true
  @StorageProp('scrambleNotation') scrambleNotation: string = 'english'
  @StorageProp('showPenaltyDialog') showPenaltyDialog: boolean = false
  @State observationTimeLeft: number = 15
  @Watch('onScrambleConfigChanged')
  @State scrambleLength: number = 0
  @Watch('onScrambleConfigChanged')
  @State preScrambleIndex: number = 0
  @State isCustomScramble: boolean = false
  @StorageProp('appliedScrambleCounter') @Watch('onAppliedScrambleCounterChanged') appliedScrambleCounter: number = 0
  @StorageProp('smartCubeSnapshot') smartCube: SmartCubeSnapshot = new SmartCubeSnapshot()
  @StorageLink('smartCubeAutoTiming') @Watch('onSmartModeChanged') smartAutoTiming: boolean = true
  @State smartArmed: boolean = false
  @State smartGuideMoves: string[] = []
  @State smartGuideCompleted: number = 0
  @State smartGuideError: boolean = false
  @State smartGuidePaused: boolean = false
  @State pageHeight: number = 760
  @State smartHint: string = '按公式依次打乱，完成后下一转自动开始'
  private smartSession: SmartSolveSession = new SmartSolveSession()
  private smartGuide: SmartScrambleTracker = new SmartScrambleTracker()
  private smartGuideInitialized: boolean = false
  private smartListener = (event: SmartCubeEvent): void => this.onSmartCubeEvent(event)

  private startTime: number = 0
  private elapsedTime: number = 0
  private timerId: number = -1
  private holdTimer: number = -1
  private observationTimerId: number = -1
  private isReady: boolean = false
  private customScrambleDialogController: CustomDialogController = new CustomDialogController({
    builder: CustomScrambleDialog({
      onApply: (scramble: string): void => {
        this.applyCustomScramble(scramble)
      }
    }),
    alignment: DialogAlignment.Center,
    customStyle: true
  })
  private pendingPenaltyRecordId: string = ''
  // 惩罚选择弹窗控制器（成员属性，避免局部变量导致的 controller 注入失败）
  private penaltyDialogController: CustomDialogController = new CustomDialogController({
    builder: PenaltyDialog({
      onPenalty: (penalty: Penalty): void => {
        this.applyPenaltyAction(penalty)
      },
      onDiscard: (): void => {
        this.discardRecordAction()
      }
    }),
    alignment: DialogAlignment.Center,
    customStyle: true
  })

  aboutToAppear(): void {
    smartCubeManager.init()
    smartCubeManager.subscribe(this.smartListener)
    this.regenerateScramble()
  }

  aboutToDisappear(): void {
    smartCubeManager.unsubscribe(this.smartListener)
    this.cancelSmartSolve('智能计时已取消')
    this.setKeepScreenOn(false)
  }

  private isSmartMode(): boolean {
    return this.smartAutoTiming && smartCubeManager.getSnapshot().connected && this.currentCubeType === CubeType.THREE
  }

  private onSmartModeChanged(): void {
    this.cancelSmartSolve('智能计时已取消')
    this.resetSmartGuide()
  }

  private onActiveChanged(): void {
    if (!this.isActive) this.cancelSmartSolve('已离开计时页，本次智能计时未保存')
    else this.resetSmartGuide()
  }

  private onSmartScrambleChanged(): void {
    this.cancelSmartSolve('打乱公式已改变，请按新公式打乱')
    this.resetSmartGuide()
  }

  private resetSmartGuide(): void {
    this.smartGuide.configure(this.currentScramble)
    this.smartGuideInitialized = false
    this.smartGuideMoves = this.smartGuide.moves.slice()
    this.smartGuideCompleted = 0
    this.smartGuideError = false
    this.smartGuidePaused = false
    this.advanceSmartGuide()
  }

  private advanceSmartGuide(event?: SmartCubeEvent): void {
    if (!this.isActive || !this.isSmartMode() || this.smartArmed || this.smartGuidePaused || this.isTimerRunning) return
    const snapshot = smartCubeManager.getSnapshot()
    if (!snapshot.synced || snapshot.resetting) {
      this.smartHint = '请等待魔方状态同步完成'
      return
    }
    if (!this.showScramble) {
      this.smartHint = '自由打乱后点准备，下一次转动开始计时'
      return
    }
    const facelets = smartCubeManager.currentFacelets()
    if (!this.smartGuideInitialized) {
      this.smartGuide.synchronize(facelets)
      this.smartGuideInitialized = true
    } else if (event?.type === SmartCubeEventType.MOVE) {
      this.smartGuide.accept(event.move, facelets)
    } else if (snapshot.solved && !this.smartGuide.started) {
      this.smartGuide.synchronize(facelets)
    }
    this.smartGuideCompleted = this.smartGuide.completed
    this.smartGuideError = this.smartGuide.error !== '' && this.smartGuide.started
    this.smartHint = this.smartGuide.hint()
    if (this.smartGuide.ready) {
      if (snapshot.recovering) this.smartHint = '打乱完成，正在校验转动记录'
      else this.prepareSmartSolve()
    }
  }

  private cancelSmartSolve(message: string): void {
    if (!this.smartArmed && !this.smartSession.armed && !this.smartSession.running) return
    this.smartSession.cancel()
    this.smartArmed = false
    if (this.timerId !== -1) clearInterval(this.timerId)
    this.timerId = -1
    this.isTimerRunning = false
    this.resetToIdle()
    this.setKeepScreenOn(false)
    this.smartHint = message
    this.lastTimeHint = message
  }

  private armSmartSolve(): void {
    if (this.smartArmed) {
      this.cancelSmartSolve('已取消准备')
      this.smartGuidePaused = true
      return
    }
    if (this.showScramble) {
      this.resetSmartGuide()
      return
    }
    this.prepareSmartSolve()
  }

  private prepareSmartSolve(): void {
    if (this.isTimerRunning || !this.isSmartMode()) return
    const snapshot = smartCubeManager.getSnapshot()
    const facelets = smartCubeManager.currentFacelets()
    if (!snapshot.synced || snapshot.recovering || facelets === '') {
      this.smartHint = '请等待魔方状态同步完成'
      return
    }
    if (snapshot.solved) {
      this.smartHint = '请先打乱魔方'
      return
    }
    if (this.showScramble) {
      try {
        if (CubeState.fromScramble(this.currentScramble).facelets() !== facelets) {
          this.smartHint = '实体状态与公式不一致；自由打乱可先在设置关闭“显示打乱公式”'
          return
        }
      } catch (_) {
        this.smartHint = '智能计时仅支持三阶外层转动公式'
        return
      }
    }
    this.resetToIdle()
    this.smartSession.arm(facelets, this.showScramble ? this.currentScramble : '', snapshot.name)
    this.smartArmed = true
    this.timerColor = $r('app.color.timer_go')
    this.smartHint = '已准备，下一次转动开始计时'
    this.setKeepScreenOn(true)
  }

  private onSmartCubeEvent(event: SmartCubeEvent): void {
    if (!this.isActive) {
      this.cancelSmartSolve('已离开计时页，本次智能计时未保存')
      return
    }
    // DISCONNECT is published after connected becomes false, so handle it
    // before the mode guard to stop an already running smart timer.
    if (event.type === SmartCubeEventType.DISCONNECT) {
      this.cancelSmartSolve(event.reason || '魔方已断开，本次智能计时未保存')
      this.smartGuideInitialized = false
      return
    }
    if (!this.isSmartMode()) return
    if (!this.smartArmed) {
      if (event.type === SmartCubeEventType.GAP) {
        this.smartGuideInitialized = false
        this.smartHint = event.reason || '请等待重新同步魔方状态'
      } else if (event.type === SmartCubeEventType.MOVE || event.type === SmartCubeEventType.STATE ||
        event.type === SmartCubeEventType.RECOVERED) this.advanceSmartGuide(event)
      // The scramble's final turn only arms. The next event starts the solve.
      return
    }
    const wasRunning = this.smartSession.running
    const snapshot = smartCubeManager.getSnapshot()
    const completed = this.smartSession.accept(event, snapshot.solved, !snapshot.recovering)
    if (completed) {
      const details: SmartSolveDetails = {
        deviceName: this.smartSession.deviceName,
        initialFacelets: this.smartSession.initialFacelets,
        moves: this.smartSession.moves.slice(),
        timestamps: this.smartSession.timestamps.slice(),
        estimatedMoves: this.smartSession.estimatedMoves.slice(),
        timingEstimated: this.smartSession.estimated
      }
      this.smartArmed = false
      this.finishTimer(this.smartSession.elapsed, this.smartSession.scramble, details)
      this.resetSmartGuide()
      this.smartHint = this.smartSession.estimated ? '已复原并保存（含补步，时间估算）' :
        this.showScramble ? '已复原并保存；按下一组公式打乱即可' : '已复原并保存；下一次打乱后点准备'
      return
    }
    if (!this.smartSession.armed) {
      this.cancelSmartSolve(this.smartSession.failureReason || '本次智能计时已取消')
      this.smartGuidePaused = true
    } else if (!wasRunning && this.smartSession.running) {
      this.startTimer(this.smartSession.startedAt, true)
      this.smartHint = '智能计时中，复原后自动停止'
    }
  }

  /**
   * 控制屏幕常亮
   */
  private setKeepScreenOn(on: boolean): void {
    setKeepScreenOn(on)
  }

  /**
   * 魔方类型变更时重新生成打乱
   */
  private onCubeTypeChanged(): void {
    this.cancelSmartSolve('魔方类型已改变，智能计时已取消')
    this.regenerateScramble()
  }

  /**
   * 打乱配置变更时重新生成打乱
   */
  private onScrambleConfigChanged(): void {
    this.regenerateScramble()
  }

  /**
   * 监听应用打乱公式计数器变化，从AppStorage读取公式并应用
   */
  private onAppliedScrambleCounterChanged(): void {
    if (this.appliedScrambleCounter > 0) {
      const scramble: string = AppStorage.get<string>('appliedScramble') ?? ''
      if (scramble.length > 0) {
        this.applyCustomScramble(scramble)
      }
    }
  }

  /**
   * 应用自定义打乱公式
   */
  private applyCustomScramble(scramble: string): void {
    this.cancelSmartSolve('打乱公式已改变，请重新准备')
    this.currentScramble = scramble
    this.isCustomScramble = true
  }

  /**
   * 打开自定义打乱公式弹窗
   */
  private openCustomScrambleDialog(): void {
    this.customScrambleDialogController.open()
  }

  /**
   * 根据当前配置重新生成打乱公式
   */
  private regenerateScramble(): void {
    this.cancelSmartSolve('打乱公式已改变，请重新准备')
    this.isCustomScramble = false
    const preStr: string =
      this.preScrambleIndex > 0 && this.preScrambleIndex < PRE_SCRAMBLES.length
        ? PRE_SCRAMBLES[this.preScrambleIndex]
        : ''
    const config: ScrambleConfig = {
      length: this.scrambleLength,
      preScramble: preStr
    } as ScrambleConfig
    this.currentScramble = generateScrambleWithConfig(this.currentCubeType, config)
  }

  /**
   * 打开公式生成设置弹窗
   */
  private openScrambleDialog(): void {
    const curLen: number = this.scrambleLength
    const curPre: number = this.preScrambleIndex
    const curType: CubeType = this.currentCubeType
    const controller: CustomDialogController = new CustomDialogController({
      builder: ScrambleSettingDialog({
        cubeType: curType,
        initLength: curLen,
        initPreIndex: curPre,
        onApply: (length: number, preIndex: number): void => {
          this.scrambleLength = length
          this.preScrambleIndex = preIndex
        }
      }),
      alignment: DialogAlignment.Center,
      customStyle: true
    })
    controller.open()
  }

  /**
   * 格式化时间显示
   * ms < 60000: 显示 SS.mmm (如 "12.345")
   * ms >= 60000: 显示 M:SS.mmm (如 "1:05.234")
   */
  private formatTime(ms: number): string {
    const totalSeconds = ms / 1000
    if (totalSeconds < 60) {
      return totalSeconds.toFixed(3)
    }
    const minutes = Math.floor(totalSeconds / 60)
    const seconds = totalSeconds - minutes * 60
    const secondsStr = seconds < 10 ? '0' + seconds.toFixed(3) : seconds.toFixed(3)
    return minutes + ':' + secondsStr
  }

  /**
   * 重置到 IDLE 状态
   */
  private resetToIdle(): void {
    this.timerState = TimerState.IDLE
    this.timerColor = $r('app.color.timer_default')
    this.isReady = false
    this.displayTime = '0.000'
    if (this.holdTimer !== -1) {
      clearTimeout(this.holdTimer)
      this.holdTimer = -1
    }
    this.clearObservationTimer()
  }

  /**
   * 开始WCA观察阶段
   */
  private startObservation(): void {
    this.timerState = TimerState.OBSERVING
    this.setKeepScreenOn(true)
    this.observationTimeLeft = 15
    this.timerColor = $r('app.color.timer_ready')
    this.observationTimerId = setInterval(() => {
      this.observationTimeLeft--
      if (this.observationTimeLeft <= 0) {
        this.endObservation()
      }
    }, 1000)
  }

  /**
   * 结束观察阶段，开始计时
   */
  private endObservation(): void {
    this.clearObservationTimer()
    this.startTimer()
  }

  /**
   * 清除观察倒计时
   */
  private clearObservationTimer(): void {
    if (this.observationTimerId !== -1) {
      clearInterval(this.observationTimerId)
      this.observationTimerId = -1
    }
  }

  /**
   * 处理触摸事件
   */
  private handleTouch(event: TouchEvent): void {
    if (this.smartArmed || this.isSmartMode()) return
    switch (this.timerState) {
      case TimerState.IDLE:
        this.handleIdleTouch(event)
        break
      case TimerState.OBSERVING:
        this.handleObservingTouch(event)
        break
      case TimerState.READY:
        this.handleReadyTouch(event)
        break
      case TimerState.RUNNING:
        this.handleRunningTouch(event)
        break
      case TimerState.STOPPED:
        this.handleStoppedTouch(event)
        break
      default:
        break
    }
  }

  /**
   * 处理键盘事件，空格键控制计时，逻辑与触控相同
   */
  private handleKeyEvent(event: KeyEvent): void {
    if (event.keyText === ' ') {
      if (event.type === 0) {
        this.handleTouch({ type: TouchType.Down } as TouchEvent)
      } else if (event.type === 1) {
        this.handleTouch({ type: TouchType.Up } as TouchEvent)
      }
      event.stopPropagation()
    }
  }

  /**
   * OBSERVING 状态下的触摸处理：单击跳过观察，直接开始计时
   */
  private handleObservingTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.endObservation()
    }
  }

  /**
   * IDLE 状态下的触摸处理
   */
  private handleIdleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (this.observationEnabled) {
        // 启用观察功能，直接进入观察阶段
        this.startObservation()
      } else {
        // 未启用观察功能，进入 READY 状态，显示红色
        this.timerState = TimerState.READY
        this.timerColor = $r('app.color.timer_ready')
        this.isReady = false

        // 启动 300ms 长按检测
        this.holdTimer = setTimeout(() => {
          this.timerColor = $r('app.color.timer_go')
          this.isReady = true
        }, 300)
      }
    }
  }

  /**
   * READY 状态下的触摸处理
   */
  private handleReadyTouch(event: TouchEvent): void {
    if (event.type === TouchType.Up) {
      if (this.isReady) {
        // 持续按住超过 300ms，松手开始计时
        if (this.holdTimer !== -1) {
          clearTimeout(this.holdTimer)
          this.holdTimer = -1
        }
        this.startTimer()
      } else {
        // 不满 300ms 就松手，取消，回到 IDLE
        if (this.holdTimer !== -1) {
          clearTimeout(this.holdTimer)
          this.holdTimer = -1
        }
        this.timerState = TimerState.IDLE
        this.timerColor = $r('app.color.timer_default')
        this.isReady = false
      }
    }
  }

  /**
   * 开始计时
   */
  private startTimer(startedAt: number = Date.now(), smart: boolean = false): void {
    this.timerState = TimerState.RUNNING
    this.isTimerRunning = true
    this.setKeepScreenOn(true)
    this.timerColor = $r('app.color.timer_default')
    this.startTime = startedAt

    this.timerId = setInterval(() => {
      const elapsed = (smart ? cubeNow() : Date.now()) - this.startTime
      this.displayTime = this.formatTime(elapsed)
    }, 10)
  }

  /**
   * RUNNING 状态下的触摸处理
   */
  private handleRunningTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.finishTimer(Date.now() - this.startTime, this.currentScramble)
    }
  }

  private finishTimer(elapsed: number, scramble: string, smartCube?: SmartSolveDetails): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId)
      this.timerId = -1
    }

    this.elapsedTime = elapsed
    this.timerState = TimerState.STOPPED
    this.isTimerRunning = false
    this.setKeepScreenOn(false)
    this.displayTime = this.formatTime(this.elapsedTime)

    // 先保存记录（默认无惩罚）
    const record: SolveRecord = {
      id: Date.now().toString(),
      time: this.elapsedTime,
      scramble: scramble,
      cubeType: this.currentCubeType,
      date: Date.now(),
      penalty: Penalty.NONE,
      smartCube: smartCube
    }
    storageHelper.addRecord(record)

    if (this.onRecordAdded) {
      this.onRecordAdded()
    }

    this.lastTimeHint = this.formatTime(this.elapsedTime)

    // 生成下一组打乱
    if (!this.isCustomScramble) {
      this.regenerateScramble()
    }

    // 如果启用了惩罚弹窗，弹出 CustomDialog
    if (this.showPenaltyDialog) {
      this.pendingPenaltyRecordId = record.id
      AppStorage.setOrCreate<string>('penaltyTimeDisplay', this.formatTime(this.elapsedTime))
      this.penaltyDialogController.open()
    }
  }

  /**
   * 惩罚更新操作（供 CustomDialog 回调）
   */
  private applyPenaltyAction(penalty: Penalty): void {
    if (this.pendingPenaltyRecordId !== '') {
      const records = storageHelper.getRecords(this.currentCubeType)
      const record = records.find(r => r.id === this.pendingPenaltyRecordId)
      if (record) {
        record.penalty = penalty
        storageHelper.updateRecord(record)
        if (this.onRecordAdded) {
          this.onRecordAdded()
        }
      }
    }
    this.pendingPenaltyRecordId = ''
  }

  /**
   * 放弃计时操作（供 CustomDialog 回调）
   */
  private discardRecordAction(): void {
    if (this.pendingPenaltyRecordId !== '') {
      storageHelper.deleteRecord(this.pendingPenaltyRecordId)
      if (this.onRecordAdded) {
        this.onRecordAdded()
      }
    }
    this.pendingPenaltyRecordId = ''
  }

  /**
   * STOPPED 状态下的触摸处理
   */
  private handleStoppedTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (this.observationEnabled) {
        // 启用观察功能，直接进入观察阶段
        this.timerState = TimerState.IDLE
        this.startObservation()
      } else {
        // 切回 IDLE 流程的开始
        this.timerState = TimerState.IDLE
        this.handleIdleTouch(event)
      }
    }
  }

  build() {
    Stack({ alignContent:Alignment.Top }) {
      Column() {
        // 魔方类型切换（计时页内嵌，与设置页联动）

        // 顶部：打乱公式显示区域 + 操作按钮（受开关控制）
        if (this.showScramble) {
          Column() {
            // 安全区：阻止触摸事件冒泡到计时区域
            Row() {
              // 自定义公式标签
              if (this.isCustomScramble) {
                Text('自定义')
                  .fontSize(11)
                  .fontColor('#FFFFFF')
                  .backgroundColor($r('app.color.primary_blue'))
                  .borderRadius(8)
                  .padding({
                    left: 6,
                    right: 6,
                    top: 2,
                    bottom: 2
                  })
              }

              Blank()

              // 自定义输入按钮
              Text('\u270E')
                .fontSize(20)
                .fontColor($r('app.color.text_secondary'))
                .padding(8)
                .onClick(() => {
                  this.openCustomScrambleDialog()
                })

              // 重新生成按钮
              Text('\u21BB')
                .fontSize(22)
                .fontColor($r('app.color.text_secondary'))
                .padding(8)
                .onClick(() => {
                  this.regenerateScramble()
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12 })
            .onTouch((event: TouchEvent) => {
              event.stopPropagation()
            })

            Text() {
              if (this.isSmartMode() && this.smartGuide.valid) {
                ForEach(this.smartGuideMoves, (move: string, index: number) => {
                  Span((this.scrambleNotation === 'sun' ? toSunNotation(move) : move) + ' ')
                    .fontColor(index < this.smartGuideCompleted ? $r('app.color.timer_go') :
                      index === this.smartGuideCompleted ? this.smartGuideError ? '#FF3B30' :
                        $r('app.color.primary_blue') : $r('app.color.text_primary'))
                    .fontWeight(index === this.smartGuideCompleted ? FontWeight.Bold : FontWeight.Normal)
                }, (move: string, index: number) => index.toString())
              } else {
                Span(this.scrambleNotation === 'sun' ? toSunNotation(this.currentScramble) : this.currentScramble)
              }
            }
              .fontSize(16)
              .textAlign(TextAlign.Center)
              .padding({
                left: 20,
                right: 20,
                top: 4,
                bottom: 4
              })
              .width('100%')
          }
        }

        // 魔方打乱状态图（计时期间隐藏）
        if (this.smartCube.connected && this.currentCubeType === CubeType.THREE) {
          SmartCube3D({ snapshot: this.smartCube, viewHeight: this.pageHeight < 700 ? 90 : 170 })
        } else if (this.showScramble) {
          if (this.timerState !== TimerState.RUNNING) {
            ScrambleVisual({ scramble: this.currentScramble, cubeType: this.currentCubeType })
          }
        }

        // 中间：计时器显示（占据大部分空间）
        Column() {
          if (this.timerState === TimerState.OBSERVING) {
            // WCA观察阶段：显示倒计时
            Text('观察中')
              .fontSize(18)
              .fontColor($r('app.color.text_secondary'))
              .margin({ bottom: 8 })
            Text(this.observationTimeLeft.toString())
              .fontSize(80)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.observationTimeLeft <= 5 ? $r('app.color.timer_ready') : $r('app.color.timer_go'))
            Text('点击跳过观察')
              .fontSize(14)
              .fontColor($r('app.color.text_hint'))
              .margin({ top: 12 })
          } else {
            Text(this.displayTime)
              .fontSize(this.smartCube.connected && this.pageHeight < 700 ? 56 : 72)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.timerColor)
          }
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .width('100%')

        // 底部：上一次成绩或提示信息
        if (this.smartCube.connected && this.currentCubeType === CubeType.THREE) {
          Column({ space: 8 }) {
            Row({ space: 10 }) {
              Text('自动计时').fontSize(14)
              Toggle({ type: ToggleType.Switch, isOn: this.smartAutoTiming })
                .onChange((value: boolean) => {
                  this.smartAutoTiming = value
                  storageHelper.setSmartCubeAutoTiming(value)
                })
            }
            if (this.smartAutoTiming) {
              if (this.pageHeight >= 700) {
                Text(`${this.smartCube.name} · ${this.smartCube.battery < 0 ? '电量读取中' : this.smartCube.battery + '%'}`)
                  .fontSize(13).fontColor($r('app.color.text_secondary'))
              }
              Text(this.smartHint).fontSize(13).textAlign(TextAlign.Center)
                .fontColor($r('app.color.text_hint'))
              if (this.pageHeight >= 700) {
                Text(this.smartCube.recentMoves).fontSize(14).fontFamily('monospace')
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              Button(this.smartArmed ? (this.isTimerRunning ? '放弃本次' : '取消准备') :
                this.showScramble ? this.smartGuidePaused ? '恢复自动计时' : '重新检测打乱' : '准备智能计时')
                .height(36).attributeModifier(immersiveButton)
                .onClick(() => this.armSmartSolve())
              if (this.pageHeight >= 700) {
                Text('智能模式不启用手动观察倒计时').fontSize(11).fontColor($r('app.color.text_hint'))
              }
            } else {
              Text('已关闭自动计时，可使用触摸或空格计时').fontSize(12).fontColor($r('app.color.text_hint'))
            }
          }
          .padding({ left: 20, right: 20, bottom: 12 }).width('100%')
          .onTouch((event: TouchEvent) => event.stopPropagation())
        }
        Text(this.lastTimeHint)
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
          .margin({ bottom: this.smartCube.connected ? 90 : 120 })
      }
      .width('100%')
      .height('100%')
      .focusable(true)
      .defaultFocus(true)
      .onTouch((event: TouchEvent) => {
        this.handleTouch(event)
      })
      .onKeyEvent((event: KeyEvent) => {
        this.handleKeyEvent(event)
      })
      Row() {
        Select(cubeTypeOptions)
          .enabled(!this.isTimerRunning)
          .selected(allCubeTypes.indexOf(this.currentCubeType))
          .value(this.currentCubeType)
          .font({ size: 14 })
          .fontColor($r('app.color.text_primary'))
          .onSelect((index: number) => {
            this.currentCubeType = allCubeTypes[index]
            storageHelper.setCurrentCubeType(allCubeTypes[index])
          })
      }
      .align(Alignment.Top)

    }
    .onAreaChange((_oldArea: Area, area: Area) => this.pageHeight = Number(area.height))
  }
}
