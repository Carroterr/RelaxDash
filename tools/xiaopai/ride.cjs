// 在项目根目录运行 node tools/xiaopai/ride.cjs，附加 --check 可只校验已有图集。
const fs = require('node:fs')
const {join} = require('node:path')
const sharp = require('sharp')
const {at, character, line, path, sin, cos, clamp, mix, ink, jersey, cream, shorts, yellow,
  head, hoodie, trainer, hand, shoulder, orange, scooterGrips, svg} = require('./draw.cjs')

const width = 240, height = 264, cols = 8, rows = 6
const file = join(__dirname, '../../assets/characters/xiaopai_ride.png')
const ease = u => (1 - cos(180 * clamp(u))) / 2

// 前七帧压低下巴，以颈部为轴。发梢和帽顶粉芽迟两帧追上，轮子继续转动。
function nod(i) {
  const amount = n => n <= 7 ? ease(n / 7) : n <= 16
    ? mix(1, -0.32, ease((n - 7) / 9)) : mix(-0.32, 0, ease((n - 16) / 7))
  const down = amount(i)
  const lag = (amount(i - 2) - down) * clamp((23 - i) / 3)
  return character({
    device: 1, gearSize: 1, base: 0, roll: 720 * i / 23, dir: 1, near: 0,
    hip: -73 + 4 * down, bx: -6, hipSwing: 0, bend: 3 + 2 * down,
    hx: -3 + 3 * down, tilt: -1 + 19 * down, yaw: 54, nod: 2 * down, lean: 4 + 5 * down,
    wind: 1.17, sprout: -12 - 14 * down + 37 * lag, tail: -14 + 8 * sin(-45) - 15 * down + 31 * lag,
    hands: scooterGrips, feet: [[-29, -26, 0], [16, -26, 0]],
    expression: i === 0 || i >= 21 ? 'calm' : i >= 5 && i <= 10 ? 'joy' : 'smile'
  })
}

// 手、脚、握把和踏板共用投影。正面能看到横杆，转到侧面只露靠近镜头的端头。
function turn(i) {
  const angle = i * 15
  const yaw = 34 - angle, s = sin(yaw), c = cos(yaw)
  const spring = 38 + 2.8 * (1 - cos(angle))
  const bx = -15 * s
  const shaft = 22 * s
  const project = (side, span, y) => [shaft + side * span * c, y - side * s * 3.5]
  const hands = [-1, 1].map(side => project(side, 23, -spring - 62))
  const p = {
    yaw, bx, dir: s < 0 ? -1 : 1, back: c < 0,
    hip: -spring - 54 + 3 * sin(2 * angle), lean: 10 * s, hx: bx + 13 * s,
    tilt: 7 * sin(angle), nod: -2 * cos(2 * angle), hands,
    expression: i === 0 || i > 20 ? 'smile' : 'joy', wind: 1.2,
    sprout: 16 * sin(angle - 12), tail: -19 * cos(angle),
    neckline: ''
  }

  const d = spring / 5
  const coil = line(`M0 -3 L-10 ${-d} L9 ${-2*d} L-10 ${-3*d} L9 ${-4*d} L0 ${-5*d}`, 6.2)
  const tip = path('M-11 -2 Q-11 -14 0 -13 Q12 -13 13 -2 Z', yellow, 5.3)
  const pole = at(shaft, 0, 0, coil + tip)
  // 踏板在正面露出整条横边，侧身时只露出脚跟到脚尖的深度。
  const peg = side => {
    const [x, y] = project(side, 36, -spring - 3)
    return [x - 6 * s + side * Math.sign(c) * 16 * Math.abs(s), y]
  }
  const post = `M${peg(-1)} L${peg(1)}
    M${shaft} ${-spring - 3} V${-spring - 62} M${hands[0]} L${hands[1]}`
  const bar = line(post, 14) + line(post, 5.5, orange)
  const body = at(bx, p.hip, p.lean, path('M-24 -8 L24 -8 L23 14 L-23 14 Z', shorts)) + hoodie(p)

  const legs = [], arms = [], grips = []
  for (let j = 0; j < 2; j++) {
    const side = j ? 1 : -1
    const [foot, y] = project(side, 22, -spring - 10)
    const x = foot - 10 * s
    const top = [bx + 11 * side * c, p.hip]
    const knee = [(top[0] + x) / 2 + 15 * s, p.hip + 16]
    const limb = `M${top} Q${knee} ${x} ${y - 10}`
    const pants = at(...top, -25 * s, path('M-16 -8 L16 -8 L15 17 Q6 21 -16 17Z', shorts, 5))
    legs.push(line(limb, 26) + line(limb, 16, cream) + pants +
      at(x, y, 0, trainer(false), p.dir * (0.85 + 0.15 * Math.abs(s)), 1))

    const [a, b] = shoulder(p, j)
    const [u, v] = hands[j]
    const elbow = [(a + u) / 2 + 24 * side * c - 9 * s, v + 7]
    const cuff = [mix(a, u, 0.81), v - 1]
    const sleeve = `M${a} ${b} Q${elbow} ${cuff}`
    arms.push(line(sleeve, 32) + line(sleeve, 22, jersey))
    grips.push(hand(p, j))
  }

  const near = s < 0 ? 1 : 0, far = 1 - near
  const front = c > 0
  // 正面握把盖住卫衣，背面由身体遮住握把。转到侧面，近侧的袖子与鞋始终可见。
  const limbs = legs[far] + arms[far] + grips[far]
  const figure = front
    ? legs[far] + legs[near] + body + arms[far] + arms[near] + bar + grips[far] + grips[near]
    : Math.abs(c) < 0.52
      ? limbs + bar + legs[near] + body + arms[near] + grips[near]
      : bar + limbs + legs[near] + arms[near] + grips[near] + body
  return at(0, 0, 4 * sin(angle), pole + figure + head(p))
}

