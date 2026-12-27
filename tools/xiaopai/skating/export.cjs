// 从项目根目录运行 node tools/xiaopai/skating/export.cjs。
// --check 只核对登记、画幅和生成结果，不改动文件。游戏运行时不依赖 Node 或 sharp。
const sharp = require('sharp')
const fs = require('node:fs')
const path = require('node:path')
const { svg } = require('../draw.cjs')
const { draw } = require('./art.cjs')
const { clips } = require('./clips.cjs')

const root = path.resolve(__dirname, '../../../assets/characters/skating')
const checkOnly = process.argv.includes('--check')
const width = 240, height = 264, maxEdge = 2048, pad = 1, fps = 25

// 单帧画在和原动作一致的 240×264 画幅。透明边只在打图集时裁切，
// 在 AtlasTexture.margin 中还原。轮底始终锚定在 (120,249)。
async function raster(frame, id, ground) {
  const p = frame.pose
  if (ground && Math.abs(Math.min(...p.feet.map(f => f[1]))) > 0.1) {
    throw Error(`地面动作没有支撑脚：${id} @ ${frame.ms}`)
  }
  const drawing = draw(p)
  if (/NaN|undefined|Infinity/.test(drawing)) throw Error(`缺少画稿坐标：${id} @ ${frame.ms}`)
  const image = svg(drawing, width * 2, height * 2, '-160 -332 320 352')
  const pixels = await sharp(Buffer.from(image)).resize(width, height).ensureAlpha().raw().toBuffer()
  let left = width, top = height, right = -1, bottom = -1, area = 0
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      if (pixels[(y * width + x) * 4 + 3] < 2) continue
      area++
      left = Math.min(left, x)
      right = Math.max(right, x)
      top = Math.min(top, y)
      bottom = Math.max(bottom, y)
    }
  }
  if (area < 9000 || Math.min(left, top, width - 1 - right, height - 1 - bottom) < 2) {
    throw Error(`空帧或触及边缘：${id} @ ${frame.ms}，范围 ${[left,top,right,bottom]}`)
  }
  const w = right - left + 1, h = bottom - top + 1
  const data = Buffer.alloc(w * h * 4)
  for (let j = 0; j < h; j++) {
    const begin = ((top + j) * width + left) * 4
    pixels.copy(data, j * w * 4, begin, begin + w * 4)
  }
  return { left, top, w, h, data, key: id.replaceAll('.', '_') + '_' + frame.ms }
}

// 按动作族独立装箱。改动地面帧不会让空中序列重排，页边不超过 2048。
function pack(group, entries) {
  const pages = []
  const ordered = entries.slice().sort((a,b) => b.h - a.h || b.w - a.w)
  for (const tile of ordered) {
    const w = tile.w + 2 * pad, h = tile.h + 2 * pad
    let page, row
    for (const candidate of pages) {
      row = candidate.rows.find(r => h <= r.h && r.x + w <= maxEdge)
      if (row || candidate.height + h <= maxEdge) {
        page = candidate
        break
      }
    }
    if (!page) {
      const name = group + '_' + String(pages.length + 1).padStart(2, '0')
      page = {name, width: 0, height: 0, rows: [], tiles: []}
      pages.push(page)
    }
    if (!row) {
      row = {y: page.height, h, x: 0}
      page.rows.push(row)
      page.height += h
    }
    Object.assign(tile, {page: page.name, x: row.x + pad, y: row.y + pad})
    page.tiles.push(tile)
    row.x += w
    page.width = Math.max(page.width, row.x)
  }
  return pages
}

async function sheet(page) {
  const raw = { width: page.width, height: page.height, channels: 4 }
  const plane = Buffer.alloc(raw.width * raw.height * 4)
  for (const tile of page.tiles) {
    for (let j = 0; j < tile.h; j++) {
      const start = ((tile.y + j) * raw.width + tile.x) * 4
      tile.data.copy(plane, start, j * tile.w * 4, (j + 1) * tile.w * 4)
    }
  }
  return sharp(plane, {raw}).png({compressionLevel: 9}).toBuffer()
}

