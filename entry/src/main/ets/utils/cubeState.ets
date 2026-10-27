import { CubeType } from '../models/types'

// 面序约定 (移植自 cstimer): D=0, L=1, B=2, U=3, R=4, F=5

// 打乱公式面字母 → FRUBLD 索引
const FRUBLD: string = 'FRUBLD'

// 合法面字母集合
const VALID_FACES: string = 'FRUBLDfrubld'

/**
 * cstimer doslice — 对指定面的指定切片执行 q 次 90° 顺时针旋转
 * 移植自 cstimer/src/js/tools/image.js nnnImage.doslice
 *
 * @param posit 魔方状态数组（原地修改）
 * @param f     面索引 [0=D, 1=L, 2=B, 3=U, 4=R, 5=F]
 * @param d     切片深度 [0, size-1)，0 = 最外层
 * @param q     90° 旋转次数（1/2/3）
 * @param size  魔方阶数
 */
function doslice(posit: number[], f: number, d: number, q: number, size: number): void {
  const s2: number = size * size
  if (f > 5) {
    f -= 6
  }
  for (let k = 0; k < q; k++) {
    // 切片贴纸循环
    for (let i = 0; i < size; i++) {
      let f1: number = 0
      let f2: number = 0
      let f3: number = 0
      let f4: number = 0
      if (f === 0) { // D
        f1 = 6 * s2 - size * d - size + i
        f2 = 2 * s2 - size * d - 1 - i
        f3 = 3 * s2 - size * d - 1 - i
        f4 = 5 * s2 - size * d - size + i
      } else if (f === 1) { // L
        f1 = 3 * s2 + d + size * i
        f2 = 3 * s2 + d - size * (i + 1)
        f3 = s2 + d - size * (i + 1)
        f4 = 5 * s2 + d + size * i
      } else if (f === 2) { // B
        f1 = 3 * s2 + d * size + i
        f2 = 4 * s2 + size - 1 - d + size * i
        f3 = d * size + size - 1 - i
        f4 = 2 * s2 - 1 - d - size * i
      } else if (f === 3) { // U
        f1 = 4 * s2 + d * size + size - 1 - i
        f2 = 2 * s2 + d * size + i
        f3 = s2 + d * size + i
        f4 = 5 * s2 + d * size + size - 1 - i
      } else if (f === 4) { // R
        f1 = 6 * s2 - 1 - d - size * i
        f2 = size - 1 - d + size * i
        f3 = 2 * s2 + size - 1 - d + size * i
        f4 = 4 * s2 - 1 - d - size * i
      } else if (f === 5) { // F
        f1 = 4 * s2 - size - d * size + i
        f2 = 2 * s2 - size + d - size * i
        f3 = s2 - 1 - d * size - i
        f4 = 4 * s2 + d + size * i
      }
      const c: number = posit[f1]
      posit[f1] = posit[f2]
      posit[f2] = posit[f3]
      posit[f3] = posit[f4]
      posit[f4] = c
    }
    // 最外层：旋转面本身
    if (d === 0) {
      for (let i = 0; i + i < size; i++) {
        for (let j = 0; j + j < size - 1; j++) {
          const f1: number = f * s2 + i + j * size
          const f3: number = f * s2 + (size - 1 - i) + (size - 1 - j) * size
          let f2: number
          let f4: number
          if (f < 3) {
            f2 = f * s2 + (size - 1 - j) + i * size
            f4 = f * s2 + j + (size - 1 - i) * size
          } else {
            f4 = f * s2 + (size - 1 - j) + i * size
            f2 = f * s2 + j + (size - 1 - i) * size
          }
          const c: number = posit[f1]
          posit[f1] = posit[f2]
          posit[f2] = posit[f3]
          posit[f3] = posit[f4]
          posit[f4] = c
        }
      }
    }
  }
}

/**
 * 手动解析单个打乱步骤（替代正则，兼容 ArkTS）
 * 支持: R, U', F2, Rw, 2Rw, Rw2, Rw', x, y, z 等
 * @returns [faceIdx, width, power, extraWidth] 或 null（无效步骤）
 */
