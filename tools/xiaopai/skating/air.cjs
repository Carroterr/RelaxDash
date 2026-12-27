// 空中原画只画姿态。脚底原点随物理轨迹走，画稿中没有整个人的纵向位移。
const {sin, cos, clamp, mix} = require('../draw.cjs')

// 起跳的中段留长拍，转身和换脚在过侧面、交剪和收脚处加画。
// 时刻以动作起势为零，单位为毫秒。接招从就绪帧开始，后续收尾随时可被新招打断。
const jumpTimes = [0, 32, 64, 104, 146, 205, 275, 360, 450, 540, 612, 672, 724, 770]
const highTimes = [0, 32, 64, 104, 146, 200, 270, 350, 445, 550, 645, 725, 801, 866, 923, 970]
const turnTimes = [0, 16, 32, 48, 64, 78, 91, 104, 117, 130, 144, 158, 173, 189, 205, 220]
const turnAngles = [48, 42, 26, 0, -28, -59, -90, -122, -152, -182, -212, -241, -267, -290, -305, -312]
const cutTimes = [0, 20, 38, 53, 68, 82, 97, 112, 136, 160]
const kickTimes = [0, 16, 32, 48, 64, 81, 101, 120]
const dropTimes = [0, 20, 40, 60, 80, 104, 128, 148]
const saveTimes = [0, 20, 42, 64, 89, 118, 150]

const ease = (ms, a, b) => (1 - cos(180 * clamp((ms - a) / (b - a)))) / 2
const swing = (ms, a, b) => sin(180 * clamp((ms - a) / (b - a)))
const pair = (foot, front, back) => foot ? [back, front] : [front, back]

// 发梢比身体晚一帧回落。重音额外的甩发和轮迹只出现在起势部分。
function finish(p, ms, hit) {
  const pulse = hit ? 1 - ease(ms, 48, 160) : 0
  const flick = hit ? swing(ms + 20, 0, 168) : 0
  return {...p, airborne: true, pulse, roll: ms * 1.47,
    tail: p.tail - 13 * flick, sprout: p.sprout - 10 * flick, nod: (p.nod || 0) - 3 * flick}
}

// 三种特技在原有的就绪帧后继续滑翔。收尾画在同一段 300 毫秒画稿内，
// 实际播放跨度由剩余滞空决定。摆动幅度在首尾归零，落地时轮子已经摆正。
const followTimes = [34, 74, 118, 164, 210, 258, 300]