function resource(pages, groups) {
  const lines = ['[gd_resource type="SpriteFrames" format=3]', '']
  for (const {name} of pages) {
    lines.push(`[ext_resource type="Texture2D" path="res://assets/characters/skating/sheets/${name}.png" id="${name}"]`)
  }
  for (const tiles of groups.values()) {
    for (const t of tiles) {
      lines.push('', `[sub_resource type="AtlasTexture" id="${t.key}"]`,
        `atlas = ExtResource("${t.page}")`,
        `region = Rect2(${t.x}, ${t.y}, ${t.w}, ${t.h})`,
        `margin = Rect2(${t.left}, ${t.top}, ${width - t.w}, ${height - t.h})`,
        'filter_clip = true')
    }
  }
  const animations = Array.from(clips.values(), ({id, frames}) => {
    const items = frames.map(({tile, duration}) =>
      `{ "duration": ${duration * fps / 1000}, "texture": SubResource("${tile.key}") }`)
    return ['{', '"frames": [', items.join(',\n'), '],',
      `"loop": ${id === 'g.auto'},`, `"name": &"${id}",`, `"speed": ${fps}.0`, '}'].join('\n')
  })
  lines.push('', '[resource]', 'animations = [' + animations.join(', ') + ']', '')
  return lines.join('\n')
}

async function run() {
  const groups = new Map()
  const jobs = []
  for (const clip of clips.values()) {
    if (!groups.has(clip.group)) groups.set(clip.group, [])
    for (const frame of clip.frames) {
      jobs.push(async () => {
        frame.tile = await raster(frame, clip.id, clip.id.startsWith('g.'))
      })
    }
  }
  for (let i = 0; i < jobs.length; i += 8) {
    await Promise.all(jobs.slice(i, i+8).map(job => job()))
  }
  // 同一组里，踩拍和拍外收招时经常落在同一幅画。保留每条序列的时长，
  // 仅在裁切位置和像素逐字节一致时共享贴图，不合并看起来相似的关键帧。
  for (const clip of clips.values()) {
    const group = groups.get(clip.group)
    for (const frame of clip.frames) {
      const t = frame.tile
      const existing = group.find(e => e.left === t.left && e.top === t.top
        && e.w === t.w && e.h === t.h && e.data.equals(t.data))
      if (existing) frame.tile = existing
      else group.push(t)
    }
  }
  const pages = Array.from(groups, ([group, entries]) => pack(group, entries)).flat()
  const files = new Map()
  for (const page of pages) {
    files.set('sheets/' + page.name + '.png', await sheet(page))
  }
  files.set('frames.tres', Buffer.from(resource(pages, groups)))
  // 整批通过后才写出。未改变的文件保留时间戳，避免编辑器重新导入。
  const folder = path.join(root, 'sheets')
  const unused = fs.existsSync(folder) ? fs.readdirSync(folder)
    .filter(name => name.endsWith('.png') && !files.has('sheets/' + name)) : []
  if (unused.length) throw Error('图集目录有未登记的旧页，请确认后移出：' + unused.join(', '))
  const changed = []
  for (const [name, bytes] of files) {
    const file = path.join(root, name)
    if (fs.existsSync(file)) {
      const current = name.endsWith('.tres')
        ? Buffer.from(fs.readFileSync(file, 'utf8').replaceAll('\r\n', '\n')) : fs.readFileSync(file)
      if (current.equals(bytes)) continue
    }
    changed.push(name)
    if (!checkOnly) {
      fs.mkdirSync(path.dirname(file), {recursive: true})
      fs.writeFileSync(file, bytes)
    }
  }
  if (checkOnly && changed.length) throw Error('重新生成后不一致：' + changed.join(', '))
  const mb = pages.reduce((sum, p) => sum + p.width * p.height * 4, 0) / 1048576
  const unique = pages.reduce((sum, page) => sum + page.tiles.length, 0)
  console.log(`轮滑 ${clips.size} 条序列，${jobs.length} 帧，${unique} 幅画，${pages.length} 页，RGBA8 ${mb.toFixed(1)} MiB。${changed.length} 个文件更新。`)
  console.log(Array.from(groups, ([name, entries]) => `${name}:${entries.length}`).join('  '))
}

run().catch(e => { console.error(e); process.exitCode = 1 })
