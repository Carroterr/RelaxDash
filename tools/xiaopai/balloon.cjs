// 在工程根目录执行 node tools/xiaopai/balloon.cjs。加 --check 时仅核对原稿与现有图集。
const sharp = require('sharp')
const fs = require('node:fs')
const { join } = require('node:path')
const { at, character, cream, path, line, shoulder, scooterGrips, sin, cos, clamp, mix, svg, collar, jersey } = require('./draw.cjs')
const { prop, ties } = require('./balloon_prop.cjs')

// 沿用基础整人图集的 0.75 倍画稿比例。脚下为原点，升降和点击反馈由跑道驱动。
const width = 360, height = 420, cols = 8
const ease = (x, a, b) => (1 - cos(clamp((x - a) / (b - a)) * 180)) / 2

// 抬肩时用一片连续的卫衣面料连接双袖与下巴。折痕留在颈下，不盖住抬起的手臂。
function neckline(p, lift) {
  const u = ease(lift, 0, 0.44)
  const [x, y] = shoulder(p, 0)
  const chest = path('M-27 -7 Q-27 -21 -25 -31 L24 -31 L29 -14 Q23 -6 19 6 L6 4 Q-12 1 -27 -7Z', jersey)
    + line('M-27 -7 Q-28 -14 -26 -21', 4.5)
    + line('M-9 -11 Q-2 -6 6 -9', 3.6)
  const close = at(x, y - 16 * (1 - u), 0, chest, u, u)
  if (u >= 1) return close
  return close + at(mix(p.bx, p.hx, u), p.hip - 44 * u, p.lean * (1 - u), collar(), 1 - u, 1 - u)
}

// 起落两端保留原代步车首帧的车把、踏板和脚位。第 12、36 帧共用悬空循环起点。
function pose(index) {
  const landing = index >= 36
  const lift = clamp(landing ? (47 - index) / 11 : index / 12)
  const t = index < 12 ? (index - 12) * 7 : landing ? (index - 36) * 7 : (index - 12) * 15
  const reach = ease(lift, 0.045, 0.80)
  const toe = ease(lift, 0.46, 1)
  const drop = ease(lift, 0.37, 0.65)
  const dip = sin(180 * ease(lift, 0, 0.50)) * (landing ? 8 : 5)
  const sway = sin(t - 43), heel = sin(t + 42)
  const p = {
    bx: mix(-6, 5 + 4 * sway, reach),
    hip: mix(-73, -75 + 2 * sin(2 * t - 18), toe) + dip,
    hipSwing: 0.46 * toe, lean: mix(4, 22 + 4 * sway, reach),
    hx: mix(-3, -17 + 4 * sway, reach) + 0.4 * dip, nod: 1.7 * toe * sin(t - 12) + dip * 0.4,
    tilt: mix(-1, -16 + 4 * sin(t - 55), reach) + 0.6 * dip,
    yaw: mix(54, 39 + 5 * sin(t - 20), reach), sprout: mix(-12, -5 + 13 * sin(2 * t - 42), reach),
    tail: mix(-20, -10 + 14 * sin(2 * t - 89), reach) - dip,
    wind: 1.17, bend: 3 + 3 * toe, dir: 1, near: 0, base: 0,
    device: 1, gearSize: drop > 0.61 ? 0 : 1 - drop, roll: (landing ? index - 47 : index) * 117,
    expression: lift < 0.06 ? 'calm' : dip > 4.7 || t === 270 ? 'blink'
      : t >= 45 && t <= 105 ? 'joy' : 'smile',
    feet: [[mix(-29, -48 + 7 * heel, toe), mix(-26, -40 + 7 * heel, toe), (68 - 14 * heel) * toe],
      [mix(16, 12 + 15 * sin(t - 127), toe), mix(-26, -18 - 2 * sin(t - 151), toe),
        (28 - 13 * sin(t - 127)) * toe]]
  }

  // 两臂绕肩转动。前手先松开车把举到脸侧，后手随后向身后展开保持平衡。
  p.hands = scooterGrips.map(([gx, gy], i) => {
    const [baseX, baseY] = shoulder(p, i)
    const u = i ? reach : ease(lift, 0.1, 0.80)
    const a = i ? 150 + 4 * sin(t - 10) : -71 + 7 * sin(t + 52)
    // 握绳时前肩向耳侧提起，另一肩随转身往后打开，臂长保持 40 画稿单位。
    const sx = baseX + (i ? 12 : -11) * u, sy = baseY + (i ? -22 : 2) * u
    const start = Math.atan2(gx - baseX, gy - baseY) * 180 / Math.PI
    const angle = mix(start, a, u)
    const len = mix(Math.hypot(gx - baseX, gy - baseY), 40, u) - (i ? 1 : 11) * sin(180 * u)
    return [sx + len * sin(angle), sy + len * cos(angle)]
  })
  p.neckline = neckline(p, lift)
  return { p, lift, t }
}

