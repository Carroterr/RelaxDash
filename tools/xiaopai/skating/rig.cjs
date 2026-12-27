// 轮滑画稿与 Godot 二维骨架共用的关节点。坐标以画稿单位表示，纵向向下为正。
const {sin, cos, clamp, mix} = require('../draw.cjs')

const RADIUS = 8.3
const ARM = [21, 19], LEG = [24, 23]
const SPINE = 44, SHOULDERS = 31

function local([x, y], angle, dx, dy) {
  return [x + dx * cos(angle) - dy * sin(angle), y + dx * sin(angle) + dy * cos(angle)]
}

// 轮鞋的位置是硬目标，用两圆交点解膝。透视缩短和夸张伸展会改变腿的投影骨长。
// 屈曲引导方向与目标同向时，让弯曲量先过零，避免换脚时膝盖突然翻到另一边。
function twoLink([x, y], [tx, ty], rest, [px, py], fold) {
  const dx = tx - x, dy = ty - y, d = Math.hypot(dx, dy)
  if (d < 1e-6) return {joint: [x, y], lengths: [0, 0]}
  const nx = -dy / d, ny = dx / d
  const projection = nx * px + ny * py
  const pole = projection / Math.hypot(projection, 0.38)
  const total = rest[0] + rest[1]
  // 收紧时限制最大的折叠角。伸长时用平滑过渡留一点自然屈曲。
  const folded = Math.min(total, d * fold)
  const stretched = 1.008 * d
  const span = (folded + stretched + Math.hypot(folded - stretched, Math.min(4, d * 0.2))) / 2
  const reach = Math.sqrt(mix(d * d, span * span, pole * pole))
  const upper = rest[0] * reach / total, lower = reach - upper
  const along = (upper * upper - lower * lower + d * d) / (2 * d)
  const height = Math.sign(pole) * Math.sqrt(Math.max(0, upper * upper - along * along))
  const joint = [x + dx * along / d + nx * height, y + dy * along / d + ny * height]
  return {joint, lengths: [upper, lower]}
}

function shortArm(p, chest, front, target, i) {
  // 输入是摆臂意图。把原稿手位换成摆角，目标经过肩膀时仍沿弧线下摆。
  const side = i ? 1 : -1
  const shoulder = local(chest, p.lean * 0.13, side * (3 + 20 * front), -2 - 7 * sin(p.lean) ** 2)
  const dx = target[0] - shoulder[0], dy = target[1] - shoulder[1]
  const aim = (dx + side * (7 * front + 31 * Math.min(0, front))) / 74
  const facing = front > 0 ? clamp(front / 0.67) : -front
  const swing = Math.tanh(aim) * (0.86 + 0.14 * clamp(Math.abs(aim))) * (0.11 + 0.89 * facing)
  // 手掌举至耳机时允许上臂继续转动，仍用同一对短臂骨长求解。
  const limit = p.armLimit?.[i] ?? 104
  const angle = Math.max(-limit, Math.min(limit, swing * (108 - 0.81 * dy)))
  // 展臂时自然伸直，过中线时弯肘。前倾时手掌至多落到裤腰，留出膝盖的轮廓。
  const open = clamp(Math.abs(swing) / 0.84)
  const waist = (p.hip - shoulder[1] - 1) / Math.max(0.1, cos(angle))
  const reach = Math.min(25 + 14.25 * open ** 2, Math.max(22, waist))
  const wrist = local(shoulder, -angle, 0, reach)
  const [upper, lower] = ARM
  const along = (upper * upper - lower * lower + reach * reach) / (2 * reach)
  // 把左右臂的弯曲方向固定在身体两侧。指定引导杆时，只取它在腕线法向的投影。
  const pole = p.elbowDirs?.[i]
  const bend = pole ? Math.sign(pole[0] * cos(angle) - pole[1] * sin(angle)) || side : side
  const elbow = local(shoulder, -angle, bend * Math.sqrt(upper * upper - along * along), along)
  return {shoulder, elbow, wrist, lengths: [upper, lower]}
}

function skate([x, lift, angle], toe) {
  // 鞋的倾角只改变前后轮高差。较低轮的底点贴住画稿给定的目标高度。
  const rear = -11 * toe, front = 12 * toe
  const boot = [x, -lift - RADIUS + cos(angle) - Math.max(rear * sin(angle), front * sin(angle))]
  const ankle = local(boot, angle, 0, -16)
  const wheels = [local(boot, angle, rear, -1), local(boot, angle, front, -1)]
  const bottom = wheels[0][1] >= wheels[1][1] ? wheels[0] : wheels[1]
  return {ankle, boot, wheels, contact: [bottom[0], bottom[1] + RADIUS], angle}
}

function support(p, root, chest, legs) {
  // 只用于画出承重腿的姿态。单脚滑行时由支撑脚承重，双脚时按重心投影分配。
  if (p.airborne) return [0, 0]
  const [a, b] = legs.map(leg => leg.contact[1] > -1e-5)
  if (!a || !b) return [Number(a), Number(b)]
  const balance = mix(root[0], chest[0], 0.42)
  const [x, y] = legs.map(leg => leg.boot[0])
  const u = clamp(0.5 + (balance - (x + y) / 2) * (y - x) / ((y - x) ** 2 + 64))
  return [1 - u, u]
}

function solve(input = {}) {
  const p = {bx: -6, hip: -60, yaw: 48, lean: 20, tilt: 6, nod: 0, tail: -11, sprout: -7,
    expression: 'smile', wind: 1.08, roll: 0, pulse: 0,
    hands: [[-68, -81], [78, -69]], feet: [[-27, 0, 0], [17, 0, 0]], ...input}
  const side = sin(p.yaw), front = cos(p.yaw)
  p.dir = side < 0 ? -1 : 1
  p.near ??= p.dir < 0 ? 1 : 0
  p.back = front < 0
  const toe = p.dir * (0.66 + 0.34 * Math.abs(side))
  p.toe ??= [toe, toe]
  const root = [p.bx, p.hip]
  const chest = local(root, p.lean, 0, -SHOULDERS)
  const neck = local(chest, p.lean, 0, SHOULDERS - SPINE)
  neck[0] = p.hx ?? neck[0] + 2
  neck[1] += p.nod
  const arms = p.hands.map((target, i) => shortArm(p, chest, front, target, i))
  p.hands = arms.map(arm => arm.wrist)
  const shoes = p.feet.map((foot, i) => skate(foot, p.toe[i]))
  const loads = support(p, root, chest, shoes)
  const legs = shoes.map((shoe, i) => {
    const load = loads[i]
    const spread = Math.max(-1, Math.min(1, (shoe.ankle[0] - root[0]) / 27))
    const hip = local(root, p.lean * 0.1, spread * (10 + 2 * load), -1)
    const facing = input.toe ? p.toe[i] : side
    const guide = p.kneeDirs?.[i] ?? [facing, -0.15]
    const {joint: knee, lengths} = twoLink(hip, shoe.ankle, LEG, guide, 1.55 + load * 0.15)
    return {hip, knee, lengths, load, ...shoe}
  })
  return {pose: p, root, chest, neck, arms, legs}
}

module.exports = {solve, RADIUS, SPINE}
