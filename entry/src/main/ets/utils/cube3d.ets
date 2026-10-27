import { CubeQuaternion } from '../bluetooth/BleTypes'
export interface CubeVector { x: number; y: number; z: number }
export interface CubePoint { x: number; y: number }
export interface CubeSurface {
  vertices: CubeVector[]
  normal: CubeVector
  cubie: CubeVector
  color: string
  sticker: number
}
export interface CubePolygon {
  points: CubePoint[]
  depth: number
  color: string
  sticker: number
}
interface FaceBasis { normal: CubeVector; right: CubeVector; down: CubeVector }

const BASES: FaceBasis[] = [
  { normal: { x: 0, y: 1, z: 0 }, right: { x: 1, y: 0, z: 0 }, down: { x: 0, y: 0, z: 1 } },
  { normal: { x: 1, y: 0, z: 0 }, right: { x: 0, y: 0, z: -1 }, down: { x: 0, y: -1, z: 0 } },
  { normal: { x: 0, y: 0, z: 1 }, right: { x: 1, y: 0, z: 0 }, down: { x: 0, y: -1, z: 0 } },
  { normal: { x: 0, y: -1, z: 0 }, right: { x: 1, y: 0, z: 0 }, down: { x: 0, y: 0, z: -1 } },
  { normal: { x: -1, y: 0, z: 0 }, right: { x: 0, y: 0, z: 1 }, down: { x: 0, y: -1, z: 0 } },
  { normal: { x: 0, y: 0, z: -1 }, right: { x: -1, y: 0, z: 0 }, down: { x: 0, y: -1, z: 0 } }
]

function sum(a: CubeVector, b: CubeVector, scale: number = 1): CubeVector {
  return { x: a.x + b.x * scale, y: a.y + b.y * scale, z: a.z + b.z * scale }
}
function dot(a: CubeVector, b: CubeVector): number { return a.x * b.x + a.y * b.y + a.z * b.z }

function quad(center: CubeVector, basis: FaceBasis, half: number): CubeVector[] {
  return [sum(sum(center, basis.right, -half), basis.down, -half),
    sum(sum(center, basis.right, -half), basis.down, half),
    sum(sum(center, basis.right, half), basis.down, half),
    sum(sum(center, basis.right, half), basis.down, -half)]
}

export function validFacelets(value: string): boolean {
  return value.length === 54 && /^[URFDLB]+$/.test(value)
}

function stickerColor(face: string): string {
  switch (face) {
    case 'U': return '#F4F6FC'
    case 'R': return '#F3424D'
    case 'F': return '#19BB79'
    case 'D': return '#FFD336'
    case 'L': return '#FF8A35'
    case 'B': return '#3287F5'
    default: return '#555D6D'
  }
}

export function createCubeMesh(facelets: string): CubeSurface[] {
  if (!validFacelets(facelets)) return []
  const result: CubeSurface[] = []
  for (let x = -1; x <= 1; x++) {
    for (let y = -1; y <= 1; y++) {
      for (let z = -1; z <= 1; z++) {
        const cubie: CubeVector = { x: x, y: y, z: z }
        for (const basis of BASES) {
          result.push({ vertices: quad(sum(cubie, basis.normal, 0.49), basis, 0.49),
            normal: basis.normal, cubie: cubie, color: '#171C25', sticker: -1 })
        }
      }
    }
  }
  for (let face = 0; face < 6; face++) {
    const basis = BASES[face]
    for (let row = 0; row < 3; row++) {
      for (let col = 0; col < 3; col++) {
        const cubie = sum(sum(basis.normal, basis.right, col - 1), basis.down, row - 1)
        const center = sum(cubie, basis.normal, 0.501)
        const index = face * 9 + row * 3 + col
        result.push({ vertices: quad(center, basis, 0.427), normal: basis.normal, cubie: cubie,
          color: stickerColor(facelets.charAt(index)), sticker: index })
      }
    }
  }
  return result
}

// Rodrigues rotation: clockwise face turns are negative about the outward normal.
function rotate(v: CubeVector, axis: CubeVector, radians: number): CubeVector {
  const c = Math.cos(radians)
  const s = Math.sin(radians)
  const d = dot(v, axis) * (1 - c)
  return {
    x: v.x * c + (axis.y * v.z - axis.z * v.y) * s + axis.x * d,
    y: v.y * c + (axis.z * v.x - axis.x * v.z) * s + axis.y * d,
    z: v.z * c + (axis.x * v.y - axis.y * v.x) * s + axis.z * d
  }
}

export function turnVector(v: CubeVector, cubie: CubeVector, move: string, progress: number): CubeVector {
  const face = 'URFDLB'.indexOf(move.charAt(0))
  if (face < 0 || !/^[URFDLB](2|')?$/.test(move)) return v
  const axis = BASES[face].normal
  if (dot(cubie, axis) < 0.5) return v
  const turns = move.endsWith('2') ? 2 : move.endsWith("'") ? -1 : 1
  return rotate(v, axis, -Math.PI / 2 * turns * progress)
}

function view(v: CubeVector, yaw: number, pitch: number): CubeVector {
  return rotate(rotate(v, { x: 0, y: 1, z: 0 }, yaw), { x: 1, y: 0, z: 0 }, pitch)
}

export function orientVector(v: CubeVector, q: CubeQuaternion | null): CubeVector {
  if (q === null) return v
  const tx = 2 * (q.y * v.z - q.z * v.y)
  const ty = 2 * (q.z * v.x - q.x * v.z)
  const tz = 2 * (q.x * v.y - q.y * v.x)
  return { x: v.x + q.w * tx + q.y * tz - q.z * ty,
    y: v.y + q.w * ty + q.z * tx - q.x * tz,
    z: v.z + q.w * tz + q.x * ty - q.y * tx }
}

export function projectCube(mesh: CubeSurface[], yaw: number, pitch: number, width: number, height: number,
  move: string = '', progress: number = 0, orientation: CubeQuaternion | null = null): CubePolygon[] {
  const result: CubePolygon[] = []
  // Fit the circumscribed sphere, including a layer halfway through its turn.
  const scale = Math.min(width, height) * 0.17
  for (const surface of mesh) {
    const normal = view(orientVector(turnVector(surface.normal, surface.cubie, move, progress), orientation), yaw, pitch)
    const vertices = surface.vertices.map((v: CubeVector) =>
      view(orientVector(turnVector(v, surface.cubie, move, progress), orientation), yaw, pitch))
    const center: CubeVector = { x: 0, y: 0, z: 0 }
    for (const vertex of vertices) {
      center.x += vertex.x / 4
      center.y += vertex.y / 4
      center.z += vertex.z / 4
    }
    if (normal.z * (8 - center.z) - normal.x * center.x - normal.y * center.y <= 0) continue
    const points: CubePoint[] = vertices.map((v: CubeVector): CubePoint => {
      const perspective = 8 / (8 - v.z)
      return { x: width / 2 + v.x * scale * perspective, y: height / 2 - v.y * scale * perspective }
    })
    result.push({ points: points, depth: center.z, color: surface.color, sticker: surface.sticker })
  }
  result.sort((a: CubePolygon, b: CubePolygon) => a.depth - b.depth)
  return result
}
