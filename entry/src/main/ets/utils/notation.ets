/**
 * 孙氏魔方中文标记（孙氏中标）对照表
 * 参考：https://2mf8.com/cube3.html
 * 支持二阶（R,U,F）和三阶（R,L,U,D,F,B）的所有基本转动
 */

// 孙氏中标映射表 —— key 为 WCA 标准记法，value 为对应中文字符
const SUN_CN_MAP: Record<string, string> = {
  // F 面
  'F': '压',
  "F'": '提',
  'F2': '压再',
  "F'2": '提再',
  // B 面
  'B': '左',
  "B'": '右',
  'B2': '左再',
  "B'2": '右再',
  // R 面
  'R': '上',
  "R'": '下',
  'R2': '上再',
  "R'2": '下再',
  // L 面
  'L': '底',
  "L'": '顶',
  'L2': '底再',
  "L'2": '顶再',
  // U 面
  'U': '勾',
  "U'": '回',
  'U2': '勾再',
  "U'2": '回再',
  // D 面
  'D': '拨',
  "D'": '旋',
  'D2': '拨再',
  "D'2": '旋再',
  // 双层转动 Rw/r
  'Rw': '双上',
  "Rw'": '双下',
  'Rw2': '双上再',
  "Rw'2": '双下再',
  'r': '双上',
  "r'": '双下',
  'r2': '双上再',
  "r'2": '双下再',
  // 双层转动 Lw/l
  'Lw': '双底',
  "Lw'": '双顶',
  'Lw2': '双底再',
  "Lw'2": '双顶再',
  'l': '双底',
  "l'": '双顶',
  'l2': '双底再',
  "l'2": '双顶再',
  // 双层转动 Uw/u
  'Uw': '双勾',
  "Uw'": '双回',
  'Uw2': '双勾再',
  "Uw'2": '双回再',
  'u': '双勾',
  "u'": '双回',
  'u2': '双勾再',
  "u'2": '双回再',
  // 双层转动 Dw/d
  'Dw': '双拨',
  "Dw'": '双旋',
  'Dw2': '双拨再',
  "Dw'2": '双旋再',
  'd': '双拨',
  "d'": '双旋',
  'd2': '双拨再',
  "d'2": '双旋再',
  // 双层转动 Fw/f
  'Fw': '双压',
  "Fw'": '双提',
  'Fw2': '双压再',
  "Fw'2": '双提再',
  'f': '双压',
  "f'": '双提',
  'f2': '双压再',
  "f'2": '双提再',
  // 双层转动 Bw/b
  'Bw': '双左',
  "Bw'": '双右',
  'Bw2': '双左再',
  "Bw'2": '双右再',
  'b': '双左',
  "b'": '双右',
  'b2': '双左再',
  "b'2": '双右再',
  // 整体旋转
  'x': '推',
  "x'": '拉',
  'x2': '推再',
  "x'2": '拉再',
  'y': '转',
  "y'": '翻',
  'y2': '转再',
  "y'2": '翻再',
  'z': '顺',
  "z'": '逆',
  'z2': '顺再',
  "z'2": '逆再'
}

/**
 * 将 WCA 标准英文打乱公式转换为孙氏中文标记
 * @param scramble WCA 标准公式（空格分隔，如 "R U R' F R' F' U2"）
 * @returns 孙氏中文标记字符串（空格分隔）
 */
export function toSunNotation(scramble: string): string {
  if (scramble.length === 0) {
    return ''
  }
  const tokens: string[] = scramble.split(' ')
  const converted: string[] = []
  for (let i = 0; i < tokens.length; i++) {
    const token: string = tokens[i]
    if (token.length === 0) {
      continue
    }
    const cn: string | undefined = SUN_CN_MAP[token]
    if (cn !== undefined) {
      converted.push(cn)
    } else {
      // 未知标记保持原样
      converted.push(token)
    }
  }
  return converted.join(' ')
}
