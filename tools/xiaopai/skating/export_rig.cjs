// 从同一批动作导出 Godot 骨骼的局部角度、手脚目标和共用部件。无需先绘制整人帧。
const fs = require('node:fs')
const path = require('node:path')
const sharp = require('sharp')
const { clips } = require('./clips.cjs')
const { solve, RADIUS } = require('./rig.cjs')
const { svg, at, headArt, headScale, collar, hoodie, hand, wheel, trainer, path: paint,
  sproutArt, sproutPose, ink, hair, shorts } = require('../draw.cjs')
const folder = path.resolve(__dirname, '../../../assets/characters/skating')
const check = process.argv.includes('--check')
const radians = Math.PI / 180
const angle = (a, b) => Math.atan2(b[1] - a[1], b[0] - a[0])
const numeric = n => {
  if (!Number.isFinite(n)) throw Error('骨骼坐标无效')
  return Math.round(n * 100000) / 100000
}
const parts = new Map()
const heads = new Map()
const tracks = [], times = []
const neutral = {bx:0, hip:0, lean:0, dir:1, hands:[[0, 0], [0, 0]]}
parts.set('shirt', hoodie(neutral))
parts.set('back', hoodie({...neutral, back:true}))
parts.set('collar', collar(neutral))
parts.set('waist', paint('M-21 -8 L21 -8 L20 11 L-18 11 Z', ink))
parts.set('shorts', paint('M-15 -7 L14 -8 L14 17 Q5 20 -14 17 L-15 5 Z', shorts, 5.1))
parts.set('hand', hand(neutral, 0))
parts.set('shoe', trainer(true))
parts.set('wheel', wheel(0, 0, RADIUS, hair, 0))
parts.set('sprout', sproutArt())

// 头部转面每四度共享一张，有大幅转向时补一张中间角度。眼神只在对应时刻切换。
function portrait(yaw, expression) {
  const turn = (Math.round(yaw / 4) * 4 + 720) % 360
  const key = turn + '/' + expression
  if (!heads.has(key)) heads.set(key, {id:heads.size,
    drawing:headArt({yaw: turn, expression, wind:0.93, tail:-10, noSprout:true})})
  return heads.get(key).id
}

function track({id, frames}) {
  const keys = [], ends = []
  for (const [i, frame] of frames.entries()) {
    const {pose:p, root, neck, arms, legs} = solve(frame.pose)
    const next = frames[i + 1] ?? (id === 'g.auto' ? frames[0]
      : id.startsWith('g.crouch.') ? frames.find(f => f.ms === 100) : frame)
    const yaw = p.yaw, middle = (yaw + (next.pose.yaw ?? 48)) / 2
    const tuft = sproutPose(p)
    const data = [...root, p.lean * radians, ...neck, p.tilt * radians, yaw * radians,
      portrait(yaw, p.expression), portrait(middle, p.expression), p.roll * radians, p.pulse,
      tuft.x, tuft.y, tuft.angle * radians, tuft.width]
    for (const side of [0, 1]) {
      const {shoulder, elbow, wrist, lengths} = arms[side]
      const {hip, knee, angle:tilt} = legs[side]
      data.push(...shoulder, angle(shoulder, elbow), angle(elbow, wrist), ...lengths,
        ...hip, ...knee, p.feet[side][0], p.feet[side][1], tilt * radians, p.toe[side])
    }
    if (data.length !== 43) throw Error('检查 skate_data.gd 的关键姿态布局')
    keys.push(data.map(numeric).join(', '))
    ends.push((frame.ms + frame.duration) * 1000)
  }
  times.push(`&"${id}": PackedInt64Array(${ends.join(', ')})`)
  tracks.push(`&"${id}": PackedFloat32Array(${keys.join(',\n')})`)
}

async function build() {
  for (const clip of clips.values()) track(clip)
  const layers = [], sub = [], names = [], faces = []
  // 各部件使用相同的锚点，图集外围透明，线性过滤时不会采到邻格。
  const width = 1960, headH = 172, firstY = Math.ceil(heads.size / 10) * headH, height = firstY + 88
  if (height > 2048 || parts.size * 96 > width) throw Error('请重新分配骨骼部件图集')
  function tile(key, art, x, y, w, h, px, py) {
    layers.push(at(x + px, y + py, 0, art))
    sub.push(`[sub_resource type="AtlasTexture" id="${key}"]\natlas = ExtResource("2")\nregion = Rect2(${x}, ${y}, ${w}, ${h})\nfilter_clip = true`)
    return `SubResource("${key}")`
  }
  for (const {id, drawing} of heads.values()) {
    faces.push(tile('head_' + id, drawing, id % 10 * 196, Math.floor(id / 10) * headH,
      196, headH, 98, 150))
  }
  for (const [name, art] of parts) {
    const ref = tile(name, art, names.length * 96, firstY, 96, 88, 48, 60)
    names.push(`&"${name}": ${ref}`)
  }
  const drawing = svg(layers.join(''), width*2, height*2, `0 0 ${width} ${height}`)
  const atlas = await sharp(Buffer.from(drawing)).resize(width, height).png().toBuffer()
  const source = `[gd_resource type="Resource" format=3]

[ext_resource type="Script" path="res://demo/skating/skate_data.gd" id="1"]
[ext_resource type="Texture2D" path="res://assets/characters/skating/rig_parts.png" id="2"]

${sub.join('\n\n')}

[resource]
script = ExtResource("1")
head_scale = ${headScale}
wheel_radius = ${RADIUS}
parts = {
${names.join(',\n')}
}
heads = Array[AtlasTexture]([${faces.join(', ')}])
ends = {
${times.join(',\n')}
}
poses = {
${tracks.join(',\n')}
}
`
  const files = [['rig_parts.png', atlas], ['rig.tres', Buffer.from(source)]]
  for (const [name, bytes] of files) {
    const dest = path.join(folder,name)
    if (fs.existsSync(dest)) {
      const old = name.endsWith('.tres') ? Buffer.from(fs.readFileSync(dest,'utf8').replaceAll('\r\n','\n'))
        : fs.readFileSync(dest)
      if (old.equals(bytes)) continue
    }
    if (check) throw Error(`请重新生成 ${name}`)
    fs.writeFileSync(dest,bytes)
  }
  console.log(`骨骼动作 ${clips.size} 组，${heads.size} 个转面与表情，${parts.size} 个通用部件，${width} × ${height}。`)
}
build().catch(e => { console.error(e); process.exitCode = 1 })
