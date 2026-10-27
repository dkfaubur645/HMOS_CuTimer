import { CubeType, Penalty, SolveRecord } from '../models/types'
import { immersiveCard } from '../utils/immersiveMaterial'
import { storageHelper } from '../utils/storage'
import { toSunNotation } from '../utils/notation'
import ScrambleVisual from './ScrambleVisual'
import SmartSolveRecord from './SmartSolveRecord'

/**
 * 将毫秒时间格式化为可读字符串
 * 格式：分:秒.毫秒（2位），如 1:23.45 或 12.34
 * +2 惩罚时末尾加 "+"，如 12.34+
 */
function formatTime(ms: number, penalty: Penalty): string {
  if (penalty === Penalty.DNF) {
    return 'DNF'
  }
  let time = ms
  if (penalty === Penalty.PLUS_TWO) {
    time += 2000
  }
  const totalSeconds = Math.floor(time / 1000)
  const milliseconds = time % 1000
  const minutes = Math.floor(totalSeconds / 60)
  const seconds = totalSeconds % 60
  const msStr = milliseconds.toString().padStart(3, '0').substring(0, 2)

  let result: string
  if (minutes > 0) {
    result = `${minutes}:${seconds.toString().padStart(2, '0')}.${msStr}`
  } else {
    result = `${seconds}.${msStr}`
  }
  if (penalty === Penalty.PLUS_TWO) {
    result += '+'
  }
  return result
}

/**
 * 将毫秒时间格式化为统计显示用字符串（不含惩罚标记）
 */
function formatTimeForStats(ms: number): string {
  const totalSeconds = Math.floor(ms / 1000)
  const milliseconds = ms % 1000
  const minutes = Math.floor(totalSeconds / 60)
  const seconds = totalSeconds % 60
  const msStr = milliseconds.toString().padStart(3, '0').substring(0, 2)

  if (minutes > 0) {
    return `${minutes}:${seconds.toString().padStart(2, '0')}.${msStr}`
  }
  return `${seconds}.${msStr}`
}

/**
 * 格式化日期为简短格式 "MM/DD HH:mm"
 */
function formatDate(timestamp: number): string {
  const date = new Date(timestamp)
  const month = (date.getMonth() + 1).toString().padStart(2, '0')
  const day = date.getDate().toString().padStart(2, '0')
  const hour = date.getHours().toString().padStart(2, '0')
  const minute = date.getMinutes().toString().padStart(2, '0')
  return `${month}/${day} ${hour}:${minute}`
}

/**
 * 获取记录的有效时间（考虑惩罚）
 * DNF 返回 -1，+2 加 2000ms
 */
function getEffectiveTime(record: SolveRecord): number {
  if (record.penalty === Penalty.DNF) {
    return -1
  }
  let time = record.time
  if (record.penalty === Penalty.PLUS_TWO) {
    time += 2000
  }
  return time
}

/**
 * 计算 AoN（WCA 标准）
 * 取最近 N 次成绩，去掉最好和最差各1个，剩余取平均
 * DNF > 1 时结果为 DNF，返回 -1
 * 记录不足 N 次返回 null
 */
function calculateAoN(records: SolveRecord[], n: number): number | null {
  if (records.length < n) {
    return null
  }
  // 取最近 N 次（按时间倒序排列时取前 N 个）
  const slice = records.slice(0, n)
  const times: number[] = []
  let dnfCount = 0

  for (const r of slice) {
    const t = getEffectiveTime(r)
    if (t === -1) {
      dnfCount++
    }
    times.push(t)
  }

  // DNF 数量 > 1 时，AoN = DNF
  if (dnfCount > 1) {
    return -1
  }

  // 去掉最好和最差各1个
  const sorted = [...times].sort((a, b) => {
    // DNF(-1) 排到最后
    if (a === -1) return 1
    if (b === -1) return -1
    return a - b
  })

  // 最好是 sorted[0]，最差是 sorted[sorted.length - 1]
  const remaining = sorted.slice(1, sorted.length - 1)
  const sum = remaining.reduce((acc, t) => acc + t, 0)
  return Math.round(sum / remaining.length)
}