function parseMoveStr(token: string): number[] | null {
  if (token.length === 0) {
    return null
  }
  let idx: number = 0

  // 解析可选的前缀数字（如 "2Rw" 中的 "2"）
  let prefixNum: number = 0
  while (idx < token.length && token.charCodeAt(idx) >= 48 && token.charCodeAt(idx) <= 57) {
    prefixNum = prefixNum * 10 + (token.charCodeAt(idx) - 48)
    idx++
  }

  // 解析面字母
  if (idx >= token.length) {
    return null
  }
  const faceChar: string = token[idx]
  const f: number = VALID_FACES.indexOf(faceChar)
  if (f === -1) {
    return null
  }
  idx++

  // 解析可选的 'w'（宽转标记）
  let hasWide: boolean = false
  if (idx < token.length && token[idx] === 'w') {
    hasWide = true
    idx++
  }

  // 解析修饰符 ' 或 2
  let modifier: string = ''
  if (idx < token.length && (token[idx] === '\'' || token[idx] === '2')) {
    modifier = token[idx]
    idx++
  }

  // 计算 width（层数）
  let w: number = 1
  if (prefixNum > 0) {
    w = prefixNum
  } else if (hasWide || f > 5) {
    w = 2
  }

  // 计算 power: 1=90°CW, 2=180°, 3=270°CW(=CCW)
  let p: number = 1
  if (modifier === '2') {
    p = 2
  } else if (modifier === '\'') {
    p = 3
  }
  // 小写字母 (frubld) 反向
  if (f > 5 && f <= 11) {
    p = 4 - p
  }

  return [f, w, p]
}

/**
 * 解析打乱公式为 [faceIdx, width, power] 元组序列
 * 移植自 cstimer cubeutil.parseScramble
 *
 * @param scramble 打乱公式字符串
 * @param moveMap  面字母到索引的映射（如 "DLBURF"）
 * @returns 解析后的移动序列
 */
function parseScramble(scramble: string, moveMap: string): Array<Array<number>> {
  const moveseq: Array<Array<number>> = []
  const moves: string[] = scramble.split(' ')
  for (let s = 0; s < moves.length; s++) {
    const parsed: number[] | null = parseMoveStr(moves[s])
    if (parsed === null) {
      continue
    }
    const f: number = parsed[0]
    const w: number = parsed[1]
    const p: number = parsed[2]

    if (f > 11) {
      // 整体旋转 (x=12, y=13, z=14) — 打乱生成器不会产生，保留兼容
      const rotFaceMap: number[] = [0, 4, 5]
      const mappedF: number = rotFaceMap[f % 3]
      const fi: number = moveMap.indexOf(FRUBLD.charAt(mappedF))
      moveseq.push([fi, 2, p])
      moveseq.push([fi, 1, 4 - p])
      continue
    }

    const fi: number = moveMap.indexOf(FRUBLD.charAt(f % 6))
    moveseq.push([fi, w, p])
  }
  return moveseq
}

/**
 * 将负功率值归一化为正数（等效顺时针旋转次数）
 */
function normalizePower(power: number, size: number): number {
  if (power < 0) {
    return ((power % (2 * size)) + 2 * size) % (2 * size)
  }
  return power
}

/**
 * 根据打乱公式计算魔方状态（cstimer 面序 D,L,B,U,R,F）
 * 移植自 cstimer nnnImage.genPosit
 */
function genPosit(size: number, moveseq: string): number[] {
  const posit: number[] = []
  let cnt: number = 0
  for (let i = 0; i < 6; i++) {
    for (let f = 0; f < size * size; f++) {
      posit[cnt++] = i
    }
  }

  const moves: Array<Array<number>> = parseScramble(moveseq, 'DLBURF')
  for (let s = 0; s < moves.length; s++) {
    const faceIdx: number = moves[s][0]
    const width: number = moves[s][1]
    const power: number = moves[s][2]

    if (width === -1) {
      // 整体旋转: 反向转前 size-1 层 + 对面正向转
      const np: number = normalizePower(-power, size)
      for (let d = 0; d < size - 1; d++) {
        doslice(posit, faceIdx, d, np, size)
      }
      const np2: number = normalizePower(power + 4, size)
      doslice(posit, (faceIdx + 3) % 6, 0, np2, size)
    } else {
      // 普通/宽转: 对每一层分别执行切片
      const np: number = normalizePower(power, size)
      for (let d = 0; d < width; d++) {
        doslice(posit, faceIdx, d, np, size)
      }
    }
  }

  return posit
}

/**
 * 获取魔方阶数
 */
function getNForCubeType(cubeType: CubeType): number {
  switch (cubeType) {
    case CubeType.TWO: return 2
    case CubeType.THREE: return 3
    case CubeType.FOUR: return 4
    case CubeType.FIVE: return 5
    default: return 0
  }
}

/**
 * 根据打乱公式计算魔方打乱后状态
 * @param scramble 打乱公式（空格分隔的转动序列）
 * @param cubeType 魔方类型
 * @returns 数字数组，长度 6*n*n，面序 D(0),L(1),B(2),U(3),R(4),F(5)
 *          不支持的类型返回空数组
 */
export function getScrambledState(scramble: string, cubeType: CubeType): number[] {
  const n: number = getNForCubeType(cubeType)
  if (n === 0) {
    return []
  }
  return genPosit(n, scramble)
}
