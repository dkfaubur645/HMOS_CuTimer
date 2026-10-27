import { pasteboard } from '@kit.BasicServicesKit'
import { SmartSolveDetails, SmartSolveStep } from '../models/types'
import { SmartCubeSnapshot } from '../bluetooth/BleTypes'
import { formatStepTime, SmartSolveTimeline } from '../utils/smartSolveTimeline'
import { immersiveButton } from '../utils/immersiveMaterial'
import SmartCube3D from './SmartCube3D'

@Component
export default struct SmartSolveRecord {
  @Prop @Watch('reload') details: SmartSolveDetails = {
    deviceName: '', initialFacelets: '', moves: [], timestamps: []
  }
  @Prop @Watch('reload') duration: number = 0
  @State @Watch('onSheetChanged') showSteps: boolean = false
  @State steps: SmartSolveStep[] = []
  @State currentStep: number = 0
  @State playing: boolean = false
  @State replay: SmartCubeSnapshot = new SmartCubeSnapshot()
  private timeline: SmartSolveTimeline = new SmartSolveTimeline(this.details, this.duration)
  private playbackTimer: number = -1
  private stepScroller: Scroller = new Scroller()

  aboutToAppear(): void { this.reload() }
  aboutToDisappear(): void { this.stopPlayback() }

  private reload(): void {
    this.stopPlayback()
    this.timeline = new SmartSolveTimeline(this.details, this.duration)
    this.steps = this.timeline.steps.slice()
    this.selectStep(0)
  }

  private onSheetChanged(): void {
    if (!this.showSteps) this.stopPlayback()
  }

  private stopPlayback(): void {
    if (this.playbackTimer !== -1) clearTimeout(this.playbackTimer)
    this.playbackTimer = -1
    this.playing = false
  }

  private selectStep(index: number, pause: boolean = true): void {
    if (pause) this.stopPlayback()
    this.currentStep = Math.max(0, Math.min(this.steps.length, Math.round(index)))
    const next = new SmartCubeSnapshot()
    next.connected = true
    next.synced = this.timeline.replayable
    next.facelets = this.timeline.faceletsAt(this.currentStep)
    next.moveCount = this.currentStep
    next.recentMoves = this.timeline.moves.slice(0, this.currentStep).join(' ')
    this.replay = next
    if (this.currentStep > 0 && this.showSteps) {
      try { this.stepScroller.scrollToIndex(this.currentStep - 1, false, ScrollAlign.CENTER) } catch (_) {}
    }
  }

  private togglePlayback(): void {
    if (this.playing) { this.stopPlayback(); return }
    if (!this.timeline.replayable || this.steps.length === 0) return
    if (this.currentStep >= this.steps.length) this.selectStep(0)
    this.playing = true
    this.scheduleNext()
  }

  private scheduleNext(): void {
    if (!this.playing || !this.showSteps) { this.stopPlayback(); return }
    const next = this.currentStep + 1
    if (next > this.steps.length) { this.stopPlayback(); return }
    this.playbackTimer = setTimeout(() => {
      this.playbackTimer = -1
      if (!this.playing || !this.showSteps) return
      this.selectStep(next, false)
      if (this.currentStep === this.steps.length) this.stopPlayback()
      else this.scheduleNext()
    }, Math.max(16, this.timeline.delayBefore(next)))
  }

