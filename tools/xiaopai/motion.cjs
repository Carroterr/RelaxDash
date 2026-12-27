// 所有姿态共用脚底基准。地面循环不含角色向右的位移，大跳高度由游戏物理控制。
const { at, character, path, line, sin, cos, clamp, mix, hair, yellow,
  shoulder, scooterGrips, pogoGrips } = require('./draw.cjs')

const ease = t => (1 - cos(clamp(t) * 180)) / 2
const arc = t => 4 * clamp(t) * (1 - clamp(t))
const phase = (t, offset) => (1 + t + offset) % 1
const base = () => ({
  hx: 4, bx: 0, hip: -50, hipSwing: 0, yaw: 49, tilt: -2, lean: 0, nod: 0, tail: -5,
  sprout: 0, bend: 3, dir: 1, near: 0, gearSize: 1, device: 0, base: 0, roll: 0,
  wind: 1, expression: 'smile', feet: [[-20, 0, 0], [19, 0, 0]], hands: [[-40, -55], [40, -55]]
})

// 从各自肩点摆动，经过身前时略微屈肘。两臂的摆动幅度不受跨步长度影响。
function swingHand(p, i, angle, reach) {
  const [x, y] = shoulder(p, i)
  return [x + reach * sin(angle), y + reach * cos(angle)]
}

function skip(t) {
  const p = base(), step = (2 * t) % 1
  const flight = arc((step - 0.36) / 0.64), squash = arc(step / 0.36)
  p.hipSwing = 1
  p.hip += 6 * squash - 22 * flight - 4
  p.hx += 6 * sin(t * 360)
  p.nod = 3 * sin(step * 360 - 28)
  p.tilt = -3 - 6 * flight + 2 * squash
  p.lean = 5 - 14 * flight
  p.tail = -8 + 16 * sin(step * 360 - 83)
  p.sprout = 12 * sin(step * 360 + 20)
  p.expression = t > 0.21 && t < 0.45 ? 'joy' : t > 0.70 && t < 0.81 ? 'wink' : 'smile'
  for (let i = 0; i < 2; i++) {
    const f = phase(t, (1 - i) / 2), u = (f - 0.18) / 0.82
    // 支撑脚匀速退到身后。离地后先折膝收腿，再把脚尖向前送出。
    if (f < 0.18) p.feet[i] = [40 - f * 450, 0, 0]
    else {
      const swing = sin(180 * u)
      // 腾空时前腿向上踢，另一脚向后下方伸展，留出腿间的空隙。
      const kick = sin(360 * u)
      p.feet[i] = [-41 * cos(180 * u) - 20 * kick,
        -14 * swing - 46 * flight + (10 * flight - 4) * kick,
        54 * kick + 12 * swing]
    }
    const arm = cos(360 * (f + 1 / 6))
    p.hands[i] = swingHand(p, i, -arm * (64 + 12 * flight), 34 + 5 * arm ** 2)
  }
  return p
}

function scooter(t) {
  const p = base(), dip = sin(360 * t)
  Object.assign(p, { device: 1, hip: -73 + 3 * dip, bx: -6, hx: -3 + 3 * dip,
    nod: 1.6 * sin(720 * t), tilt: -1 + 3 * dip, lean: 4 + 3 * dip, yaw: 54,
    feet: [[-29, -26, 0], [16, -26, 0]], hands: scooterGrips,
    expression: t > 0.66 && t < 0.74 ? 'blink' : t > 0.1 && t < 0.36 ? 'smile' : 'calm', wind: 1.17,
    roll: 360 * 7 * t, sprout: -12 + 9 * sin(720 * t), tail: -14 + 8 * sin(720 * t - 45) })
  return p
}

function skating(t) {
  const p = base(), glide = sin(360 * t), stride = sin(360 * t * 2)
  Object.assign(p, { device: 2, skate: true, hipSwing: 1, bx: -7 + glide * 4, hx: 12 + 7 * glide,
    lean: 22 + 7 * glide, tilt: 6 + 3 * glide, yaw: 49 + 8 * glide,
    hip: -59 + 4 * stride, nod: 2 * stride, bend: 9, wind: 1.23,
    roll: 360 * 11 * t, sprout: -12 + 6 * stride, tail: -12 + 9 * stride })
  for (let i = 0; i < 2; i++) {
    const f = phase(t, i / 2), push = arc((f - 0.53) / 0.47)
    p.feet[i] = [-7 + 41 * sin(360 * f + 18) - 15 * push, -8 - 30 * push, 56 * push]
    const stretch = sin(360 * f + 12)
    p.hands[i] = swingHand(p, i, -stretch * (75 + 11 * stretch), 33 + 7 * stretch ** 2)
  }
  return p
}

