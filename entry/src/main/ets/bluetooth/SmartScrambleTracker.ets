import { CubeState } from './CubePosition'

// Track only consecutive checkpoints of the displayed scramble. A wrong turn
// must be undone before advancing; an R2 checkpoint accepts R R or R' R'.
export class SmartScrambleTracker {
  moves: string[] = []
  completed: number = 0
  partial: number = 0
  started: boolean = false
  valid: boolean = false
  error: string = ''
  private checkpoints: string[] = []
  private partialStates: string[] = []
  private mistakes: string[] = []

  configure(scramble: string): void {
    this.moves = scramble.trim().split(/\s+/).filter((move: string) => move !== '')
    this.completed = 0
    this.partial = 0
    this.started = false
    this.error = ''
    this.mistakes = []
    this.checkpoints = []
    this.partialStates = []
    this.valid = this.moves.length > 0 && this.moves.every((move: string) => /^[URFDLB](2|')?$/.test(move))
    if (!this.valid) return
    const cube = new CubeState()
    this.checkpoints.push(cube.facelets())
    for (const move of this.moves) {
      cube.apply(move)
      this.checkpoints.push(cube.facelets())
    }
    // A solved final state cannot arm a solve.
    this.valid = !cube.isSolved()
    this.buildPartialStates()
  }

  get ready(): boolean { return this.valid && this.started && this.completed === this.moves.length }

  synchronize(facelets: string): void {
    if (!this.valid) return
    const index = this.checkpoints.indexOf(facelets)
    this.started = index >= 0
    this.completed = Math.max(0, index)
    this.partial = 0
    this.mistakes = []
    this.error = this.started ? '' : '请先还原实物魔方，再按公式依次打乱'
    this.buildPartialStates()
  }

  accept(move: string, facelets: string): void {
    if (!this.valid || !/^[URFDLB](2|')?$/.test(move)) return
    if (!this.started) {
      // While returning to the start, do not mistake an incidental future
      // checkpoint for having followed the scramble.
      if (facelets === this.checkpoints[0]) this.synchronize(facelets)
      return
    }
    if (this.ready) return
    if (facelets === this.checkpoints[this.completed + 1]) {
      this.completed++
      this.partial = 0
      this.error = ''
      this.mistakes = []
      this.buildPartialStates()
      return
    }
    // Returning to a previous checkpoint rewinds the highlighted steps.
    const previous = this.checkpoints.slice(0, this.completed + 1).lastIndexOf(facelets)
    if (previous >= 0) {
      this.completed = previous
      this.partial = 0
      this.error = ''
      this.mistakes = []
      this.buildPartialStates()
      return
    }
    const partial = this.partialStates.indexOf(facelets)
    if (partial >= 0) {
      this.partial = partial + 1
      this.error = ''
      this.mistakes = []
      return
    }
    this.addMistake(move)
    const last = this.mistakes[this.mistakes.length - 1]
    this.error = last === undefined ? '状态不匹配，请撤销错误转动' : `转动不匹配，请先撤销：${this.inverse(last)}`
  }

  hint(): string {
    if (!this.valid) return '自动检测仅支持三阶外层公式，请将前缀旋转设为“无”'
    if (this.error !== '') return this.error
    if (!this.started) return '请先还原实物魔方，再按公式依次打乱'
    if (this.ready) return '打乱完成，下一次转动开始计时'
    const next = this.moves[this.completed]
    let suffix = ''
    if (this.partial > 0) {
      const turns = (this.turns(next) - this.partial + 4) % 4
      suffix = `，还需 ${next.charAt(0)}${turns === 2 ? '2' : turns === 3 ? "'" : ''}`
    }
    return `打乱 ${this.completed}/${this.moves.length} · 下一步 ${next}${suffix}`
  }

  private buildPartialStates(): void {
    this.partialStates = []
    if (this.completed >= this.moves.length || !this.valid) return
    const cube = new CubeState()
    for (let i = 0; i < this.completed; i++) cube.apply(this.moves[i])
    for (let quarter = 1; quarter <= 3; quarter++) {
      cube.apply(this.moves[this.completed].charAt(0))
      this.partialStates.push(cube.facelets())
    }
  }

  private turns(move: string): number { return move.endsWith('2') ? 2 : move.endsWith("'") ? 3 : 1 }
  private inverse(move: string): string {
    return move.endsWith('2') ? move : move.endsWith("'") ? move.charAt(0) : move + "'"
  }
  private addMistake(move: string): void {
    const last = this.mistakes[this.mistakes.length - 1]
    if (last !== undefined && last.charAt(0) === move.charAt(0)) {
      this.mistakes.pop()
      const turns = (this.turns(last) + this.turns(move)) % 4
      if (turns > 0) this.mistakes.push(move.charAt(0) + (turns === 2 ? '2' : turns === 3 ? "'" : ''))
    } else this.mistakes.push(move)
    this.mistakes = this.mistakes.slice(-64)
  }
}