async function render() {
  const raw = {width: width * cols, height: height * rows, channels: 4}
  const pixels = Buffer.alloc(raw.width * raw.height * 4)
  const margin = [width, height, width, height]
  let neutral
  for (let i = 0; i < cols * rows; i++) {
    const art = svg(i < 24 ? turn(i) : nod(i - 24), width * 2, height * 2, '-160 -332 320 352')
    const data = await sharp(Buffer.from(art)).resize(width, height).ensureAlpha().raw().toBuffer()
    const left = (i % cols) * width, top = Math.floor(i / cols) * height
    let area = 0, bottom = -1
    for (let y = 0; y < height; y++) {
      data.copy(pixels, ((top + y) * raw.width + left) * 4, y * width * 4, (y + 1) * width * 4)
      for (let x = 0; x < width; x++) {
        if (data[(y * width + x) * 4 + 3] < 8) continue
        area++
        bottom = y
        margin[0] = Math.min(margin[0], x)
        margin[1] = Math.min(margin[1], y)
        margin[2] = Math.min(margin[2], width - 1 - x)
        margin[3] = Math.min(margin[3], height - 1 - y)
      }
    }
    if (area < 9000 || Math.min(...margin) < 2) throw Error(`第 ${i} 帧为空或触及边缘，边距 ${margin}`)
    if (i >= 24 && bottom !== 249) throw Error(`第 ${i} 帧车轮未贴地，实际基准 ${bottom}`)
    if (i === 24) neutral = data
    if (i === 47 && !neutral.equals(data)) throw Error('点头结束时没有回到原位。')
  }
  const png = await sharp(pixels, {raw}).png({compressionLevel: 9}).toBuffer()
  console.log(`${cols * rows} 帧，左、上、右、下最小边距为 ${margin} 像素。`)
  if (fs.existsSync(file) && fs.readFileSync(file).equals(png)) return
  if (process.argv.includes('--check')) throw Error('跟拍动作图集与原稿不一致，请重新导出。')
  fs.writeFileSync(file, png)
}

render().catch(error => { console.error(error); process.exitCode = 1 })