function follow(kind, ms, hit, foot, pose) {
  const open = swing(ms, 0, 300)
  const sway = sin(360 * ms / 300)
  const drift = ease(ms, 0, 300)
  const weight = hit ? 1 : 0
  const over = (a, b, arc = 0, recoil = 0) => mix(a, b, drift) + arc * open + recoil * sway
  const p = {...pose, bx: over(pose.bx, -7, -2), tail: over(pose.tail, -11 - 5 * weight, -8, 5),
    sprout: over(pose.sprout, -8 + 9 * weight, 10, -9), wind: over(pose.wind, 1.08, 0.1)}
  const wrist = (i, x, y, bow, lift, swing) => [
    over(pose.hands[i][0], x, bow), over(pose.hands[i][1], y, lift, swing)]
  const wink = hit && ms >= 74 && ms < 164

  if (kind === 'spin') {
    // 转正后继续打开双臂，空闲脚抬向身后。末帧接单脚弧滑。
    p.hip = over(pose.hip, -62, -4, -2)
    p.yaw = over(pose.yaw, -312, -10, -6)
    p.lean = over(pose.lean, 11 + 4 * weight, 5, -8)
    p.tilt = over(pose.tilt, -5 + 3 * weight, -3, -6)
    p.hands = [wrist(0, -71 - 5 * weight, -78 - 9 * weight, -12, -9, -12),
      wrist(1, 75, -84 + 6 * weight, 6, 5, 12)]
    p.feet = [[14 + 6 * open, 0, 0], [over(-35, -35, -15), over(16, 10 + 6 * weight, 9),
      over(0, 12, 32)]]
    p.expression = wink ? 'wink' : 'joy'
  } else if (kind === 'scissors') {
    // 前脚换成新支撑脚。反侧手从胸前兜过，后脚收回待蹬姿态。
    p.hip = over(pose.hip, -63, 5, -4)
    p.yaw = over(pose.yaw, 48, foot ? -8 : -6, -3)
    p.lean = over(pose.lean, 18 + 4 * weight, 9, -4)
    p.tilt = over(pose.tilt, 4 + 3 * weight, 7, -4)
    p.hands = foot
      ? [wrist(0, -72 - 5 * weight, -89 - 9 * weight, -8, -15, 4),
        wrist(1, 75, -60 + 6 * weight, 5, 13, -3)]
      : [wrist(0, 75, -60, 0, 27, -3), wrist(1, -72, -89 - 10 * weight, 0, -14, 4)]
    p.feet = pair(foot, [over(-40, -40 - 6 * weight, -7), over(7, 3, 12), over(0, 4, 23)],
      [26 + 7 * open, 0, 0])
    p.expression = wink ? 'wink' : ms < 164 ? 'joy' : 'smile'
  } else {
    // 踢腿收脚后反向摆臂卸力，鞋尖仍朝前。双脚靠拢接并轮压弹。
    p.hip = over(pose.hip, -62, 7, 2)
    p.yaw = over(pose.yaw, 48, -9, 5)
    p.lean = over(pose.lean, 10 + 4 * weight, 8, 5)
    p.tilt = over(pose.tilt, -5 + 3 * weight, -6, 6)
    p.hands = [wrist(0, -71 - 5 * weight, -83 - 9 * weight, -11, -16, -10),
      wrist(1, 75, -83 + 6 * weight, 10, -9, 14)]
    p.feet = [[over(-15, -14, -7), 0, 0], [15 + 7 * open, 0, 0]]
    p.expression = wink ? 'wink' : 'joy'
  }
  return p
}

function jump(ms, hit, kind, foot) {
  const high = kind === 'high'
  const end = high ? 1000 : 800
  const rise = swing(ms, 0, end)
  const stretch = ease(ms, -45, hit ? 104 : 185) * (1 - ease(ms, end - 245, end - 10))
  const gather = 1 - ease(ms, 0, 104)
  const hair = cos(180 * ms / end)
  const p = {
    bx: -3, hip: -61 + 9 * gather - 3 * stretch, yaw: 48 + 9 * rise,
    lean: 16 - 11 * stretch, tilt: 4 - 12 * stretch, tail: -6 + 14 * hair,
    sprout: 13 * hair, wind: 1.04, expression: stretch > 0.2 ? 'joy' : 'smile'
  }
  if (kind === 'cross') {
    // 支撑脚横切，另一脚从身后提起。两侧用不同的肩线，仍朝跑道右侧。
    const side = foot === 0 ? 1 : -1
    const cut = stretch * (hit ? 1 : 0.65)
    p.bx = -8 - 4 * cut
    p.hip += 6 * cut
    p.lean = 18 + 13 * cut + 4 * side
    p.tilt = 5 + 12 * cut * side
    p.yaw = 48 + (8 + 17 * side) * stretch
    p.hands = foot === 0 ? [[48, -59 + 10 * cut], [-61, -75 - 18 * cut]]
      : [[-70, -71 - 25 * cut], [78, -65 + 15 * cut]]
    p.feet = pair(foot, [21 + 9 * cut, rise * 9, -15 * cut], [-21 - 17 * cut, 25 * rise, 38 * cut])
    p.toe = pair(foot, 0.95 - 0.29 * cut, 0.96)
  } else if (high) {
    // 蓄速起跳先展开背部。踩拍时伸腿举手，拍外时脚跟往身后收。
    p.lean = 18 + 16 * gather - 24 * stretch
    p.tilt = 7 - 21 * stretch
    p.hip -= (hit ? 7 : 1) * stretch
    p.wind = 0.96
    p.hands = [[-65 - 28 * stretch, -68 - (hit ? 78 : 44) * stretch],
      [65 + 20 * stretch, -61 - (hit ? 94 : 56) * stretch]]
    p.feet = hit ? [[-20 - 5 * rise, 6 * rise, 9 * rise], [20, 2 * rise, 4 * rise]]
      : [[-20 - 29 * rise, 30 * rise, 61 * rise], [20 - 14 * rise, 14 * rise, 24 * rise]]
  } else {
    const span = 20 + (hit ? -4 : 20) * stretch
    p.hands = [[-68 - 18 * stretch, -72 - (hit ? 42 : 10) * stretch],
      [68 + 25 * stretch, -66 - (hit ? 57 : 20) * stretch]]
    p.feet = [[-span, (hit ? 6 : 17) * rise, 21 * rise], [span, 4 * rise, -7 * rise]]
  }
  return p
}

