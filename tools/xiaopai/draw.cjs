// 小拍的整幅画稿以脚下为原点，单独绘制的头部以颈部为原点。
const ink = '#292225', hair = '#ff709a', shorts = '#393036', blush = '#ff90ae'
const capColor = '#f0efec', visor = '#d9d9de', rose = '#df4776'
const jersey = '#8af2be', yellow = '#ffdc70', cream = '#fff3df'
const orange = hair // 保留道具与重音画笔的接口。
const headScale = 0.96, torsoHeight = 44
const rad = Math.PI / 180
const sin = a => Math.sin(a * rad)
const cos = a => Math.cos(a * rad)
const clamp = t => Math.max(0, Math.min(1, t))
const mix = (a, b, t) => a + (b - a) * t
const svg = (body, width, height, view) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="${view}" stroke-linecap="round" stroke-linejoin="round">${body}</svg>`
const group = (transform, body) => `<g transform="${transform}">${body}</g>`
const at = (x, y, a, body, sx = 1, sy = 1) =>
  group(`translate(${x} ${y}) rotate(${a}) scale(${sx} ${sy})`, body)
const path = (d, fill = 'none', w = 0, color = ink, gaps = '') =>
  `<path d="${d}" fill="${fill}" stroke="${w ? color : 'none'}" stroke-width="${w}" ${gaps ? 'stroke-dasharray="' + gaps + '"' : ''}/>`
const line = (d, w = 6, color = ink, gaps = '') => path(d, 'none', w, color, gaps)
const oval = (x, y, rx, ry, fill, w = 0) =>
  `<ellipse cx="${x}" cy="${y}" rx="${rx}" ry="${ry}" fill="${fill}" stroke="${w ? ink : 'none'}" stroke-width="${w}"/>`

// 左边的长刘海和右边两小撮分开勾线。偏分跟着脸转，不随朝向翻面。
function face(s, c, mood) {
  if (c <= -0.21) return ''
  const u = Math.abs(s)
  const mid = 35 * s, half = 37 - 18 * u * u
  const l = mid - half, r = mid + half
  const jaw = `M${l} -43 C${l - 2} -25 ${l - 4} -12 ${l + 11} -5
    Q${mid} 5 ${r - 12} -4 Q${r + 5} -10 ${r} -28 L${r - 1} -43`
  let art = path(jaw + ` L${r - 3} -61 L${l + 3} -62Z`, cream)
    + line(jaw, 4.9, ink, '22 3 59 2 78')

  const part = mid + half * 0.59, left = l - (19 - 5 * u) * clamp(1 + s)
  const fringe = `M${left + 7} -54 Q${left - 2} -42 ${left} ${-30 - 12 * Math.max(0, -s)}
    Q${l - 2} -35 ${mid - half * 0.32} -61 L${mid - half * 0.48} -49
    Q${mid - 6} -48 ${mid + half * 0.21} -64 L${mid - 1} -48
    Q${part - 1} -50 ${part} -68 Q${part + 1} -59 ${r + 2} -40`
  art += path(fringe + ` L${r - 2} -62 Q${mid} -84 ${left + 7} -62Z`, hair)
    + line(fringe, 4.4, ink, '82 2 160')
  const lock = (x, d) => {
    const width = clamp((0.79 + d * s) / 0.7)
    const outline = 'M-15 -33 Q-19 -11 -11 1 L-10 -3 Q-5 6 5 6 Q0 2 1 -4'
    return width < 0.18 ? '' : at(x, 0, 0,
      path(outline + ' L3 -31Z', hair) + line(outline, 4.5), d * width, 1)
  }
  art = lock(l, 1) + lock(r, -1) + art
  // 眼睛的高度固定。转到侧面时远眼藏进刘海，另一只留在脸颊上方。
  for (const k of [-1, 1]) {
    const near = k * s <= 0
    const w = near ? 1 : clamp((c - 0.24) / 0.32)
    if (w < 0.4) continue
    const x = 42 * s + k * 16.5 * Math.max(0.1, c)
    const y = -33 + 0.6 * k * s
    let eye = path('M-3.8 -3 Q-4 -9 -0.4 -9 Q4 -9 3.8 -3 L3.6 4 Q3.5 9 0 9 Q-4.1 9 -3.8 2Z', ink)
    if (mood === 'blink') eye = line('M-5 0 Q0 3 5 -1', 3.7)
    if (mood === 'joy' || (mood === 'wink' && k < 0 && c > 0.32))
      eye = line('M-5 1 Q-1 -6 5 1', 4)
    const cheek = Math.max(l + 8, Math.min(r - 9, x + 11 * k))
    const tint = near ? 1 : clamp((c - 0.40) / 0.34)
    if (tint > 0.1) art += oval(cheek, y + 14, 6.5 * tint, 3.8, blush)
    art += at(x, y, -1, eye, w, 1)
  }
  const x = s * (39 + 9 * u ** 10)
  if (mood === 'oops') return art + oval(x, -15.5, 2.8, 3.8, ink)
  const mouth = mood === 'calm' || c < 0.18 ? 'M-3 0 L2.4 0'
    : mood === 'joy' ? 'M-5 -1 Q0 5 5 -1' : 'M-4 -0.5 Q0 3.2 4 -0.5'
  return art + at(x, -15.5, 0, line(mouth, 3.2))
}

function bob(s, c, p) {
  const turn = clamp((c + 0.12) / 0.62)
  const side = d => {
    const wind = Math.max(0, d * s)
    const tip = -72 - (3 + 8 * clamp(p.wind / 1.3)) * wind
    const y = -19 + wind * Math.max(-10, Math.min(9, p.tail * 0.4))
    const curl = `M-53 -49 Q-56 ${y + 7} ${tip} ${y}
      Q${tip + 2} -3 ${tip + 20} -3 L${tip + 14} 2
      Q${tip + 25} 9 ${tip + 36} 1 L${tip + 36} 6
      Q${tip + 45} 4 ${tip + 48} -2 Q-25 8 -13 ${4 - 12 * turn}`
    return at(0, 0, 0, path(curl + ' L-13 -58 Z', hair)
      + line(curl, 5, ink, '41 2 76 3 54')
      + line(`M${tip + 18} ${y + 2} l10 -9 M${tip + 24} ${y + 8} l12 -9`, 5.4, rose), d, 1)
  }
  const hairline = `M-54 -32 C-55 -73 -39 -97 -2 -97
    Q54 -100 54 -46 Q57 -7 29 -4 Q0 ${21 - 40 * turn} -28 -4 Q-56 -6 -54 -32Z`
  return path(hairline, hair, 5.3) + side(1) + side(-1)
}

// 黑头梁在发顶露出一段，背向镜头的耳罩只露黄色的边。
function phones(s, c) {
  let back = '', band = '', front = ''
  for (const k of [-1, 1]) {
    const depth = -k * s, amount = clamp((depth + 0.95) / 0.25)
    if (!amount) continue
    const near = clamp((depth - 0.10) / 0.56)
    const center = k * mix(56 * c, 57 * Math.sign(c), clamp(-depth * 2) * amount) - 4 * s
    const width = 0.60 + 0.40 * near
    const note = path('M-1 4 L-1 -13 Q3 -14 11 -7 L11 -3 Q7 -4 5 -6 L5 5 Q5 13 -4 13 C-15 13 -14 -1 -1 1Z', ink)
    const rim = 'M-20 -1 C-20 -14 -9 -23 2 -22 Q20 -20 20 0 C20 14 12 22 -1 22 C-12 22 -21 14 -20 -1Z'
    const pad = path(rim, yellow) + line(rim, 5.6, ink, '73 2 110')
      + (near > 0.22 ? at(0, 0, 0, note, 0.38 + 0.62 * near, 1) : '')
    const shell = at(center, -34, -2, pad, width * amount, 0.89 + 0.11 * near)
    if (depth <= 0.07) back += shell
    else front += shell
    if (depth > -0.35) {
      const beam = `M${center} -37 Q${center + 4 * s} -86 ${13 * s} -95`
      band += line(beam, (7 + 4.4 * near) * clamp((depth + 0.35) / 0.40))
    }
  }
  return {back, band, front}
}

// 帽冠两端沿头围移动，转到背面时折边缩进帽冠下面。
function beret(s, c) {
  const lean = Math.max(-1, Math.min(1, c + 0.85 * s))
  const knuckles = [[-62,-52],[-83,-53],[-83,-78],[-62,-88],[-48,-96],[-47,-117],[-20,-118],
    [-4,-119],[3,-115],[12,-111],[20,-108],[26,-103],[27,-97]]
  const points = knuckles.map(([x,y],i) => {
    const [rx,ry] = knuckles[knuckles.length - 1 - i]
    return [mix(-rx,x,0.5 + lean/2),mix(ry,y,0.5 + lean/2)]
  })
  const [l, ...curve] = points, r = curve[curve.length-1]
  const back = clamp((0.15 - c) / 0.7)
  const ly = -91 + 15 * lean + back * 22, ry = -91 - 9 * lean + back * 22
  const low = `C${23 - 22 * lean} ${ry} ${-23 - 22 * lean} ${ly} ${l}`
  const shell = `M${l} C${curve.join(' ')} ${low}Z`
  const fold = `M${l} C${-28 - 22 * lean} ${ly - 13} ${23 - 22 * lean} ${ry - 12} ${r} ${low}Z`
  return path(shell, capColor) + line(shell, 4.7, ink, '38 2 98 2 132')
    + path(fold, visor, 3.8, ink, '69 4 112')
}

// 粉芽的原点是帽顶发根。整人画稿和单独的骨骼部件共用同一个形状。
function sproutArt() {
  const d = 'M-4 1 Q-10 -13 -37 -15 C-34 -29 -7 -34 0 -9 Q8 -24 19 -18 Q25 -15 25 -10 Q11 -11 4 1'
  return path(d + 'Z', hair) + line(d, 4.7, ink, '63 2 94')
}

function sproutPose({yaw = 0, sprout = 0} = {}) {
  const s = sin(yaw), c = cos(yaw)
  return {x: 2 * s - 1.5 * c, y: -112.7, angle: Math.max(-6, Math.min(6, 0.52 * sprout)),
    width: 1 - 0.23 * s * s}
}

function headArt(input = {}) {
  const p = {yaw: 0, wind: 0, tail: 0, sprout: 0, ...input}
  const s = sin(p.yaw), c = cos(p.yaw)
  const {band, back, front} = phones(s, c)
  const glint = c < -0.28 ? '' : at(29 * s, -80 + 6 * (1 - c), 0,
    path('M-24 9 Q-18 0 -2 -8 Q2 -8 1 -3 L-20 12 Q-24 13 -24 9Z M1 3 L11 -3 Q18 -3 14 2 L4 8 Q-1 8 1 3Z', '#fffdfb'))
  const {x, y, angle, width} = sproutPose(p)
  const tip = p.noSprout ? '' : at(x, y, angle, sproutArt(), width, 1)
  return back + bob(s, c, p) + face(s, c, p.expression) + glint + band + front + beret(s, c) + tip
}

function head(p) {
  return (p.neckline ?? collar(p)) + at(p.hx, p.hip - torsoHeight + p.nod, p.tilt, headArt(p), headScale, headScale)
}

function wheel(x, y, radius, fill, phase) {
  return at(x, y, phase, oval(0, 0, radius, radius, ink)
    + oval(0, 0, radius * 0.57, radius * 0.57, fill)
    + oval(0, -radius * 0.57, radius * 0.17, radius * 0.14, cream))
}

function leg(p, i) {
  const [x, y, angle] = p.feet[i]
  const s = i ? 1 : -1, dir = p.dir
  // 迈步时髋部随腿前后转动，避免两腿交叉时把后腿拉得过长。
  const hipSide = mix(s, Math.max(-1, Math.min(1, (x - p.bx) / 30)), p.hipSwing)
  const topX = p.bx + hipSide * 11, topY = p.hip - 1
  const bottomX = x + 10 * sin(angle), bottomY = y - 10 * cos(angle)
  const kneeX = mix(topX, bottomX, 0.53) + dir * p.bend
  const kneeY = mix(topY, bottomY, 0.53) - p.bend * 0.5
  const limb = `M${topX} ${topY} Q${kneeX + dir * p.bend} ${kneeY} ${bottomX} ${bottomY}`
  const turn = Math.atan2(topX - kneeX, kneeY - topY) / rad
  const pants = at(topX, topY, turn,
    path('M-16 -8 L16 -8 L15 18 Q6 21 -16 18Z', shorts, 5.5))
  const out = line(limb, 27) + line(limb, 17, cream) + pants
  const shoe = trainer(p.skate)
    + (p.skate ? wheel(-11, -1, 8.2, hair, p.roll) + wheel(12, -1, 8.3, hair, p.roll + 15) : '')
  return out + at(x, y, angle, shoe, dir, 1)
}

function hand(p, i) {
  const [x, y] = p.hands[i]
  return at(x, y, i ? -16 : 11,
    path('M-8 1 Q-8 -6 -1 -7 Q6 -8 8 -2 Q9 6 3 7 Q-6 9 -8 1 Z', cream, 4.5))
}

// 肩随胸口摆动，转到背面时两肩自然交换位置。
function shoulder(p, i) {
  const height = torsoHeight - 13
  return [p.bx + height * sin(p.lean) + (i ? 16 : -16) * cos(p.yaw), p.hip - height * cos(p.lean)]
}

function sleeve(p, i) {
  const [sx, sy] = shoulder(p, i)
  const [x, y] = p.hands[i]
  const dx = x - sx, dy = y - sy
  const length = Math.hypot(dx, dy)
  // 两段各长 20。手握跳跳杆时肘向两侧折，摆臂时肘自然下沉。
  const bend = Math.sqrt(Math.max(0, 20 ** 2 - (length / 2) ** 2))
  const outside = (i ? -1 : 1) * cos(p.yaw)
  const side = p.device === 1 ? 1 : mix(outside, Math.sign(dx), clamp((Math.abs(dx) - 28) / 11))
  const bow = 1.7 * side * Math.min(16, bend, length * 0.92)
  // 袖口顺着前臂转向，掌心略藏在鼓起的袖边下面。
  const slope = Math.atan2(-bow, length + 6)
  const cuff = (x, y) => [length + x * Math.cos(slope) - y * Math.sin(slope),
    x * Math.sin(slope) + y * Math.cos(slope)]
  const arm = path(`M-4 -12 Q${length * 0.48} ${bow - 23} ${cuff(-10, -15)}
    Q${cuff(-6, -15)} ${cuff(-5, -10)} Q${cuff(-3, 0)} ${cuff(-6, 12)}
    Q${cuff(-7, 16)} ${cuff(-11, 16)} Q${length * 0.45} ${bow + 24} -5 10`,
    jersey, 5.1, ink, '68 3 78')
  return at(sx, sy, Math.atan2(dy, dx) / rad, arm)
}

function collar({bx = 0, hip = 0, lean = 0, dir = 1, back = false} = {}) {
  if (back) return ''
  const fold = path('M-28 -21 Q-40 -28 -33 -39 Q-29 -49 -15 -49 L4 -42 Q23 -53 30 -43 Q40 -33 27 -22', jersey, 4.6, ink, '53 3 48')
    + line('M-21 -27 Q-16 -24 -7 -22 M9 -23 Q19 -24 23 -29', 3.9)
  return at(bx, hip, lean, fold, dir, 1)
}

function hoodie(p) {
  const body = path('M-18 -43 Q-29 -36 -33 -19 Q-42 1 -30 3 Q-7 7 27 4 Q43 4 35 -13 L29 -30 Q25 -43 13 -43 Z',
    jersey, 5.1, ink, '64 4 94 3 80')
  const hood = p.back ? path('M-27 -46 Q-37 -40 -26 -28 Q-6 -10 13 -21 Q30 -30 28 -45Z', jersey, 5) : ''
  return at(p.bx, p.hip, p.lean, body + hood, p.dir, 1)
}

function trainer(skate) {
  const d = 'M-20 -5 Q-23 -20 -11 -23 Q0 -26 12 -22 Q23 -19 23 -7 Q24 -2 18 -2 Q-2 0 -18 -2Z'
  const shape = path(d, yellow)
    + path('M-20 -10 Q-2 -7 22 -11 L21 -3 L-19 -2 Z', cream)
    + line(d, 4.6, ink, '43 4 92')
    + line('M2 -17 Q8 -20 13 -18', 3.1, '#fff9e9')
  return skate ? at(0, -4, 0, shape, 0.95, 1) : shape
}

// 手掌和握把在同一组坐标上。道具收起前，双手会松开握把准备腾空。
const scooterGrips = [[18, -88], [42, -89]], pogoGrips = [[-19, -61], [21, -62]]

function handles(grips) {
  return `M${grips[0]} L${grips[1]}`
}

function gear(p) {
  const {gearSize: size, base, roll} = p
  if (!size) return ''
  if (p.device === 1) {
    const handle = handles(scooterGrips)
    const scooter = line('M49 -16 L30 -89', 12) + line('M49 -16 L30 -89', 4.7, jersey)
      + line(handle, 14) + line(handle, 5, jersey)
      + path('M-52 -23 Q-43 -25 -21 -24 L54 -24 Q64 -24 60 -13 L-46 -12 Q-58 -11 -52 -23 Z', orange, 5.5)
      + wheel(-41, -12, 12.5, yellow, roll) + wheel(48, -12, 12.6, yellow, roll + 120)
    return at(0, base, 0, scooter, size, size)
  }
  if (p.device === 3) {
    const d = p.spring / 5
    const coil = line(`M0 -3 L-10 ${-d} L9 ${-2*d} L-10 ${-3*d} L9 ${-4*d} L0 ${-5*d}`, 6.2)
    const peg = path('M-11 -2 Q-11 -14 0 -13 Q12 -13 13 -2 Z', yellow, 5.3)
    const frame = 'M-35 -3 H37 M0 -3 L1 -62 ' + handles(pogoGrips)
    const post = line(frame, 14) + line(frame, 5.5, orange)
    return at(p.bx, base, 0, coil + peg + at(0, -p.spring, 0, post), size, size)
  }
  return ''
}

function character(p) {
  const near = p.near, far = 1 - near
  const legs = at(p.bx, p.hip, p.lean, path('M-24 -8 L24 -8 L23 14 L-23 14 Z', shorts))
    + leg(p, far) + leg(p, near)
  const torso = legs + hoodie(p)
  const farArm = hand(p, far) + sleeve(p, far)
  const nearArm = hand(p, near) + sleeve(p, near)
  // 握把压在袖口上，手掌再盖住握把的两端。下巴始终在摆臂前面。
  const body = p.back ? farArm + nearArm + torso : p.device === 1 || p.device === 3
    ? torso + sleeve(p, far) + sleeve(p, near) + gear(p) + hand(p, far) + hand(p, near)
    : farArm + torso + nearArm
  return body + head(p) + (p.fx || '')
}

module.exports = { character, at, svg, line, path, oval, ink, yellow, hair, cream, jersey, sin, cos, mix, clamp,
  head, headArt, sproutArt, sproutPose, headScale, collar, hoodie, shoulder, hand, wheel, trainer, orange, shorts,
  scooterGrips, pogoGrips, mint: jersey }