/** 趋势图绘制常量 */
const CHART_HEIGHT = 280          // 画布总高度(vp)
const CHART_PAD_TOP = 16          // 绘图区上留白
const CHART_PAD_BOTTOM = 30       // 绘图区下留白（含X轴标签）
const CHART_PAD_LEFT = 14         // 绘图区左留白
const CHART_PAD_RIGHT = 18        // 绘图区右留白
const CHART_POINT_GAP = 26        // 相邻数据点最小间距，密度适中
const CHART_MAX_POINTS = 200      // 最多展示最近200次，避免画布过宽
const COLOR_SINGLE = '#0A84FF'    // 单次成绩折线
const COLOR_AO5 = '#FF9500'       // Ao5 虚线
const COLOR_AO12 = '#AF52DE'      // Ao12 虚线
const COLOR_BEST = '#34C759'      // 最佳成绩虚线
const COLOR_AXIS = '#8E8E93'      // 坐标轴文字
const COLOR_GRID = 'rgba(142,142,147,0.22)' // 网格线

@Component
export default struct RecordsPage {
  @Link @Watch('onCubeTypeChanged') currentCubeType: CubeType
  @StorageLink('recordsRefreshCounter') @Watch('onRefresh') refreshFlag: number = 0
  @StorageProp('scrambleNotation') scrambleNotation: string = 'english'
  @State records: SolveRecord[] = []
  @State showDetailSheet: boolean = false
  @State selectedRecord: SolveRecord | null = null
  @State selectedPenaltyIndex: number = 0
  /** 当前被左滑露出的记录ID（删除按钮可见） */
  @State private swipedRecordId: string = ''
  /** 正在执行滑出动画的记录ID */
  @State private animatingOutId: string = ''
  /** 成绩趋势图弹窗显隐 */
  @State showChartSheet: boolean = false
  /** 图表可视区域宽度（自适应，由 onAreaChange 更新） */
  @State private chartAreaWidth: number = 320
  /** Y轴刻度标签（自上而下） */
  @State private yTickLabels: string[] = []
  private chartSettings: RenderingContextSettings = new RenderingContextSettings(true)
  private chartCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.chartSettings)
  private chartScroller: Scroller = new Scroller()
  /** 按时间正序（旧→新）的各序列数据，-1 表示 DNF/无效（断线） */
  private chartSingles: number[] = []
  private chartAo5: number[] = []
  private chartAo12: number[] = []
  /** 全局最佳成绩(ms)，-1 表示无 */
  private chartBest: number = -1
  /** Y轴值域 */
  private chartYMin: number = 0
  private chartYMax: number = 1
  /** 实际点间距（点少时拉伸铺满可视区） */
  private chartGap: number = CHART_POINT_GAP
  /** 画布是否已就绪（onReady 已触发） */
  private chartCanvasReady: boolean = false

  aboutToAppear(): void {
    this.refreshData()
  }

  private onCubeTypeChanged(): void {
    this.refreshData()
  }

  private onRefresh(): void {
    this.refreshData()
  }

  refreshData(): void {
    const allRecords = storageHelper.getRecords(this.currentCubeType)
    this.records = allRecords.sort((a: SolveRecord, b: SolveRecord) => b.date - a.date)
  }

  /**
   * 计算最佳时间（非DNF记录中最小的有效时间）
   */
  private computeBestTime(): string {
    let best = -1
    for (const r of this.records) {
      const t = getEffectiveTime(r)
      if (t !== -1 && (best === -1 || t < best)) {
        best = t
      }
    }
    return best === -1 ? '-' : formatTimeForStats(best)
  }

  /**
   * 计算 AoN 并格式化
   */
  private computeAoN(n: number): string {
    const val = calculateAoN(this.records, n)
    if (val === null) return '-'
    if (val === -1) return 'DNF'
    return formatTimeForStats(val)
  }

  /**
   * 计算指定记录的滑动窗口 AoN
   * records 已按时间倒序排列（最新在前）
   * index 为当前记录在数组中的位置，窗口取 [index, index+n)
   */
  private computeAoForRecord(index: number, n: number): string {
    const window = this.records.slice(index, index + n)
    if (window.length < n) return '-'
    const val = calculateAoN(window, n)
    if (val === null) return '-'
    if (val === -1) return 'DNF'
    return formatTimeForStats(val)
  }

  /**
   * 计算全部平均（排除DNF）
   */
  private computeAvgAll(): string {
    const nonDnfTimes: number[] = []
    for (const r of this.records) {
      const t = getEffectiveTime(r)
      if (t !== -1) {
        nonDnfTimes.push(t)
      }
    }
    if (nonDnfTimes.length === 0) return '-'
    const sum = nonDnfTimes.reduce((acc: number, t: number) => acc + t, 0)
    return formatTimeForStats(Math.round(sum / nonDnfTimes.length))
  }

  /**
   * 打开成绩趋势图弹窗
   */
  private openChartSheet(): void {
    this.prepareChartData()
    this.showChartSheet = true
    // 非首次打开时画布尺寸未变不会触发 onReady，主动重绘
    setTimeout(() => {
      if (this.chartCanvasReady) {
        this.drawChart()
        this.chartScroller.scrollEdge(Edge.End)
      }
    }, 60)
  }

  /**
   * 准备趋势图数据：单次/Ao5/Ao12 序列（时间正序）与Y轴值域
   */
  private prepareChartData(): void {
    const capped = this.records.slice(0, CHART_MAX_POINTS)
    const len = capped.length
    const singles: number[] = []
    const ao5: number[] = []
    const ao12: number[] = []
    const values: number[] = []

    for (let j = 0; j < len; j++) {
      // 时间正序第 j 个对应倒序数组下标 len-1-j
      const idx = len - 1 - j
      const t = getEffectiveTime(capped[idx])
      singles.push(t)
      if (t > 0) {
        values.push(t)
      }
      // 滑动窗口取全量记录，保证窗口完整
      const w5 = this.records.slice(idx, idx + 5)
      const v5 = w5.length === 5 ? (calculateAoN(w5, 5) ?? -1) : -1
      ao5.push(v5)
      if (v5 > 0) {
        values.push(v5)
      }
      const w12 = this.records.slice(idx, idx + 12)
      const v12 = w12.length === 12 ? (calculateAoN(w12, 12) ?? -1) : -1
      ao12.push(v12)
      if (v12 > 0) {
        values.push(v12)
      }
    }

    // 全局最佳
    let best = -1
    for (const r of this.records) {
      const t = getEffectiveTime(r)
      if (t !== -1 && (best === -1 || t < best)) {
        best = t
      }
    }
    if (best > 0) {
      values.push(best)
    }

    this.chartSingles = singles
    this.chartAo5 = ao5
    this.chartAo12 = ao12
    this.chartBest = best

    // Y轴值域，上下各留 10% 余量
    if (values.length > 0) {
      let min = values[0]
      let max = values[0]
      for (const v of values) {
        if (v < min) min = v
        if (v > max) max = v
      }
      const pad = max > min ? (max - min) * 0.1 : Math.max(500, max * 0.1)
      this.chartYMin = Math.max(0, min - pad)
      this.chartYMax = max + pad
    } else {
      this.chartYMin = 0
      this.chartYMax = 1
    }

    // 5 个Y轴刻度（自上而下）
    const labels: string[] = []
    for (let k = 0; k < 5; k++) {
      const v = this.chartYMax - k * (this.chartYMax - this.chartYMin) / 4
      labels.push(formatTimeForStats(Math.round(v)))
    }
    this.yTickLabels = labels
  }

  /**
   * 画布宽度：点少时铺满可视区，点多时按间距扩展（横向滚动）
   */
  private getChartCanvasWidth(): number {
    const n = this.chartSingles.length
    const needed = CHART_PAD_LEFT + CHART_PAD_RIGHT + Math.max(0, n - 1) * CHART_POINT_GAP
    return Math.max(this.chartAreaWidth, needed)
  }

  private chartXOf(i: number): number {
    return CHART_PAD_LEFT + i * this.chartGap
  }

  private chartYOf(v: number): number {
    const plotH = CHART_HEIGHT - CHART_PAD_TOP - CHART_PAD_BOTTOM
    const range = this.chartYMax - this.chartYMin
    return CHART_PAD_TOP + (1 - (v - this.chartYMin) / range) * plotH
  }

  /**
   * 绘制一条序列折线，-1 值处断线
   */
  private drawSeries(vals: number[], color: string, dashed: boolean): void {
    const ctx = this.chartCtx
    ctx.strokeStyle = color
    ctx.lineWidth = dashed ? 1.5 : 2
    ctx.setLineDash(dashed ? [6, 4] : [])
    ctx.beginPath()
    let started = false
    for (let i = 0; i < vals.length; i++) {
      const v = vals[i]
      if (v <= 0) {
        started = false
        continue
      }
      const x = this.chartXOf(i)
      const y = this.chartYOf(v)
      if (!started) {
        ctx.moveTo(x, y)
        started = true
      } else {
        ctx.lineTo(x, y)
      }
    }
    ctx.stroke()
    ctx.setLineDash([])
  }

  /**
   * 绘制趋势图（网格、坐标、单次/Ao5/Ao12折线、最佳虚线）
   */
  private drawChart(): void {
    const ctx = this.chartCtx
    const n = this.chartSingles.length
    const w = this.getChartCanvasWidth()
    ctx.clearRect(0, 0, w, CHART_HEIGHT)
    if (n === 0) {
      return
    }
    const plotH = CHART_HEIGHT - CHART_PAD_TOP - CHART_PAD_BOTTOM
    // 点少时拉伸间距铺满可视区
    this.chartGap = n > 1 ?
    Math.max(CHART_POINT_GAP, (w - CHART_PAD_LEFT - CHART_PAD_RIGHT) / (n - 1)) : CHART_POINT_GAP

    // 横向网格线（对应5个Y轴刻度）
    ctx.strokeStyle = COLOR_GRID
    ctx.lineWidth = 1
    ctx.setLineDash([])
    for (let k = 0; k < 5; k++) {
      const y = CHART_PAD_TOP + k * plotH / 4
      ctx.beginPath()
      ctx.moveTo(0, y)
      ctx.lineTo(w, y)
      ctx.stroke()
    }

    // X轴序号标签（按间距抽样，避免拥挤）
    ctx.fillStyle = COLOR_AXIS
    ctx.font = '10vp sans-serif'
    ctx.textAlign = 'center'
    const step = Math.max(1, Math.ceil(56 / this.chartGap))
    for (let i = 0; i < n; i += step) {
      ctx.fillText(`${i + 1}`, this.chartXOf(i), CHART_HEIGHT - 10)
    }

    // 最佳成绩水平虚线
    if (this.chartBest > 0) {
      ctx.strokeStyle = COLOR_BEST
      ctx.lineWidth = 1.5
      ctx.setLineDash([4, 4])
      const yBest = this.chartYOf(this.chartBest)
      ctx.beginPath()
      ctx.moveTo(0, yBest)
      ctx.lineTo(w, yBest)
      ctx.stroke()
      ctx.setLineDash([])
    }

    // Ao12 / Ao5 虚线（先画在底层）
    this.drawSeries(this.chartAo12, COLOR_AO12, true)
    this.drawSeries(this.chartAo5, COLOR_AO5, true)
    // 单次成绩实线
    this.drawSeries(this.chartSingles, COLOR_SINGLE, false)

    // 单次成绩数据点（间距足够且点数不多时绘制）
    if (this.chartGap >= 14 && n <= 120) {
      ctx.fillStyle = COLOR_SINGLE
      for (let i = 0; i < n; i++) {
        const v = this.chartSingles[i]
        if (v <= 0) continue
        ctx.beginPath()
        ctx.arc(this.chartXOf(i), this.chartYOf(v), 2.5, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }

  /**
   * 打开记录详情半模态弹窗
   */
  private openDetailSheet(record: SolveRecord): void {
    this.selectedRecord = record
    // 根据当前惩罚状态设置 segment 默认选中项: 0=无, 1=+2, 2=DNF
    if (record.penalty === Penalty.PLUS_TWO) {
      this.selectedPenaltyIndex = 1
    } else if (record.penalty === Penalty.DNF) {
      this.selectedPenaltyIndex = 2
    } else {
      this.selectedPenaltyIndex = 0
    }
    this.showDetailSheet = true
  }

  /**
   * 更新记录的惩罚状态
   */
  private updatePenalty(record: SolveRecord, penalty: Penalty): void {
    const updated: SolveRecord = {
      id: record.id,
      time: record.time,
      scramble: record.scramble,
      cubeType: record.cubeType,
      date: record.date,
      penalty: penalty,
      smartCube: record.smartCube
    }
    storageHelper.updateRecord(updated)
    this.selectedRecord = updated
    this.refreshData()
  }

  /**
   * 删除记录并关闭弹窗
   */
  private deleteSelectedRecord(): void {
    if (this.selectedRecord !== null) {
      storageHelper.deleteRecord(this.selectedRecord.id)
      this.showDetailSheet = false
      this.selectedRecord = null
      this.refreshData()
    }
  }

  /**
   * 两阶段删除动效：先左滑淡出 → 补位动效 → 移除数据
   */
  private deleteWithAnimation(id: string): void {
    this.swipedRecordId = ''
    // 阶段1：标记动画目标，触发表项 + 删除按钮同步左滑淡出
    animateTo({ duration: 160, curve: Curve.EaseIn }, () => {
      this.animatingOutId = id
    })
    // 阶段2：动画完成后清除数据，触发下方项上滑补位
    setTimeout(() => {
      storageHelper.deleteRecord(id)
      animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
        this.animatingOutId = ''
        this.refreshData()
      })
    }, 170)
  }

  /**
   * 左滑删除按钮构建器（独立@Builder，符合ArkTS编译约束）
   */
  @Builder
  deleteSwipeBuilder() {
    Column() {
      Text('删除')
        .fontSize(14)
        .fontColor(Color.White)
        .fontWeight(FontWeight.Medium)
    }
    .width(72)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#FF3B30')
    .opacity(this.animatingOutId !== '' ? 0 : 1)
    .animation({ duration: 160, curve: Curve.EaseIn })
    .onClick(() => {
      if (this.swipedRecordId !== '') {
        this.deleteWithAnimation(this.swipedRecordId)
      }
    })
  }

  /**
   * 应用当前记录的打乱公式到计时页
   */
  private applyScrambleFromRecord(): void {
    if (this.selectedRecord !== null) {
      AppStorage.set<string>('appliedScramble', this.selectedRecord.scramble)
      const counter: number = AppStorage.get<number>('appliedScrambleCounter') ?? 0
      AppStorage.set<number>('appliedScrambleCounter', counter + 1)
      this.showDetailSheet = false
    }
  }

  /**
   * 处理 segment button 切换
   */
  private onPenaltySegmentChange(index: number): void {
    if (this.selectedRecord === null) return
    this.selectedPenaltyIndex = index
    let penalty: Penalty = Penalty.NONE
    if (index === 1) {
      penalty = Penalty.PLUS_TWO
    } else if (index === 2) {
      penalty = Penalty.DNF
    }
    this.updatePenalty(this.selectedRecord, penalty)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 成绩列表（底层，可滚动穿透统计卡片）
      if (this.records.length === 0) {
        Column() {
          Text('暂无记录')
            .fontSize(16)
            .fontColor($r('app.color.text_hint'))
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {

          List({ space: 4 }) {
            // 顶部空白项，避让悬浮统计卡片，下拉时露出穿透效果
            ListItem() {
              Column().width('100%').height(105)
            }

            ForEach(this.records, (record: SolveRecord, index: number) => {
              ListItem() {
                Column() {
                  Row() {
                    // 序号
                    Text(`${index + 1}`)
                      .fontSize(14)
                      .fontColor($r('app.color.text_hint'))
                      .width(32)
                      .textAlign(TextAlign.Center)

                    // 格式化时间
                    Text(formatTime(record.time, record.penalty))
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .layoutWeight(1)

                    // 日期
                    Text(formatDate(record.date))
                      .fontSize(12)
                      .fontColor($r('app.color.text_hint'))
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  // AO5 / AO12 行
                  Row() {
                    Text(`AO5: ${this.computeAoForRecord(index, 5)}`)
                      .fontSize(11)
                      .fontColor($r('app.color.text_hint'))

                    Text(`AO12: ${this.computeAoForRecord(index, 12)}`)
                      .fontSize(11)
                      .fontColor($r('app.color.text_hint'))
                      .margin({ left: 16 })
                  }
                  .width('100%')
                  .margin({ top: 4, left: 32 })
                }
                .width('100%')
                .padding({
                  left: 12,
                  right: 12,
                  top: 10,
                  bottom: 10
                })
                .borderRadius(8)
                .backgroundColor($r('app.color.background_card'))
                .opacity(this.animatingOutId === record.id ? 0 : 1)
                .offset({ x: this.animatingOutId === record.id ? -80 : 0 })
                .animation({ duration: 160, curve: Curve.EaseIn })
              }
              .swipeAction({
                end: {
                  builder: this.deleteSwipeBuilder,
                  onStateChange: (state: number) => {
                    if (state === 1) {
                      this.swipedRecordId = record.id
                    } else if (state === 0) {
                      if (this.swipedRecordId === record.id) {
                        this.swipedRecordId = ''
                      }
                    }
                  },
                  actionAreaDistance: 72
                }
              })
              .onClick(() => {
                if (this.swipedRecordId === record.id || this.animatingOutId === record.id) {
                  return
                }
                this.openDetailSheet(record)
              })
            }, (record: SolveRecord) => `${record.id}_${record.penalty}`)

            // 底部空白项，避让悬浮导航栏，同时保留穿透效果
            ListItem() {
              Column().width('100%').height(72)
            }
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Off)
          .id('list')

      }

      // 统计信息卡片（顶层悬浮，列表可穿透，背景模糊）
      Column() {
        Row() {
          Text('统计')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)

          Blank()

          // 成绩折线图入口
          Stack() {
            Polyline({ width: 18, height: 14 })
              .points([[1, 12], [6, 5], [10, 9], [17, 1]])
              .fillOpacity(0)
              .stroke($r('app.color.primary_blue'))
              .strokeWidth(2)
              .strokeLineJoin(LineJoinStyle.Round)
              .strokeLineCap(LineCapStyle.Round)
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor($r('app.color.segment_bg'))
          .onClick(() => {
            this.openChartSheet()
          })
          .bindSheet($$this.showChartSheet, this.chartSheetBuilder(), {
            height: SheetSize.FIT_CONTENT,
            dragBar: true,
            showClose: false
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .margin({ bottom: 8 })

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          Column() {
            Text('最佳').fontSize(12).fontColor($r('app.color.text_hint')).margin({ bottom: 2 })
            Text(this.computeBestTime()).fontSize(15).fontWeight(FontWeight.Medium)
          }.width('20%').alignItems(HorizontalAlign.Center).padding({ top: 4, bottom: 4 })

          Column() {
            Text('Ao5').fontSize(12).fontColor($r('app.color.text_hint')).margin({ bottom: 2 })
            Text(this.computeAoN(5)).fontSize(15).fontWeight(FontWeight.Medium)
          }.width('20%').alignItems(HorizontalAlign.Center).padding({ top: 4, bottom: 4 })

          Column() {
            Text('Ao12').fontSize(12).fontColor($r('app.color.text_hint')).margin({ bottom: 2 })
            Text(this.computeAoN(12)).fontSize(15).fontWeight(FontWeight.Medium)
          }.width('20%').alignItems(HorizontalAlign.Center).padding({ top: 4, bottom: 4 })

          Column() {
            Text('Ao100').fontSize(12).fontColor($r('app.color.text_hint')).margin({ bottom: 2 })
            Text(this.computeAoN(100)).fontSize(15).fontWeight(FontWeight.Medium)
          }.width('20%').alignItems(HorizontalAlign.Center).padding({ top: 4, bottom: 4 })

          Column() {
            Text('平均').fontSize(12).fontColor($r('app.color.text_hint')).margin({ bottom: 2 })
            Text(this.computeAvgAll()).fontSize(15).fontWeight(FontWeight.Medium)
          }.width('20%').alignItems(HorizontalAlign.Center).padding({ top: 4, bottom: 4 })
        }
        .width('100%')
      }
      .width('100%')
      .padding(12)
      .borderRadius(12)
      .backgroundColor($r('app.color.stat_card_bg'))
      .attributeModifier(immersiveCard)
      //.backdropBlur(20)
    }
    .width('100%')
    .height('100%')
    .borderRadius(10)
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .bindSheet($$this.showDetailSheet, this.sheetBuilder(), {
      height: SheetSize.FIT_CONTENT,
      // 平板宽窗口默认使用跟手样式，详情固定为系统居中半模态。
      preferType: SheetType.CENTER,
      title: { title: '记录详情' },
      showClose: true,
      enableOutsideInteractive: false
    })
  }

  /**
   * 图例项构建器
   */
  @Builder
  legendItem(color: string, label: string, dashed: boolean) {
    Row() {
      if (dashed) {
        // 虚线图例：两小段
        Row() {
          Row().width(6).height(2).backgroundColor(color).borderRadius(1)
          Row().width(6).height(2).backgroundColor(color).borderRadius(1).margin({ left: 3 })
        }
      } else {
        Row().width(15).height(2.5).backgroundColor(color).borderRadius(1.5)
      }
      Text(label)
        .fontSize(11)
        .fontColor($r('app.color.text_secondary'))
        .margin({ left: 4 })
    }
    .alignItems(VerticalAlign.Center)
  }

  /**
   * 成绩趋势折线图半模态弹窗
   */
  @Builder
  chartSheetBuilder() {
    Column() {
      Text('成绩趋势')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .margin({ top: 4, bottom: 2 })

      Text(`最近 ${Math.min(this.records.length, CHART_MAX_POINTS)} 次成绩`)
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
        .margin({ bottom: 12 })

      if (this.records.length === 0) {
        Column() {
          Text('暂无记录')
            .fontSize(14)
            .fontColor($r('app.color.text_hint'))
        }
        .width('100%')
        .height(160)
        .justifyContent(FlexAlign.Center)
      } else {
        // 图例
        Row({ space: 14 }) {
          this.legendItem(COLOR_SINGLE, '单次', false)
          this.legendItem(COLOR_AO5, 'Ao5', true)
          this.legendItem(COLOR_AO12, 'Ao12', true)
          this.legendItem(COLOR_BEST, '最佳', true)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .margin({ bottom: 10 })

        // 图表区：左侧固定Y轴刻度 + 右侧横向滚动画布
        Row() {
          // Y轴刻度（自上而下，与网格线对齐）
          Column() {
            ForEach(this.yTickLabels, (label: string, idx: number) => {
              Text(label)
                .fontSize(10)
                .fontColor($r('app.color.text_hint'))
                .height(idx < 4 ? (CHART_HEIGHT - CHART_PAD_TOP - CHART_PAD_BOTTOM) / 4 : 14)
                .align(Alignment.TopEnd)
            }, (label: string, idx: number) => `ytick_${idx}_${label}`)
          }
          .width(46)
          .padding({ top: CHART_PAD_TOP - 6, right: 6 })
          .alignItems(HorizontalAlign.End)

          // 折线图画布（宽度自适应数据量，可横向滚动）
          Scroll(this.chartScroller) {
            Canvas(this.chartCtx)
              .width(this.getChartCanvasWidth())
              .height(CHART_HEIGHT)
              .onReady(() => {
                this.chartCanvasReady = true
                this.drawChart()
                // 默认滚动到最新成绩（最右侧）
                this.chartScroller.scrollEdge(Edge.End)
              })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)
          .onAreaChange((_oldArea: Area, newArea: Area) => {
            const w = Number(newArea.width)
            if (w > 0 && Math.abs(w - this.chartAreaWidth) > 1) {
              this.chartAreaWidth = w
            }
          })
        }
        .width('100%')
        .height(CHART_HEIGHT + 16)
        .padding({ top: 8, bottom: 8 })
        .borderRadius(12)
        .backgroundColor($r('app.color.background_card'))
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 24 })
    .alignItems(HorizontalAlign.Center)
  }

  /**
   * 半模态弹窗内容构建器
   */
  @Builder
  sheetBuilder() {
    Column() {
      // 时间标题
      if (this.selectedRecord !== null) {
        Text(formatTime(this.selectedRecord.time, this.selectedRecord.penalty))
          .fontSize(36)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .margin({ top: 8, bottom: 4 })

        // 日期
        Text(formatDate(this.selectedRecord.date))
          .fontSize(14)
          .fontColor($r('app.color.text_hint'))
          .margin({ bottom: 16 })

        // 惩罚操作 Segment Button
        Row() {
          ForEach(['正常', '+2', 'DNF'], (label: string, idx: number) => {
            Text(label)
              .fontSize(14)
              .fontWeight(this.selectedPenaltyIndex === idx ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.selectedPenaltyIndex === idx ?
              $r('app.color.primary_blue') : $r('app.color.text_secondary'))
              .backgroundColor(this.selectedPenaltyIndex === idx ?
              $r('app.color.segment_selected_bg') : Color.Transparent)
              .borderRadius(16)
              .padding({ left: 20, right: 20, top: 8, bottom: 8 })
              .onClick(() => {
                this.onPenaltySegmentChange(idx)
              })
          }, (label: string, idx: number) => `seg_${idx}`)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.segment_bg'))
        .borderRadius(20)
        .padding(4)
        .margin({ bottom: 16 })

        // 打乱公式
        Column() {
          Text(this.selectedRecord.scramble === '' ? '自由打乱' : '打乱公式')
            .fontSize(13)
            .fontColor($r('app.color.text_hint'))
            .margin({ bottom: 6 })

          Text(this.selectedRecord.scramble === '' ? '未使用预设打乱公式' :
            this.scrambleNotation === 'sun' ? toSunNotation(this.selectedRecord.scramble) : this.selectedRecord.scramble)
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
            .fontFamily('monospace')
            .textAlign(TextAlign.Center)
            .width('100%')
        }
        .width('100%')
        .padding(12)
        .borderRadius(12)
        .backgroundColor($r('app.color.background_card'))
        .margin({ bottom: 12 })

        if (this.selectedRecord.smartCube !== undefined) {
          SmartSolveRecord({ details: this.selectedRecord.smartCube, duration: this.selectedRecord.time })
        }

        if (this.selectedRecord.scramble !== '') {
          // 魔方状态图
          ScrambleVisual({
            scramble: this.selectedRecord.scramble,
            cubeType: this.selectedRecord.cubeType
          })
          .margin({ bottom: 16 })

          // 应用打乱公式按钮
          Button('应用打乱公式')
            .type(ButtonType.Normal)
            .fontSize(16)
            .fontColor('#FFFFFF')
            .backgroundColor($r('app.color.primary_blue'))
            .width('100%')
            .height(44)
            .borderRadius(22)
            .margin({ bottom: 8 })
            .onClick(() => {
              this.applyScrambleFromRecord()
            })
        }

        // 删除按钮
        Button('删除记录')
          .type(ButtonType.Normal)
          .fontSize(16)
          .fontColor('#FF3B30')
          .backgroundColor($r('app.color.background_card'))
          .width('100%')
          .height(44)
          .borderRadius(22)
          .margin({ bottom: 16 })
          .onClick(() => {
            this.deleteSelectedRecord()
          })
      }
    }
    .width('100%')
    .padding({ left: 24, right: 24, top: 16, bottom: 8 })
    .alignItems(HorizontalAlign.Center)
  }

}
