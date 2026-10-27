import { SmartSolveDetails, SmartSolveStep } from '../models/types'
import { CubeState } from '../bluetooth/CubePosition'
import { CubePosition } from '../bluetooth/BleTypes'

export function formatStepTime(time: number | null): string {
  if (time === null || !Number.isFinite(time) || time < 0) return '—'
  return (time / 1000).toFixed(3)
}

export class SmartSolveTimeline {
  steps: SmartSolveStep[] = []
  moves: string[] = []
  validTimes: boolean = false
  replayable: boolean = false
  tps: string = '—'
  private initial: CubePosition | null = null

  constructor(details: SmartSolveDetails, duration: number) {
    this.moves = Array.isArray(details.moves) ? details.moves.slice() : []
    const times = Array.isArray(details.timestamps) ? details.timestamps : []
    const durationValid = Number.isFinite(duration) && duration >= 0
    this.validTimes = durationValid && this.moves.length > 0 && times.length === this.moves.length &&
      times[0] === 0 && times.every((time: number, index: number) => Number.isFinite(time) && time >= 0 &&
      time <= duration && (index === 0 || time >= times[index - 1]))
    const flags = Array.isArray(details.estimatedMoves) && details.estimatedMoves.length === this.moves.length ?
      details.estimatedMoves : null
    this.steps = this.moves.map((move: string, index: number): SmartSolveStep => ({
      index: index + 1, move: move,
      elapsed: this.validTimes ? times[index] : null,
      interval: this.validTimes && index > 0 ? times[index] - times[index - 1] : null,
      estimated: flags === null ? details.timingEstimated === true : flags[index]
    }))
    if (durationValid && duration > 0 && this.moves.length > 0) this.tps = (this.moves.length * 1000 / duration).toFixed(2)
    if (this.moves.length === 0 || !this.moves.every((move: string) => /^[URFDLB](2|')?$/.test(move))) return
    // Successful records end solved. Infer the initial cubies by undoing all
    // moves, then verify against the saved initial facelets before offering replay.
    const initial = new CubeState()
    for (let index = this.moves.length - 1; index >= 0; index--) {
      const move = this.moves[index]
      initial.apply(move.endsWith('2') ? move : move.endsWith("'") ? move.charAt(0) : move + "'")
    }
    if (initial.facelets() !== details.initialFacelets) return
    this.initial = { cp: initial.cp.slice(), co: initial.co.slice(), ep: initial.ep.slice(), eo: initial.eo.slice() }
    this.replayable = true
  }

  faceletsAt(index: number): string {
    if (this.initial === null || !Number.isInteger(index) || index < 0 || index > this.moves.length) return ''
    const state = new CubeState(this.initial)
    for (let step = 0; step < index; step++) state.apply(this.moves[step])
    return state.facelets()
  }

  delayBefore(index: number): number {
    if (index <= 1) return 0
    const step = this.steps[index - 1]
    return step !== undefined && step.interval !== null ? step.interval : 350
  }

  copyText(): string {
    const lines = ['步骤\t转动\t累计时间(s)\t间隔(s)\t备注']
    for (const step of this.steps) {
      lines.push(`${step.index}\t${step.move}\t${formatStepTime(step.elapsed)}\t` +
        `${step.index === 1 ? '首转' : formatStepTime(step.interval)}\t${step.estimated ? '估算' : ''}`)
    }
    return lines.join('\n')
  }
}
