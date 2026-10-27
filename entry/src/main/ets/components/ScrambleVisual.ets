import { CubeType } from '../models/types'
import { getScrambledState } from '../utils/cubeState'

// cstimer 面颜色: D=黄, L=橙, B=蓝, U=白, R=红, F=绿
const FACE_COLORS: string[] = [
  '#FFD600', // 0: D (Down)
  '#FF6D00', // 1: L (Left)
  '#2962FF', // 2: B (Back)
  '#FFFFFF', // 3: U (Up)
  '#FF0000', // 4: R (Right)
  '#00C853'  // 5: F (Front)
]

// 魔方体颜色（间隙背景）
const CUBE_BODY: string = '#2C2C2C'

// cstimer 展开图各面偏移（面序 D,L,B,U,R,F）
// D→(1,2), L→(0,1), B→(3,1), U→(1,0), R→(2,1), F→(1,1)
const FACE_OFF_X: number[] = [1, 0, 3, 1, 2, 1]
const FACE_OFF_Y: number[] = [2, 1, 1, 0, 1, 1]

@Component
export default struct ScrambleVisual {
  @Prop @Watch('onDataChanged') scramble: string = ''
  @Prop @Watch('onDataChanged') cubeType: CubeType = CubeType.THREE
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private isCanvasReady: boolean = false

  onDataChanged(): void {
    if (this.isCanvasReady) {
      this.drawCube()
    }
  }

  private getN(): number {
    switch (this.cubeType) {
      case CubeType.TWO: return 2
      case CubeType.THREE: return 3
      case CubeType.FOUR: return 4
      case CubeType.FIVE: return 5
      default: return 0
    }
  }

  private isNxN(): boolean {
    const ct = this.cubeType
    return ct === CubeType.TWO || ct === CubeType.THREE ||
      ct === CubeType.FOUR || ct === CubeType.FIVE
  }

  build() {
    if (this.isNxN()) {
      Canvas(this.ctx)
        .width(this.getCanvasWidth())
        .height(this.getCanvasHeight())
        .margin({ top: 4, bottom: 4 })
        .onReady(() => {
          this.isCanvasReady = true
          this.drawCube()
        })
    }
  }

  private getCanvasWidth(): number {
    const n: number = this.getN()
    if (n === 0) return 0
    const stickerSize: number = this.getStickerSize()
    return 4 * n * stickerSize + 8
  }

  private getCanvasHeight(): number {
    const n: number = this.getN()
    if (n === 0) return 0
    const stickerSize: number = this.getStickerSize()
    return 3 * n * stickerSize + 8
  }

  private getStickerSize(): number {
    const n: number = this.getN()
    const maxSize: number = 18
    const targetWidth: number = 180
    const calculated: number = Math.floor((targetWidth - 8) / (4 * n))
    return Math.max(8, Math.min(maxSize, calculated))
  }

  /**
   * 绘制魔方打乱状态展开图
   * 移植自 cstimer nnnImage.face —— 关键：L/B 面列翻转、D 面行翻转
   */
  private drawCube(): void {
    const n: number = this.getN()
    if (n === 0) return

    try {
      const canvasW: number = this.getCanvasWidth()
      const canvasH: number = this.getCanvasHeight()
      this.ctx.clearRect(0, 0, canvasW, canvasH)

      const stickerSize: number = this.getStickerSize()
      const gap: number = Math.max(1, Math.floor(stickerSize * 0.1))
      const cornerR: number = Math.max(1, stickerSize * 0.15)
      const padX: number = 4
      const padY: number = 4

      const posit: number[] = getScrambledState(this.scramble, this.cubeType)
      if (posit.length === 0) return

      for (let f = 0; f < 6; f++) {
        const faceOffX: number = padX + FACE_OFF_X[f] * n * stickerSize
        const faceOffY: number = padY + FACE_OFF_Y[f] * n * stickerSize

        // 绘制面底色（魔方体颜色，形成间隙效果）
        this.ctx.fillStyle = CUBE_BODY
        this.drawRoundRect(faceOffX - gap, faceOffY - gap,
          n * stickerSize + gap * 2, n * stickerSize + gap * 2, cornerR + gap)

        // cstimer 关键：逐贴纸绘制，L/B 列翻转，D 行翻转
        for (let i = 0; i < n; i++) {
          // cstimer: L(1) 和 B(2) 面的 x 坐标要翻转
          const x: number = (f === 1 || f === 2) ? n - 1 - i : i
          for (let j = 0; j < n; j++) {
            // cstimer: D(0) 面的 y 坐标要翻转
            const y: number = (f === 0) ? n - 1 - j : j

            // 从 posit 数组读取颜色索引
            const colorIdx: number = posit[(f * n + y) * n + x]
            const color: string = (colorIdx >= 0 && colorIdx < 6) ? FACE_COLORS[colorIdx] : '#888888'

            const sx: number = faceOffX + i * stickerSize + gap / 2
            const sy: number = faceOffY + j * stickerSize + gap / 2
            const sw: number = stickerSize - gap
            const sh: number = stickerSize - gap

            this.ctx.fillStyle = color
            this.drawRoundRect(sx, sy, sw, sh, cornerR)
          }
        }
      }
    } catch (e) {
      // 绘制异常静默处理
    }
  }

  private drawRoundRect(x: number, y: number, w: number, h: number, r: number): void {
    this.ctx.beginPath()
    this.ctx.moveTo(x + r, y)
    this.ctx.arcTo(x + w, y, x + w, y + h, r)
    this.ctx.arcTo(x + w, y + h, x, y + h, r)
    this.ctx.arcTo(x, y + h, x, y, r)
    this.ctx.arcTo(x, y, x + w, y, r)
    this.ctx.closePath()
    this.ctx.fill()
  }
}