function pogo(t) {
  const p = base()
  const compress = arc(t / 0.31), air = arc((t - 0.31) / 0.69)
  p.spring = 38 - 22 * compress + 5 * air
  p.base = -33 * air
  const step = p.base - p.spring
  Object.assign(p, {device: 3, hip: step - 54 + 9 * compress + 4 * air,
    hx: 1 + 4 * sin(360 * t), yaw: 34 + 9 * sin(360 * t),
    tilt: 4 * compress - 6 * air, nod: 4 * sin(360 * t - 30),
    tail: 19 * sin(360 * t - 86), sprout: 15 * sin(360 * t),
    feet: [[-21, step - 8, 0], [21, step - 8, 0]], hands: pogoGrips.map(([x, y]) => [x, y + step]),
    expression: air > 0.45 ? 'joy' : 'smile', bend: 3 + compress * 5 })
  return p
}

const cycles = [skip, scooter, skating, pogo]
function idle() {
  return {...base(), wind: 0.17, tilt: -3, tail: 5, yaw: 28, expression: 'smile'}
}

function sparkle(x, y, scale, color) {
  return at(x, y, 12, path('M-12 1 Q-2 -2 -1 -15 Q2 -3 11 -1 Q2 3 1 14 Q-1 3 -12 1 Z', color, 2.6), scale, scale)
}

function flight(t) {
  const p = base(), lift = sin(180 * t)
  const turn = t - 0.48 * sin(360 * t) / (2 * Math.PI)
  p.yaw -= turn * 360
  const s = sin(p.yaw), c = cos(p.yaw)
  p.dir = s < 0 ? -1 : 1
  p.near = s < 0 ? 1 : 0
  p.back = c < 0
  p.hx = 4 * s
  p.hip -= 4 * lift
  p.tilt = -6 * c + 6 * sin(360 * t)
  p.tail = 15 * cos(180 * t)
  p.wind = 0.62 + 0.21 * lift
  p.sprout = 16 * sin(360 * t - 38)
  p.expression = 'joy'
  const spread = 52 * c - 4 * s
  p.hands = [[-spread, p.hip - 11 - 7 * lift + 4 * s], [spread, p.hip - 12 - 7 * lift - 3 * s]]
  const stride = 30 * c + 21 * s
  p.feet = [[-stride, -16 - (13 + 12 * s) * lift, 38 * s + 8 * c],
    [stride, -11 - (15 - 10 * s) * lift, -32 * s - 4 * c]]
  if (t > 0.05 && t < 0.92) {
    p.fx = sparkle(-96 + 6 * s, -83 - lift * 38, arc((t - 0.05) / 0.87), yellow)
      + sparkle(99 - 8 * s, -153 - lift * 26, 0.83 * arc((t - 0.05) / 0.87), hair)
      + line(`M-64 -25 Q-19 -11 51 -27 Q78 -34 73 -46`, 3.1 * lift)
  }
  return p
}

function blendPose(a, b, t) {
  const p = {...a}
  for (const key of ['bx','hx','hip','hipSwing','yaw','tilt','lean','nod','tail','sprout','wind','bend']) {
    p[key] = mix(a[key], b[key], t)
  }
  for (const key of ['hands', 'feet']) {
    // 起身的第一小段仍握稳车把或跳跳杆，等道具开始收起再松开。
    const hold = key === 'hands' && (a.device === 1 || a.device === 3)
    const progress = hold ? clamp((t - 0.05) / 0.95) : t
    p[key] = a[key].map((v, i) => v.map((n, j) => mix(n, b[key][i][j], progress)))
  }
  p.expression = t > 0.4 ? b.expression : a.expression
  p.gearSize = 1 - ease((t - 0.05) / 0.71)
  p.skate = a.skate && t < 0.49
  if (t > 0.56) p.device = 0
  return p
}

function contact(mode, squash) {
  const p = cycles[mode](0)
  p.hip += 8 * squash
  p.nod += 4 * squash
  p.hx += 5 * squash
  p.tilt += 5 * squash
  p.tail -= 14 * squash
  p.bend += 4 * squash
  if (squash > 0.5) p.expression = 'blink'
  return p
}

// 换装的两半使用同一腾空姿态。每种走法只须绘制一次离开和进入动作。
function change(mode, t) {
  const anticipate = arc(t / 0.31)
  const u = clamp((t - 0.31) / 0.69)
  const p = blendPose(contact(mode, anticipate), flight(0), ease(u))
  const rise = (1 - (1 - u) ** 2) * 49
  const streak = 9 * sin(180 * u)
  const pop = streak > 0.1 ? line(`M-54 -21 l${-streak} -5 M53 -17 l${streak} -7`, 3.6)
    + sparkle(-33, -13, streak / 11, yellow) : ''
  return at(0, -rise, 0, character(p)) + pop
}

function frames() {
  const out = []
  for (let m = 0; m < 4; m++) {
    for (let i = 0; i < 24; i++) out.push(character(cycles[m](i / 24)))
    for (let i = 0; i < 8; i++) out.push(change(m, i / 8))
    for (let i = 8; i > 0; i--) out.push(change(m, i / 8))
    for (const squash of [0.45, 1, 0.48, -0.1]) out.push(character(contact(m, squash)))
    for (const u of [0, 0.34, 0.65, 0.92]) out.push(character(blendPose(contact(m, 0), flight(0), u)))
  }
  for (let i = 0; i < 24; i++) out.push(character(flight(i / 23)))
  out.push(character(idle()))
  return out
}

module.exports = { frames, skip, swingHand }
