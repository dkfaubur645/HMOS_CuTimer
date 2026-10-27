import { CubeType } from '../models/types'

// 打乱配置接口
export interface ScrambleConfig {
  length: number       // 打乱步长，0 表示使用默认值
  preScramble: string  // 前缀旋转（如 "y2", "z'", "" 等）
}

// 默认打乱步长
const DEFAULT_LENGTH_2X2: number = 9
const DEFAULT_LENGTH_3X3: number = 20
const DEFAULT_LENGTH_4X4: number = 40
const DEFAULT_LENGTH_5X5: number = 60
const DEFAULT_LENGTH_PYRA: number = 10
const DEFAULT_LENGTH_SKEWB: number = 9

// 前缀旋转选项（参考 cstimer pre-scramble）
export const PRE_SCRAMBLES: string[] = [
  '', 'y', 'y2', "y'", 'z2', "z2 y", "z2 y2", "z2 y'",
  "z'", "z' y", "z' y2", "z' y'", 'z', 'z y', 'z y2', "z y'",
  "x'", "x' y", "x' y2", "x' y'", 'x', 'x y', 'x y2', "x y'"
]

export const PRE_SCRAMBLE_LABELS: string[] = [
  '无', 'y', 'y2', "y'", 'z2', 'z2 y', 'z2 y2', "z2 y'",
  "z'", "z' y", "z' y2", "z' y'", 'z', 'z y', 'z y2', "z y'",
  "x'", "x' y", "x' y2", "x' y'", 'x', 'x y', 'x y2', "x y'"
]

// 同轴组定义（3x3 使用）
const AXIS_GROUPS_3X3: string[][] = [
  ['R', 'L'],
  ['U', 'D'],
  ['F', 'B']
]

// 宽转对应关系
const WIDE_TURN_PAIRS: string[][] = [
  ['R', 'Rw'],
  ['L', 'Lw'],
  ['U', 'Uw'],
  ['D', 'Dw'],
  ['F', 'Fw'],
  ['B', 'Bw']
]

/**
 * 获取面所属的同轴组
 */
function getAxisGroup(face: string, axisGroups: string[][]): string[] {
  for (const group of axisGroups) {
    if (group.indexOf(face) !== -1) {
      return group
    }
  }
  return [face]
}

/**
 * 获取与指定面冲突的面列表（同面 + 对应宽转）
 * 用于 4x4/5x5 打乱：不允许连续同面，不允许外层与对应宽转连续
 */
function getConflictFaces4x4(face: string): string[] {
  const conflicts: string[] = [face]
  for (const pair of WIDE_TURN_PAIRS) {
    const idx = pair.indexOf(face)
    if (idx !== -1) {
      conflicts.push(pair[1 - idx])
      break
    }
  }
  return conflicts
}

/**
 * 从数组中随机选取一个元素
 */
function randomChoice(arr: string[]): string {
  return arr[Math.floor(Math.random() * arr.length)]
}

/**
 * 生成随机修饰符
 */
function randomModifier(modifiers: string[]): string {
  return modifiers[Math.floor(Math.random() * modifiers.length)]
}

/**
 * 3x3 打乱生成（20步）
 * 可用面：R, L, U, D, F, B
 * 修饰符：无, ', 2
 * 约束：不允许连续同面，不允许连续同轴
 */
function generateScramble3x3(length?: number): string {
  const faces: string[] = ['R', 'L', 'U', 'D', 'F', 'B']
  const modifiers: string[] = ['', "'", '2']
  const moveLen: number = length && length > 0 ? length : DEFAULT_LENGTH_3X3
  const moves: string[] = []
  let lastFace: string = ''

  for (let i = 0; i < moveLen; i++) {
    const excludedFaces: string[] = lastFace ? getAxisGroup(lastFace, AXIS_GROUPS_3X3) : []
    const availableFaces: string[] = faces.filter((f: string) => excludedFaces.indexOf(f) === -1)
    const face: string = randomChoice(availableFaces)
    const modifier: string = randomModifier(modifiers)
    moves.push(face + modifier)
    lastFace = face
  }

  return moves.join(' ')
}

/**
 * 2x2 打乱生成（9步）
 * 可用面：R, U, F
 * 修饰符：无, ', 2
 * 约束：不允许连续同面
 */
function generateScramble2x2(length?: number): string {
  const faces: string[] = ['R', 'U', 'F']
  const modifiers: string[] = ['', "'", '2']
  const moveLen: number = length && length > 0 ? length : DEFAULT_LENGTH_2X2
  const moves: string[] = []
  let lastFace: string = ''

  for (let i = 0; i < moveLen; i++) {
    const availableFaces: string[] = faces.filter((f: string) => f !== lastFace)
    const face: string = randomChoice(availableFaces)
    const modifier: string = randomModifier(modifiers)
    moves.push(face + modifier)
    lastFace = face
  }

  return moves.join(' ')
}

/**
 * 4x4 打乱生成（40步）
 * 可用面：R, L, U, D, F, B, Rw, Lw, Uw, Dw, Fw, Bw
 * 修饰符：无, ', 2
 * 约束：不允许连续同面，外层与对应宽转也不能连续
 */
function generateScramble4x4(length?: number): string {
  const faces: string[] = ['R', 'L', 'U', 'D', 'F', 'B', 'Rw', 'Lw', 'Uw', 'Dw', 'Fw', 'Bw']
  const modifiers: string[] = ['', "'", '2']
  const moveLen: number = length && length > 0 ? length : DEFAULT_LENGTH_4X4
  const moves: string[] = []
  let lastFace: string = ''

  for (let i = 0; i < moveLen; i++) {
    const excludedFaces: string[] = lastFace ? getConflictFaces4x4(lastFace) : []
    const availableFaces: string[] = faces.filter((f: string) => excludedFaces.indexOf(f) === -1)
    const face: string = randomChoice(availableFaces)
    const modifier: string = randomModifier(modifiers)
    moves.push(face + modifier)
    lastFace = face
  }

  return moves.join(' ')
}