// 在同一悬停姿态上收放。握绳手和三根绳子的扎口不动，空着的手始终绕肩摆动。
function beatPose(p, t, variant, amount) {
  const kick = variant === 0
  const swing = sin(t - 20)
  p.hip += amount * (kick ? -3 : -1)
  p.bx += amount * (kick ? 3 : -5)
  p.lean += amount * (kick ? -7 : 9)
  p.hx += amount * (kick ? 6 : 1)
  p.tilt += amount * (kick ? 16 : -6)
  p.yaw += amount * (kick ? -17 : 10)
  p.sprout += amount * (kick ? 19 : -14)
  p.tail += amount * (kick ? 15 : -16)
  if (amount > 0.5) p.expression = kick ? 'joy' : 'wink'
  const [sx, sy] = shoulder(p, 0)
  const angle = mix(-71 + 7 * sin(t + 52), (kick ? -96 : -127) + 4 * swing, amount)
  p.hands[0] = [sx - 11 + 40 * sin(angle), sy + 2 + 40 * cos(angle)]
  const feet = kick
    ? [[-16 + 5 * swing, -19, 20], [68 + 3 * swing, -47 + 4 * swing, -35 + 5 * swing]]
    : [[-65, -48 + 4 * swing, 79 + 7 * swing], [25 + 4 * swing, -17, 12 + 5 * swing]]
  p.feet = p.feet.map((foot, i) => foot.map((v, j) => mix(v, feet[i][j], amount)))
  p.neckline = neckline(p, 1)
}

function balloon(index, variant = 0, amount = 0) {
  const { p, lift, t } = pose(index)
  if (amount > 0) beatPose(p, t, variant, amount)
  const scale = ease(lift, -0.027, 0.56)
  if (scale < 0.08) return character(p)
  const [x, y] = p.hands[1]
  // 手掌与每只气球的扎口始终连在同一根绳子上。刚松开车把时，绳子随气球一起展开。
  const taut = ease(lift, 0.02, 0.72)
  const angle = mix(54, 8 + 6 * sin(t - 32), taut)
  const length = mix(99, 159, taut)
  const bx = x + length * sin(angle), by = y - length * cos(angle)
  const tilt = 2 + 4.5 * sin(t - 50)
  const cord = ties(t).map(([dx, dy], i) => {
    const rx = bx + scale * (dx * cos(tilt) - dy * sin(tilt))
    const ry = by + scale * (dy * cos(tilt) + dx * sin(tilt))
    const bow = 26 * (1 - taut) + 2.5 * sin(2 * t + 25 * i)
    return line(`M${rx} ${ry} Q${(x + rx) / 2 + bow} ${(y + ry) / 2} ${x} ${y}`, 3.1 * Math.sqrt(scale))
  }).join('')
  const tail = at(x, y, -8 + 10 * sin(t - 65),
    line('M0 0 Q10 28 20 19 M2 3 Q21 21 15 38', 3.7), scale, scale)
  const grip = ease(lift, 0.13, 0.52)
  const [ax, ay] = p.hands[0]
  const opened = ease(lift, 0.30, 0.70)
  // 手抬到耳罩旁时，袖口随手腕转到发梢前面。
  const wave = variant === 1 ? amount : 0
  const rim = wave > 0.5 ? at(ax, ay, 0,
    path('M4 -5 Q12 -8 17 2 L23 12 L11 21 Q-1 16 -3 8Z', jersey)
    + line('M-3 7 Q-1 16 11 21 M5 -5 Q13 -7 17 2', 4.6)) : ''
  const palm = at(ax, ay, -11 + 5 * sin(t - 20) + 48 * wave,
    path('M-11 -5 Q-7 -12 1 -9 Q8 -9 9 -1 Q11 5 6 9 Q-4 14 -7 10 Q-16 10 -14 4 Q-21 -2 -11 -5Z', cream, 4.4)
    + line('M-13 4 L-7 2', 2.7), 0.74 + 0.26 * opened, 0.74 + 0.26 * opened)
  const cuff = at(x, y, 15 + 4 * sin(t - 10), line('M-13 11 Q-6 16 9 15', 3.5), grip, grip)
  const fist = at(x, y, 10 + 4 * sin(t),
    path('M-10 0 Q-14 -11 -5 -11 Q0 -17 7 -11 Q15 -9 13 -3 L14 3 Q12 13 0 12 Q-10 10 -10 0Z', cream, 4.8)
    + line('M-10 -1 Q-4 -7 3 -3 Q7 2 1 4', 3.2), 0.8 + 0.2 * grip, 0.8 + 0.2 * grip)
  return cord + character(p) + rim + (opened ? palm : '') + tail + (grip ? cuff + fist : '') + at(bx, by, tilt, prop(t), scale, scale)
}