  private async copySteps(): Promise<void> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.timeline.copyText())
      await pasteboard.getSystemPasteboard().setData(data)
      this.notify('已复制还原步骤与时间')
    } catch (_) {
      this.notify('复制失败，请重试')
    }
  }

  private notify(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ message: message }) } catch (_) {}
  }

  @Builder
  stepSheet() {
    Column({ space: 8 }) {
      Row() {
        Text(`${this.steps.length} 次转动 · 原始用时 ${formatStepTime(this.duration)} s`)
          .fontSize(13).fontColor($r('app.color.text_secondary')).layoutWeight(1)
        Button('复制步骤').fontSize(12).height(30)
          .attributeModifier(immersiveButton).onClick(() => this.copySteps())
      }.width('100%')
      if (this.timeline.replayable) {
        SmartCube3D({ snapshot: this.replay, viewHeight: 130, liveOrientation: false })
        Text(this.currentStep === 0 ? '初始打乱状态' :
          `第 ${this.currentStep} 步 · ${this.steps[this.currentStep - 1].move} · ` +
          `${formatStepTime(this.steps[this.currentStep - 1].elapsed)} s`)
          .fontSize(14).fontColor($r('app.color.text_primary'))
        Slider({ value: this.currentStep, min: 0, max: Math.max(1, this.steps.length), step: 1 })
          .width('100%').onChange((value: number) => this.selectStep(value))
        Row({ space: 8 }) {
          Button('初始').fontSize(12).height(32).onClick(() => this.selectStep(0))
          Button('上一步').fontSize(12).height(32).enabled(this.currentStep > 0)
            .onClick(() => this.selectStep(this.currentStep - 1))
          Button(this.playing ? '暂停' : this.currentStep === this.steps.length ? '重播' : '播放')
            .fontSize(12).height(32).onClick(() => this.togglePlayback())
          Button('下一步').fontSize(12).height(32).enabled(this.currentStep < this.steps.length)
            .onClick(() => this.selectStep(this.currentStep + 1))
        }.width('100%').justifyContent(FlexAlign.Center)
      } else {
        Text('初始状态与步骤不匹配，暂无法回放；仍可查看转动记录')
          .fontSize(12).fontColor($r('app.color.text_hint'))
      }
      if (!this.timeline.validTimes) {
        Text('时间信息不完整，回放使用固定间隔').fontSize(11).fontColor($r('app.color.text_hint'))
      } else if (this.details.timingEstimated === true) {
        Text('标为“估算”的步骤包含补步或时间校正').fontSize(11).fontColor($r('app.color.text_hint'))
      }
      Row() {
        Text('步骤').width(40).fontSize(12).fontColor($r('app.color.text_hint'))
        Text('转动').layoutWeight(1).fontSize(12).fontColor($r('app.color.text_hint'))
        Text('累计 / s').width(70).textAlign(TextAlign.End).fontSize(12).fontColor($r('app.color.text_hint'))
        Text('间隔 / s').width(70).textAlign(TextAlign.End).fontSize(12).fontColor($r('app.color.text_hint'))
        Text('').width(36)
      }.width('100%').padding({ left: 8, right: 8 })
      List({ scroller: this.stepScroller }) {
        ForEach(this.steps, (step: SmartSolveStep) => {
          ListItem() {
            Row() {
              Text(step.index.toString()).width(40).fontSize(13).fontColor($r('app.color.text_secondary'))
              Text(step.move).fontSize(13).fontFamily('monospace').fontWeight(FontWeight.Bold).layoutWeight(1)
              Text(formatStepTime(step.elapsed)).fontSize(13).width(70).textAlign(TextAlign.End).fontFamily('monospace')
              Text(step.index === 1 ? '首转' : formatStepTime(step.interval))
                .fontSize(13).width(70).textAlign(TextAlign.End).fontFamily('monospace')
              Text(step.estimated ? '估算' : '').width(36).fontSize(10).textAlign(TextAlign.End)
                .fontColor($r('app.color.text_hint'))
            }
            .width('100%').height(42).padding({ left: 8, right: 8 })
            .backgroundColor(this.currentStep === step.index ? '#200A84FF' : Color.Transparent)
            .borderRadius(8)
          }
          .onClick(() => this.selectStep(step.index))
        }, (step: SmartSolveStep) => step.index.toString())
      }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
    }.width('100%').height('100%').padding({ left: 16, right: 16, top: 8, bottom: 12 })
  }

  build() {
    Column({ space: 8 }) {
      Text('还原步骤').fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
      Text(`${this.details.deviceName} · ${this.steps.length} 次转动 · ${this.timeline.tps} TPS`)
        .fontSize(13).fontColor($r('app.color.text_secondary'))
      if (this.details.timingEstimated === true) {
        Text('含补步或时间校正，成绩时间为估算值').fontSize(12).fontColor($r('app.color.text_hint'))
      }
      Text(this.timeline.moves.join(' ') || '该记录没有转动步骤')
        .fontSize(12).fontFamily('monospace').width('100%').maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.LocalDevice)
      Button('查看还原步骤').height(34).fontSize(14).enabled(this.steps.length > 0)
        .attributeModifier(immersiveButton)
        .onClick(() => { this.selectStep(0); this.showSteps = true })
    }
    .width('100%').padding(12).borderRadius(12)
    .backgroundColor($r('app.color.background_card')).margin({ bottom: 12 })
    .bindSheet($$this.showSteps, this.stepSheet(), {
      height: SheetSize.LARGE,
      preferType: SheetType.CENTER,
      title: { title: '还原步骤' },
      showClose: true,
      enableOutsideInteractive: false,
      onDisappear: () => this.stopPlayback()
    })
  }
}
