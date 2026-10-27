// GAN cubie/facelet mapping adapted from Andy Fedotov's gan-web-bluetooth (MIT).
// See THIRD_PARTY_NOTICES.md for attribution and license.
import { CubePosition } from './BleTypes'

const CORNERS: number[][] = [[8, 9, 20], [6, 18, 38], [0, 36, 47], [2, 45, 11],
  [29, 26, 15], [27, 44, 24], [33, 53, 42], [35, 17, 51]]
const EDGES: number[][] = [[5, 10], [7, 19], [3, 37], [1, 46], [32, 16], [28, 25],
  [30, 43], [34, 52], [23, 12], [21, 41], [50, 39], [48, 14]]
const MOVE_CP: number[][] = [
  [3, 0, 1, 2, 4, 5, 6, 7], [4, 1, 2, 0, 7, 5, 6, 3], [1, 5, 2, 3, 0, 4, 6, 7],
  [0, 1, 2, 3, 5, 6, 7, 4], [0, 2, 6, 3, 4, 1, 5, 7], [0, 1, 3, 7, 4, 5, 2, 6]
]
const MOVE_CO: number[][] = [
  [0, 0, 0, 0, 0, 0, 0, 0], [2, 0, 0, 1, 1, 0, 0, 2], [1, 2, 0, 0, 2, 1, 0, 0],
  [0, 0, 0, 0, 0, 0, 0, 0], [0, 1, 2, 0, 0, 2, 1, 0], [0, 0, 1, 2, 0, 0, 2, 1]
]
const MOVE_EP: number[][] = [
  [3, 0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11], [8, 1, 2, 3, 11, 5, 6, 7, 4, 9, 10, 0],
  [0, 9, 2, 3, 4, 8, 6, 7, 1, 5, 10, 11], [0, 1, 2, 3, 5, 6, 7, 4, 8, 9, 10, 11],
  [0, 1, 10, 3, 4, 5, 9, 7, 8, 2, 6, 11], [0, 1, 2, 11, 4, 5, 6, 10, 8, 9, 3, 7]
]
const MOVE_EO: number[][] = [
  [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [0, 1, 0, 0, 0, 1, 0, 0, 1, 1, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 1, 1]
]

function parity(values: number[]): number {
  let result = 0
  for (let i = 0; i < values.length; i++) {
    for (let j = i + 1; j < values.length; j++) {
      if (values[i] > values[j]) result ^= 1
    }
  }
  return result
}

function validPermutation(values: number[], count: number): boolean {
  return values.length === count && values.every((v: number) => Number.isInteger(v) && v >= 0 && v < count) &&
    new Set<number>(values).size === count
}

export function validPosition(p: CubePosition): boolean {
  return validPermutation(p.cp, 8) && validPermutation(p.ep, 12) && p.co.length === 8 && p.eo.length === 12 &&
    p.co.every((v: number) => Number.isInteger(v) && v >= 0 && v < 3) &&
    p.eo.every((v: number) => v === 0 || v === 1) &&
    p.co.reduce((a: number, b: number) => a + b, 0) % 3 === 0 &&
    p.eo.reduce((a: number, b: number) => a + b, 0) % 2 === 0 && parity(p.cp) === parity(p.ep)
}

export class CubeState {
  cp: number[] = [0, 1, 2, 3, 4, 5, 6, 7]
  co: number[] = [0, 0, 0, 0, 0, 0, 0, 0]
  ep: number[] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
  eo: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

  constructor(position: CubePosition | null = null) {
    if (position !== null) {
      if (!validPosition(position)) throw new Error('无效的魔方状态：状态数据不符合三阶魔方规则')
      this.cp = position.cp.slice()
      this.co = position.co.slice()
      this.ep = position.ep.slice()
      this.eo = position.eo.slice()
    }
  }

  apply(move: string): void {
    if (!/^[URFDLB](2|')?$/.test(move)) throw new Error('无效转动')
    const face = 'URFDLB'.indexOf(move.charAt(0))
    const turns = move.endsWith('2') ? 2 : move.endsWith("'") ? 3 : 1
    for (let t = 0; t < turns; t++) {
      const cp = this.cp.slice()
      const co = this.co.slice()
      const ep = this.ep.slice()
      const eo = this.eo.slice()
      for (let i = 0; i < 8; i++) {
        this.cp[i] = cp[MOVE_CP[face][i]]
        this.co[i] = (co[MOVE_CP[face][i]] + MOVE_CO[face][i]) % 3
      }
      for (let i = 0; i < 12; i++) {
        this.ep[i] = ep[MOVE_EP[face][i]]
        this.eo[i] = eo[MOVE_EP[face][i]] ^ MOVE_EO[face][i]
      }
    }
  }

  isSolved(): boolean {
    return this.cp.every((v: number, i: number) => v === i && this.co[i] === 0) &&
      this.ep.every((v: number, i: number) => v === i && this.eo[i] === 0)
  }

  facelets(): string {
    const faces = 'URFDLB'
    const result: string[] = []
    for (let i = 0; i < 54; i++) result.push(faces.charAt(Math.floor(i / 9)))
    for (let i = 0; i < 8; i++) {
      for (let p = 0; p < 3; p++) {
        result[CORNERS[i][(p + this.co[i]) % 3]] = faces.charAt(Math.floor(CORNERS[this.cp[i]][p] / 9))
      }
    }
    for (let i = 0; i < 12; i++) {
      for (let p = 0; p < 2; p++) {
        result[EDGES[i][(p + this.eo[i]) % 2]] = faces.charAt(Math.floor(EDGES[this.ep[i]][p] / 9))
      }
    }
    return result.join('')
  }

  static fromScramble(scramble: string): CubeState {
    const state = new CubeState()
    const tokens = scramble.trim().split(/\s+/)
    for (const token of tokens) {
      if (token !== '') state.apply(token)
    }
    return state
  }
}
