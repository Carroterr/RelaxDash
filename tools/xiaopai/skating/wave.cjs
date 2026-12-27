// 提前按下时沿用当前特技的时序和转身角度，在同一关键帧调整手部目标。
// 俯冲和救稳同时收脚，其他动作保持原脚位。
const { cos, sin, line, at, yellow, hair, clamp, mix } = require('../draw.cjs')
const { solve } = require('./rig.cjs')

function wave(p, gather, strong) {
  const force = strong ? 1 : 0.55
  const front = cos(p.yaw ?? 48)
  const hands = p.hands.map(([x, y], i) => {
    const side = Math.sign(x) || (i ? 1 : -1)
    const span = Math.max(0.27, Math.abs(front))
    const reach = clamp(Math.abs(x) / 34) * span
    if (gather) return [mix(x, side * 39, force), mix(y, p.hip + 1, force)]
    // 转至侧面时前臂缩短，避免伸手横过整张脸。
    const shoulder = (p.bx ?? 0) + 31 * sin(p.lean ?? 0) + (i ? 1 : -1) * (5 + 10 * front)
    const sy = p.hip - 31 * cos(p.lean ?? 0)
    const dx = x + side * (9 + 15 * reach) * force - shoulder
    const dy = y + (i ? 22 : -31) * force * (0.46 + 0.54 * reach) - sy
    const factor = Math.min(1, 87 / Math.hypot(dx, dy))
    return [shoulder + dx * factor, sy + dy * factor]
  })
  const feet = gather ? p.feet.map(([x, lift, angle]) => [x * (1 - force * 0.44), lift, angle]) : p.feet
  const pose = {...p, feet, hands, fx: p.fx || ''}
  if (strong) {
    // 只让笔触跟随实际手腕。保留原始手部目标，供画稿与运行时各自求解。
    const [x, y] = solve(pose).arms[0].wrist
    pose.fx += at(x, y, 0, line('M14 4 Q19 6 22 13', 4.4, hair)
      + line('M15 -2 L21 1', 3.6, yellow), x < 0 ? -1 : 1, 1)
  }
  return pose
}

module.exports = { wave }
