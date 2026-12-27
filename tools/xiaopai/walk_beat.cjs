// 在工程根目录执行 npm run --prefix tools/xiaopai export:walk-beat。加 --check 只核对，不改图集。
const sharp = require('sharp')
const fs = require('node:fs')
const { join } = require('node:path')
const { skip, swingHand } = require('./motion.cjs')
const { at, character, path, line, sin, cos, mix, clamp, cream, shoulder, svg } = require('./draw.cjs')

const width = 240, height = 264, cols = 12, rows = 12
const file = join(__dirname, '../../assets/characters/xiaopai_walk_beat.png')

// 从当前欢跳步发力，保留正在支撑的那只脚。A 抬膝握拳，B 向镜头挥手，小跳时两脚同时离地。
function beatPose(t, wave, amount) {
  const p = skip(t)
  const lift = wave ? 23 * amount ** 2 : 0
  const arms = p.hands.map(([x, y], i) => {
    const [sx, sy] = shoulder(p, i)
    return [Math.atan2(x - sx, y - sy) * 180 / Math.PI, Math.hypot(x - sx, y - sy)]
  })
  p.hip -= lift
  p.lean += (wave ? -12 : 12) * amount
  p.hx += (wave ? -6 : 9) * amount
  p.tilt += (wave ? -11 : 10) * amount
  p.yaw = mix(p.yaw, wave ? 12 : 31, amount)
  p.nod += (wave ? -3 : 4) * amount
  p.sprout += (wave ? 15 : -13) * amount
  p.tail += (wave ? 14 : -12) * amount
  p.bend += (wave ? 1 : 6) * amount
  if (amount > 0.5) p.expression = wave ? 'joy' : 'wink'

  for (let i = 0; i < 2; i++) {
    const [angle, reach] = arms[i]
    const target = wave ? (i ? 67 : -109) : (i ? -63 : 67)
    p.hands[i] = swingHand(p, i, mix(angle, target, amount), mix(reach, 39, amount))
    const [x, y, a] = p.feet[i]
    if (wave) {
      const spread = Math.sign(x) * clamp(Math.abs(x) / 15)
      p.feet[i] = [x + 14 * spread * (1 - clamp(Math.abs(x) / 54)) * amount,
        y - lift - 7 * amount * clamp(-y / 12), a - spread * 12 * amount]
    } else {
      // 每只脚在摆过另一条腿时提膝，离地越高，额外动作越小。
      const knee = amount * clamp(-y / 10) * (1 - clamp(Math.abs(x) / 54))
      const forward = clamp((x + 28) / 26)
      p.feet[i] = [x + 50 * knee * forward, y - 18 * knee, a - 37 * knee * forward]
    }
    // 鞋头和后跟距鞋底中心最远 25 个画稿单位，脚尖转向下方时须给它留出空间。
    const foot = p.feet[i]
    foot[1] = Math.min(foot[1], -25 * Math.abs(sin(foot[2])))
  }
  if (wave && amount > 0.5) {
    const [x, y] = p.hands[0]
    p.fx = at(x, y, -30,
      path('M-9 4 Q-13 -3 -11 -10 Q-8 -15 -4 -10 Q0 -18 4 -11 Q10 -14 10 -6 Q16 -7 14 1 Q9 11 1 10 Q-5 10 -9 4Z', cream, 4.4)
      + line('M7 -4 L4 0', 2.6))
  } else if (!wave && amount > 0.5) {
    const [x, y] = p.hands[0]
    p.fx = at(x, y, 18,
      path('M-10 3 Q-11 -7 -5 -8 Q-2 -13 4 -9 Q12 -8 11 1 Q9 10 1 10 Q-7 10 -10 3Z', cream, 4.5)
      + line('M-2 -2 Q4 -4 5 1', 2.8))
  }
  return p
}

async function render() {
  const raw = { width: width * cols, height: height * rows, channels: 4 }
  const pixels = Buffer.alloc(raw.width * raw.height * raw.channels)
  const margin = [width, height, width, height]
  // 先 A 后 B。每组按轻、中、强排三档，每档 24 个欢跳步相位占两行。
  for (let i = 0; i < cols * rows; i++) {
    const p = beatPose((i % 24) / 24, i >= 72, (Math.floor(i / 24) % 3 + 1) / 3)
    for (const [side, [x, y]] of p.hands.entries()) {
      const [sx, sy] = shoulder(p, side)
      if (Math.hypot(x - sx, y - sy) > 40) throw Error('第 ' + i + ' 帧手臂过长。')
    }
    // 小腿的圆头线帽略宽于鞋底。接地时只保留鞋底基准线以上的笔触。
    const floor = '<clipPath id="floor"><rect x="-160" y="-332" width="320" height="333"/></clipPath>'
    const art = svg(floor + '<g clip-path="url(#floor)">' + character(p) + '</g>',
      width * 2, height * 2, '-160 -332 320 352')
    const data = await sharp(Buffer.from(art)).resize(width, height).ensureAlpha().raw().toBuffer()
    const left = i % cols * width, top = Math.floor(i / cols) * height
    let area = 0, bottom = 0
    for (let y = 0; y < height; y++) {
      data.copy(pixels, ((top + y) * raw.width + left) * 4, y * width * 4, (y + 1) * width * 4)
      for (let x = 0; x < width; x++) {
        if (data[(y * width + x) * 4 + 3] < 8) continue
        area++
        if (data[(y * width + x) * 4 + 3] >= 64) bottom = y
        margin[0] = Math.min(margin[0], x)
        margin[1] = Math.min(margin[1], y)
        margin[2] = Math.min(margin[2], width - 1 - x)
        margin[3] = Math.min(margin[3], height - 1 - y)
      }
    }
    if (area < 10000 || Math.min(...margin) < 2 || bottom > 249)
      throw Error('第 ' + i + ' 帧不完整或脚底越界，最下像素行 ' + bottom + '。')
    if ((i < 72 && i % 12 < 5 && bottom < 248) || (i >= 120 && bottom > 237))
      throw Error('第 ' + i + ' 帧支撑脚或跃步高度异常，最下像素行 ' + bottom + '。')
  }
  console.log(cols * rows + ' 帧，左、上、右、下最小边距为 ' + margin + ' 像素。')
  const png = await sharp(pixels, {raw}).png({ compressionLevel: 9 }).toBuffer()
  if (fs.existsSync(file) && fs.readFileSync(file).equals(png)) return
  if (process.argv.includes('--check')) throw Error('步行跟拍图集与原稿不一致，请重新导出。')
  fs.writeFileSync(file, png)
}

render().catch(error => { console.error(error); process.exitCode = 1 })