/**
 * 5x5 打乱生成（60步）
 * 可用面：R, L, U, D, F, B, Rw, Lw, Uw, Dw, Fw, Bw
 * 修饰符：无, ', 2
 * 约束同4x4
 */
function generateScramble5x5(length?: number): string {
  const faces: string[] = ['R', 'L', 'U', 'D', 'F', 'B', 'Rw', 'Lw', 'Uw', 'Dw', 'Fw', 'Bw']
  const modifiers: string[] = ['', "'", '2']
  const moveLen: number = length && length > 0 ? length : DEFAULT_LENGTH_5X5
  const moves: string[] = []
  let lastFace: string = ''

  for (let i = 0; i < moveLen; i++) {
    const excludedFaces: string[] = lastFace ? getConflictFaces4x4(lastFace) : []
    const availableFaces: string[] = faces.filter((f: string) => excludedFaces.indexOf(f) === -1)
    const face: string = randomChoice(availableFaces)
    const modifier: string = randomModifier(modifiers)
    moves.push(face + modifier)
    lastFace = face
  }

  return moves.join(' ')
}

/**
 * Pyraminx 金字塔打乱生成（10步 + tips）
 * 可用面：U, L, R, B
 * 修饰符：无, '
 * 前4步可加 u, l, r, b (tips)
 */
function generateScramblePyraminx(length?: number): string {
  const faces: string[] = ['U', 'L', 'R', 'B']
  const faceModifiers: string[] = ['', "'"]
  const faceLength: number = length && length > 0 ? length : DEFAULT_LENGTH_PYRA
  const moves: string[] = []
  let lastFace: string = ''

  for (let i = 0; i < faceLength; i++) {
    const availableFaces: string[] = faces.filter((f: string) => f !== lastFace)
    const face: string = randomChoice(availableFaces)
    const modifier: string = randomModifier(faceModifiers)
    moves.push(face + modifier)
    lastFace = face
  }

  // 添加 tips（u, l, r, b），每个 tip 随机选择：不出现 / 无修饰 / 带 ' 修饰
  const tips: string[] = ['u', 'l', 'r', 'b']
  for (const tip of tips) {
    const rand: number = Math.floor(Math.random() * 3) // 0=不添加, 1=无修饰, 2=带'
    if (rand === 1) {
      moves.push(tip)
    } else if (rand === 2) {
      moves.push(tip + "'")
    }
    // rand === 0 时不添加此 tip
  }

  return moves.join(' ')
}

/**
 * Skewb 斜转打乱生成（9步）
 * 可用面：R, L, U, B
 * 修饰符：无, '
 */
function generateScrambleSkewb(length?: number): string {
  const faces: string[] = ['R', 'L', 'U', 'B']
  const modifiers: string[] = ['', "'"]
  const moveLen: number = length && length > 0 ? length : DEFAULT_LENGTH_SKEWB
  const moves: string[] = []
  let lastFace: string = ''

  for (let i = 0; i < moveLen; i++) {
    const availableFaces: string[] = faces.filter((f: string) => f !== lastFace)
    const face: string = randomChoice(availableFaces)
    const modifier: string = randomModifier(modifiers)
    moves.push(face + modifier)
    lastFace = face
  }

  return moves.join(' ')
}

/**
 * 根据魔方类型生成打乱公式（默认配置）
 * @param cubeType 魔方类型
 * @returns 打乱公式字符串，步骤用空格分隔
 */
export function generateScramble(cubeType: CubeType): string {
  return generateScrambleWithConfig(cubeType, { length: 0, preScramble: '' } as ScrambleConfig)
}

/**
 * 根据魔方类型和配置生成打乱公式
 * @param cubeType 魔方类型
 * @param config 打乱配置（步长 + 前缀旋转）
 * @returns 打乱公式字符串
 */
export function generateScrambleWithConfig(cubeType: CubeType, config: ScrambleConfig): string {
  let scramble: string = ''
  const len: number = config.length
  switch (cubeType) {
    case CubeType.TWO:
      scramble = generateScramble2x2(len)
      break
    case CubeType.THREE:
      scramble = generateScramble3x3(len)
      break
    case CubeType.FOUR:
      scramble = generateScramble4x4(len)
      break
    case CubeType.FIVE:
      scramble = generateScramble5x5(len)
      break
    case CubeType.PYRA:
      scramble = generateScramblePyraminx(len)
      break
    case CubeType.SKEWB:
      scramble = generateScrambleSkewb(len)
      break
    default:
      return '暂不支持'
  }
  if (config.preScramble.length > 0) {
    scramble = config.preScramble + ' ' + scramble
  }
  return scramble
}

/**
 * 获取指定魔方类型的默认步长
 */
export function getDefaultLength(cubeType: CubeType): number {
  switch (cubeType) {
    case CubeType.TWO:
      return DEFAULT_LENGTH_2X2
    case CubeType.THREE:
      return DEFAULT_LENGTH_3X3
    case CubeType.FOUR:
      return DEFAULT_LENGTH_4X4
    case CubeType.FIVE:
      return DEFAULT_LENGTH_5X5
    case CubeType.PYRA:
      return DEFAULT_LENGTH_PYRA
    case CubeType.SKEWB:
      return DEFAULT_LENGTH_SKEWB
    default:
      return 20
  }
}