function spin(ms, hit, index) {
  // 手和鞋沿转轴投影，前后脚有高低差，侧面仍能读出收膝与张臂。
  const yaw = turnAngles[index]
  const s = sin(yaw), c = cos(yaw)
  const pull = ease(ms, -45, 64) * (1 - ease(ms, 150, 220))
  const settle = ease(ms, 170, 220)
  const span = (78 - (hit ? 41 : 0) * pull) * c - 12 * s
  const step = (26 - (hit ? 6 : 0) * pull) * c + 15 * s
  // 直跳和高跳都由举手开始收臂，过正面时才抱住膝盖。
  const gather = ease(ms, 0, 48)
  const handY = -94 + (hit ? 46 : 14) * pull
  const up = (hit ? 13 : 8) * pull
  return {
    bx: -2, hip: -63 + (hit ? 7 : 4) * pull, yaw, lean: 8 * s + 6 * settle,
    tilt: -5 * c + 7 * sin(yaw - 48), tail: 11 * c, sprout: -13 * s, wind: 0.72,
    expression: 'joy',
    hands: [[mix(-80, mix(-span, -72, settle), gather), mix(-103, mix(handY + 8 * s, -89, settle), gather)],
      [mix(83, mix(span, 78, settle), gather), mix(-109, mix(handY - 7 * s, -83, settle), gather)]],
    feet: [[mix(step, 14, settle), mix(7 + up - 7 * s, 0, settle), -28 * s * (1 - settle)],
      [mix(-step, -35, settle), mix(8 + up + 7 * s, 16, settle), 33 * s * (1 - settle)]]
  }
}

function scissors(ms, hit, foot) {
  const turn = ease(ms, 0, 160)
  const swap = turn + (hit ? 0.56 : 0) * turn * (1 - turn)
  const lift = sin(180 * swap)
  const side = foot ? -1 : 1
  const size = hit ? 13 : 19
  const span = cos(180 * swap)
  const left = [-69 - 7 * lift, -70 - 28 * swap - (hit ? 17 : 0)]
  const right = [79 - 14 * lift, -101 + 38 * swap + (hit ? 10 : 0)]
  // 保留交叉跳原有的领臂，展开肩膀时再换边。
  const release = ease(ms, 0, 82)
  const hands = foot ? [[left[0], right[1]], [right[0], left[1]]] : [left, right]
  const entry = foot ? [[-70, -91], [78, -52]] : [[48, -53], [-61, -90]]
  return {
    bx: -6, hip: -64 + 5 * lift, lean: 21 - (hit ? 16 : 4) * lift,
    yaw: 59 + side * (12 - 27 * swap) - 23 * lift,
    tilt: side * (9 - 17 * swap), tail: -9 + 10 * span, sprout: -12 * span,
    wind: 0.96, expression: 'joy',
    hands: entry.map((arm, i) => arm.map((v, j) => mix(v, hands[i][j], release))),
    feet: pair(foot,
      [-5 + (35 + size * lift) * span, 12 - 5 * swap + 21 * lift, -26 * lift],
      [-7 - (33 + size * lift) * span, 14 * (1 - swap) + 3 * lift, 37 * lift])
  }
}

