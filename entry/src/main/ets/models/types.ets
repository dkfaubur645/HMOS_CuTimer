// 魔方类型枚举
export enum CubeType {
  TWO = '2x2',
  THREE = '3x3',
  FOUR = '4x4',
  FIVE = '5x5',
  PYRA = 'Pyraminx',
  MEGA = 'Megaminx',
  SKEWB = 'Skewb',
  SQ1 = 'Square-1'
}

// 惩罚类型
export enum Penalty {
  NONE = 'none',
  PLUS_TWO = '+2',
  DNF = 'DNF'
}

// 计时器状态
export enum TimerState {
  IDLE = 'idle',
  OBSERVING = 'observing', // WCA观察阶段
  READY = 'ready',
  RUNNING = 'running',
  STOPPED = 'stopped'
}

// 成绩记录
export interface SmartSolveDetails {
  deviceName: string
  initialFacelets: string
  moves: string[]
  timestamps: number[]
  timingEstimated?: boolean
  estimatedMoves?: boolean[]
}

export interface SmartSolveStep {
  index: number
  move: string
  elapsed: number | null
  interval: number | null
  estimated: boolean
}

export interface SolveRecord {
  id: string
  time: number        // 毫秒
  scramble: string
  cubeType: CubeType
  date: number        // 时间戳
  penalty: Penalty
  smartCube?: SmartSolveDetails
}
