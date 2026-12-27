// 统一登记导出和骨架检查使用的画稿。时间是绘制与预览用的毫秒数，游戏自己判断能否接招。
const { wave } = require('./wave.cjs')
const ground = require('./ground.cjs')
// 派生动作单独装箱，排在已有画稿之后，保留原图集布局和转面序号。
const authors = [ground, require('./land.cjs'), require('./air.cjs'), ground.beats]

const clips = new Map()
const groundLengths = {
  auto: 1200, push: 140, cross: 360, crouch: 500, coast: 240, save: 140, wobble: 480,
  normal: 160, arc: 400, boost: 360, spring: 400, low: 320, sweep: 320, flourish: 320
}

const airLengths = {straight: 800, high: 1000, cross: 800, dive: 160}
const missLengths = {spin: 320, scissors: 240, kick: 180, dive: 160}

function add(id, times, poseAt) {
  if (clips.has(id) || !/^[ag](\.[a-z0-9]+)+$/.test(id)) throw Error(`动作名非法或重复：${id}`)
  if (times.length < 2 || times[0] !== 0 || times.some((t, i) =>
    !Number.isInteger(t) || (i && t <= times[i - 1]))) throw Error(`帧起点不递增：${id}`)
  const [zone, action, variant] = id.split('.')
  const end = zone === 'g' ? groundLengths[action]
    : action === 'fail' ? missLengths[variant] : airLengths[action] ?? times.at(-1) + 40
  if (!end || times.at(-1) >= end || (action === 'crouch' && !times.includes(100))) {
    throw Error(`持续时间或循环点不对：${id}`)
  }
  const group = ['sweep','flourish'].includes(action) ? 'beat' : zone === 'g'
    ? (action === 'wobble' ? 'recover' : ['normal','arc','boost','spring','low'].includes(action) ? 'land' : 'ground')
    : (action === 'fail' ? 'miss' : ['straight','high','cross'].includes(action) ? 'jump' : 'trick')
  const frames = times.map((ms, i) => ({
    ms, duration: (times[i + 1] ?? end) - ms, pose: poseAt(ms, i)
  }))
  clips.set(id, { id, group, frames })
  if (group !== 'trick') return
  const gather = action === 'dive' || action === 'save'
  for (const type of ['w', 'h']) {
    const name = type + '.' + id
    clips.set(name, {id: name, group: 'wave', frames: frames.map(f =>
      ({ ...f, pose: wave(f.pose, gather, type === 'h') }))})
  }
}

for (const author of authors) author(add)
module.exports = {clips}
