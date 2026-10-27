// GAN overlapping AES-CBC scheme adapted from gan-web-bluetooth (MIT).
import { cryptoFramework } from '@kit.CryptoArchitectureKit'

export function normalizeMac(value: string): string {
  const hex = value.replace(/[:-]|\s/g, '').toUpperCase()
  if (!/^[0-9A-F]{12}$/.test(hex) || hex === '000000000000' || hex === 'FFFFFFFFFFFF') return ''
  const parts: string[] = []
  for (let i = 0; i < 12; i += 2) parts.push(hex.substring(i, i + 2))
  return parts.join(':')
}

export class GanCrypto {
  private key: cryptoFramework.SymKey
  private iv: Uint8Array

  constructor(mac: string, moyu: boolean = false) {
    const normalized = normalizeMac(mac)
    if (normalized === '') throw new Error('请输入有效的魔方蓝牙地址')
    const key = new Uint8Array(moyu ?
      [5, 18, 2, 69, 2, 1, 41, 86, 18, 120, 18, 118, 129, 1, 8, 3] :
      [1, 2, 66, 40, 49, 145, 22, 7, 32, 5, 24, 84, 66, 17, 18, 83])
    this.iv = new Uint8Array(moyu ?
      [1, 68, 40, 6, 134, 33, 34, 40, 81, 5, 8, 49, 130, 2, 33, 6] :
      [17, 3, 50, 40, 33, 1, 118, 39, 32, 149, 120, 20, 50, 18, 2, 67])
    const salt = normalized.split(':').reverse().map((part: string) => parseInt(part, 16))
    for (let i = 0; i < 6; i++) {
      key[i] = (key[i] + salt[i]) % 255
      this.iv[i] = (this.iv[i] + salt[i]) % 255
    }
    this.key = cryptoFramework.createSymKeyGenerator('AES128').convertKeySync({ data: key })
  }

  private chunk(buffer: Uint8Array, offset: number, encrypt: boolean): void {
    const cipher = cryptoFramework.createCipher('AES128|CBC|NoPadding')
    const params: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: this.iv } }
    cipher.initSync(encrypt ? cryptoFramework.CryptoMode.ENCRYPT_MODE : cryptoFramework.CryptoMode.DECRYPT_MODE,
      this.key, params)
    buffer.set(cipher.doFinalSync({ data: buffer.slice(offset, offset + 16) }).data, offset)
  }

  encrypt(data: Uint8Array): Uint8Array {
    if (data.length < 16) throw new Error('蓝牙数据长度不足')
    const result = new Uint8Array(data)
    this.chunk(result, 0, true)
    if (result.length > 16) this.chunk(result, result.length - 16, true)
    return result
  }

  decrypt(data: Uint8Array): Uint8Array {
    if (data.length < 16) throw new Error('蓝牙数据长度不足')
    const result = new Uint8Array(data)
    if (result.length > 16) this.chunk(result, result.length - 16, false)
    this.chunk(result, 0, false)
    return result
  }
}