function kick(ms, hit) {
  // 先屈膝，再由髋带脚尖踢出。重心向后让，收脚时两轮并齐。
  const extend = swing(ms, 0, 120)
  const coil = 1 - ease(ms, 0, 56)
  const lift = (hit ? 42 : 29) * extend
  return {
    bx: -3, hip: -62 - 4 * extend, yaw: 49 + 14 * extend,
    lean: 12 - (hit ? 27 : 20) * extend, tilt: 1 - 14 * extend,
    tail: -4 - 14 * swing(ms, 20, 145), sprout: -9 + 16 * extend,
    expression: 'joy', wind: 0.91,
    hands: [[-65 - 19 * extend, -77 - (hit ? 31 : 8) * extend],
      [71 + 7 * extend, -79 - 16 * coil - (hit ? 21 : 8) * extend]],
    feet: [[-15 - 18 * extend, 8 * coil, 19 * extend],
      [15 + (hit ? 52 : 43) * extend, 19 * coil + lift, -53 * extend]]
  }
}

function dive(ms, hit) {
  const press = ease(ms, 0, hit ? 80 : 128)
  const settle = ease(ms, 80, 160)
  const span = hit ? 16 + 8 * settle : 36 - 8 * settle
  return {
    bx: -8, hip: -52 - 15 * press + 13 * settle, yaw: 56 + 10 * settle,
    lean: 16 + 18 * settle, tilt: 6 + 10 * settle, tail: -12 - 8 * press,
    sprout: -8 - 11 * press, expression: 'calm', wind: 1.03,
    hands: [[-74 + (hit ? 25 : 3) * press, -105 + 40 * press],
      [75 - (hit ? 23 : 2) * press, -94 + 41 * press]],
    feet: [[-span, 16 * (1 - press) + (hit ? 0 : 7), 0], [span, 16 * (1 - press), 0]]
  }
}

function save(ms, hit) {
  const open = swing(ms + 32, 0, 182)
  const reach = hit ? open : ease(ms, 26, 103)
  return {
    bx: -3, hip: -58 - 6 * open, yaw: 42, lean: 14 - 12 * open,
    tilt: 4 - 10 * open, tail: -7 + 13 * open, sprout: 6 * open, wind: 1.04,
    expression: ms < 42 ? 'calm' : 'smile',
    hands: [[-60 - 30 * open, -82 - 20 * open], [50 + 38 * reach, -58 - 35 * reach]],
    feet: [[-21 - 10 * open, 0, 0], [21 + 10 * open, 0, 0]]
  }
}

// 失败时轮子在空中就错位。尾帧分别衔接反鞋、绊脚、后仰和横摆四种地面失衡。
function missTurn(ms, hit) {
  // 肩膀先卡在侧面，留出看得见惊讶表情的时间，再被惯性带到背面。
  const turn = 0.65 * ease(ms, 3, hit ? 106 : 144) + 0.35 * ease(ms, 131, 220)
  const sway = sin(ms * 2.1)
  const drop = ease(ms, 65, 217)
  return {
    bx: -4, hip: -58 + 4 * drop, yaw: 43 - 153 * turn, lean: -7 - 10 * drop,
    tilt: -8 - 10 * drop + 4 * sway, tail: -12 * sway, sprout: -17 * turn, wind: 0.76,
    expression: ms < 157 ? 'oops' : 'calm',
    hands: [[-56 - 19 * turn, -91 + 19 * sway], [60 + 15 * turn, -77 - 22 * sway]],
    feet: [[-24 - 14 * turn, 9 * (1 - drop), -21 + 8 * sway],
      [25, 20 + 6 * sway, 29 + 8 * turn]],
    toe: [-0.76, 0.94]
  }
}

