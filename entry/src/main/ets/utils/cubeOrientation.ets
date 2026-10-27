import { CubeQuaternion } from '../bluetooth/BleTypes'

export function identityOrientation(): CubeQuaternion { return { x: 0, y: 0, z: 0, w: 1 } }

export function normalizeOrientation(q: CubeQuaternion): CubeQuaternion | null {
  const length = Math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
  if (!Number.isFinite(length) || length < 0.0001) return null
  return { x: q.x / length, y: q.y / length, z: q.z / length, w: q.w / length }
}

export function multiplyOrientation(a: CubeQuaternion, b: CubeQuaternion): CubeQuaternion {
  return {
    x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
    y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
    z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
    w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
  }
}

export function orientationDot(a: CubeQuaternion, b: CubeQuaternion): number {
  return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
}

// Interpolate along the shorter arc: q and -q describe the same rotation.
export function interpolateOrientation(a: CubeQuaternion, b: CubeQuaternion, amount: number): CubeQuaternion {
  let cosine = orientationDot(a, b)
  const sign = cosine < 0 ? -1 : 1
  cosine = Math.min(1, Math.abs(cosine))
  const t = Math.max(0, Math.min(1, amount))
  const angle = Math.acos(cosine)
  const denominator = Math.sin(angle)
  const left = cosine > 0.9995 ? 1 - t : Math.sin((1 - t) * angle) / denominator
  const right = (cosine > 0.9995 ? t : Math.sin(t * angle) / denominator) * sign
  return normalizeOrientation({ x: left * a.x + right * b.x, y: left * a.y + right * b.y,
    z: left * a.z + right * b.z, w: left * a.w + right * b.w }) || identityOrientation()
}

export class CubeOrientationTracker {
  private basis: CubeQuaternion | null = null
  private latest: CubeQuaternion | null = null

  update(raw: CubeQuaternion): CubeQuaternion | null {
    // GAN: +X red, +Y blue, +Z white. Renderer: +X red, +Y white, +Z green.
    const next = normalizeOrientation({ x: raw.x, y: raw.z, z: -raw.y, w: raw.w })
    if (next === null) return null
    this.latest = next
    if (this.basis === null) this.recenter()
    return normalizeOrientation(multiplyOrientation(this.basis!, next))
  }

  recenter(): void {
    if (this.latest !== null) {
      this.basis = { x: -this.latest.x, y: -this.latest.y, z: -this.latest.z, w: this.latest.w }
    }
  }

  reset(): void { this.basis = null; this.latest = null }
}