async function render(beats) {
  const rows = beats ? 9 : 6
  const name = beats ? 'xiaopai_balloon_beat' : 'xiaopai_balloon'
  const file = join(__dirname, '../../assets/characters', name + '.png')
  const raw = { width: cols * width, height: rows * height, channels: 4 }
  const pixels = Buffer.alloc(raw.width * raw.height * raw.channels)
  const margin = [width, height, width, height]
  for (let i = 0; i < cols * rows; i++) {
    // A、B 两组各分轻中强三档。每档的 12 个相位对应原悬停段 12、14、…、34 帧。
    const body = beats ? balloon(12 + 2 * (i % 12), Math.floor(i / 36), (Math.floor(i / 12) % 3 + 1) / 3) : balloon(i)
    const art = svg(body, width * 2, height * 2, '-240 -540 480 560')
    const frame = await sharp(Buffer.from(art)).resize(width, height).ensureAlpha().raw().toBuffer()
    const left = (i % cols) * width, top = Math.floor(i / cols) * height
    let area = 0
    for (let y = 0; y < height; y++) {
      frame.copy(pixels, ((top + y) * raw.width + left) * 4, y * width * 4, (y + 1) * width * 4)
      for (let x = 0; x < width; x++) {
        if (frame[(y * width + x) * 4 + 3] < 8) continue
        area++
        margin[0] = Math.min(margin[0], x)
        margin[1] = Math.min(margin[1], y)
        margin[2] = Math.min(margin[2], width - 1 - x)
        margin[3] = Math.min(margin[3], height - 1 - y)
      }
    }
    const minArea = beats || (i >= 12 && i <= 36) ? 20000 : 8250
    if (area < minArea || Math.min(...margin) < 3) throw Error(`第 ${i} 帧为空或触及边缘，边距 ${margin}`)
    if (beats && margin[3] < 14) throw Error(`第 ${i} 帧脚底越过飞行基准。`)
  }
  // 落地与起飞可以在空中反向衔接，交接处不能换脚或闪动。
  for (const [a, b] of beats ? [] : [[0, 47], [12, 36]]) {
    for (let y = 0; y < height; y++) {
      const row = i => ((Math.floor(i / cols) * height + y) * raw.width + (i % cols) * width) * 4
      if (!pixels.subarray(row(a), row(a) + width * 4).equals(pixels.subarray(row(b), row(b) + width * 4))) {
        throw Error(`交接帧 ${a} 与 ${b} 画面不一致`)
      }
    }
  }
  console.log(`${name} 共 ${cols * rows} 帧，左、上、右、下最小边距为 ${margin} 像素。`)
  const png = await sharp(pixels, {raw}).png({ compressionLevel: 9 }).toBuffer()
  if (fs.existsSync(file) && fs.readFileSync(file).equals(png)) return
  if (process.argv.includes('--check')) throw Error(`${name} 与原稿不一致，请重新导出。`)
  fs.writeFileSync(file, png)
}

render(false).then(() => render(true)).catch(error => { console.error(error); process.exitCode = 1 })
