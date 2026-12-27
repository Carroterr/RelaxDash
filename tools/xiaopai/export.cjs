// 在工程根目录执行 node tools/xiaopai/export.cjs。仅离线导出需要 sharp。
const sharp = require('sharp')
const fs = require('node:fs')
const { join } = require('node:path')
const { frames } = require('./motion.cjs')
const { svg } = require('./draw.cjs')

const width = 240, height = 264, cols = 16, rows = 14
const file = join(__dirname, '../../assets/characters/xiaopai_motion.png')

async function render() {
  const poses = frames()
  if (poses.length !== 217) throw Error('动作帧数与 Godot 播放脚本不一致。')
  const pixels = Buffer.alloc(width * height * 4 * cols * rows)
  let margin = [width, height, width, height]
  for (const [index, pose] of poses.entries()) {
    const frame = svg(pose, width * 2, height * 2, '-160 -332 320 352')
    const data = await sharp(Buffer.from(frame)).resize(width, height).ensureAlpha().raw().toBuffer()
    const left = (index % cols) * width, top = Math.floor(index / cols) * height
    let area = 0
    for (let y = 0; y < height; y++) {
      data.copy(pixels, ((top + y) * cols * width + left) * 4, y * width * 4, (y + 1) * width * 4)
      for (let x = 0; x < width; x++) {
        if (data[(y * width + x) * 4 + 3] < 8) continue
        area++
        margin[0] = Math.min(margin[0], x)
        margin[1] = Math.min(margin[1], y)
        margin[2] = Math.min(margin[2], width - 1 - x)
        margin[3] = Math.min(margin[3], height - 1 - y)
      }
    }
    if (area < 10000 || Math.min(...margin) < 2) throw Error(`第 ${index} 帧为空或触及边缘，边距 ${margin}`)
  }
  const raw = { width: cols * width, height: rows * height, channels: 4 }
  console.log(`${poses.length} 帧，左、上、右、下最小边距为 ${margin} 像素。`)
  const png = await sharp(pixels, {raw}).png({ compressionLevel: 9 }).toBuffer()
  if (fs.existsSync(file) && fs.readFileSync(file).equals(png)) return
  if (process.argv.includes('--check')) throw Error('基础动作图集与原稿不一致，请重新导出。')
  fs.writeFileSync(file, png)
}
render().catch(error => { console.error(error); process.exitCode = 1 })