function missCut(ms, hit) {
  const jam = ease(ms, -24, hit ? 69 : 119)
  const recoil = swing(ms, 65, 212)
  const span = 25 - 13 * jam + 2 * recoil
  return {
    bx: -9, hip: -57 + 8 * jam, yaw: 69, lean: 25 + 18 * jam - (hit ? 13 : 3) * recoil,
    tilt: 8 + 15 * jam - 8 * recoil, tail: -8 - 13 * jam, sprout: -19 + 13 * recoil,
    wind: 1.02, expression: ms < 135 ? 'oops' : 'calm',
    hands: [[-64 - 8 * jam, -83 - (hit ? 24 : 8) * recoil], [75, -82 + 34 * jam]],
    feet: [[span, 14 * (1 - jam), -7], [-span, 10 + 6 * recoil, 27 + 18 * jam]],
    toe: [0.98, 0.73]
  }
}

function missKick(ms, hit) {
  const kick = ease(ms, -30, hit ? 56 : 85)
  const tip = ease(ms, 35, 144)
  const brace = swing(ms, 7, 168)
  return {
    bx: -6, hip: -61 + 5 * tip, yaw: 54, lean: -8 - (hit ? 9 : 19) * kick,
    tilt: -9 - 13 * tip, tail: 11 * kick, sprout: 16 * tip, wind: 0.86,
    expression: ms < 115 ? 'oops' : 'calm',
    hands: [[-75, -85 + (hit ? 41 : 8) * brace], [73, -91 + (hit ? 3 : -17) * brace]],
    feet: [[-21, 8 * (1 - tip), -16], [31 + 24 * kick, 15 + 22 * kick - 9 * tip, -39]]
  }
}

function missDive(ms, hit) {
  const slide = ease(ms, -25, hit ? 65 : 118)
  const sway = sin(310 * ms / 160)
  const span = 31 + 18 * slide
  return {
    bx: -4 + 7 * sway, hip: -54 + (hit ? 14 : 7) * slide, yaw: 26 + 14 * sway,
    lean: 22 + 17 * sway, tilt: 11 + 21 * sway, tail: -13 - 10 * sway, sprout: 16 * sway,
    expression: ms < 105 ? 'oops' : 'calm', wind: 1.02,
    hands: [[-68, -49 - 14 * sway], [85, -79 + 36 * sway]],
    feet: [[-span, 8 * (1 - slide), 20 * sway], [span, 12 - 8 * slide, -24 + 14 * sway]],
    toe: [0.96, 0.67]
  }
}

module.exports = function air(add) {
  for (const hit of [false, true]) {
    const clip = (id, times, paint) => add(`a.${id}.${hit ? 'hit' : 'free'}`, times,
      (ms, index) => finish(paint(ms, hit, index), ms, hit))
    const trick = (kind, times, paint, foot) => {
      const id = foot == null ? kind : `${kind}.${foot}`
      const ready = times.at(-1)
      const start = paint(ready, hit, times.length - 1)
      clip(id, times.concat(followTimes.map(t => ready + t)), (ms, hit, i) => ms <= ready
        ? paint(ms, hit, i) : follow(kind, ms - ready, hit, foot, start))
    }
    clip('straight', jumpTimes, ms => jump(ms, hit, 'straight'))
    clip('high', highTimes, ms => jump(ms, hit, 'high'))
    for (const foot of [0, 1]) {
      clip(`cross.${foot}`, jumpTimes, ms => jump(ms, hit, 'cross', foot))
      trick('scissors', cutTimes, ms => scissors(ms, hit, foot), foot)
    }
    trick('spin', turnTimes, spin)
    trick('kick', kickTimes, kick)
    clip('dive', dropTimes, dive)
    clip('save', saveTimes, save)
    clip('fail.spin', [0, 24, 46, 66, 90, 115, 144, 179, 214, 252, 289], missTurn)
    clip('fail.scissors', [0, 20, 40, 62, 88, 110, 136, 162, 188, 216], missCut)
    clip('fail.kick', [0, 18, 36, 54, 68, 90, 110, 134, 157], missKick)
    clip('fail.dive', [0, 18, 36, 54, 68, 87, 105, 125, 144], missDive)
  }
}
