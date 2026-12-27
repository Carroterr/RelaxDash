// 轮滑地面原稿。时间表只在导出时决定哪几幅画入图集，不影响游戏里的判定窗口。
const {sin, cos, mix, clamp} = require('../draw.cjs')

const ease = t => (1 - cos(180 * clamp(t))) / 2
// 短动作只有三四张中间画，保留一部分匀速位移，防止手腕在中间一帧突然甩远。
const sweep = t => mix(clamp(t), ease(t), 0.4)
const pair = (foot, front, rear) => foot === 0 ? [front, rear] : [rear, front]
const beat = (ms, hit, end = 150) => hit ? 1 - ease((ms - 34) / (end - 34)) : 0
const frames = n => Array.from({length: n}, (_, i) => i * 40)

// 按照轮子离地量绘制中间画。换重心时总有一排轮子在地上。
function between(a, b, u) {
  const p = {...(u < 0.5 ? a : b)}
  for (const key of ['bx','hip','lean','tilt','yaw','nod','tail','sprout','wind','pulse']) {
    p[key] = mix(a[key], b[key], u)
  }
  for (const key of ['feet','hands']) {
    p[key] = a[key].map((v, i) => v.map((n, j) => mix(n, b[key][i][j], u)))
  }
  p.toe = a.toe.map((width, i) => mix(width, b.toe[i], u))
  const lift = Math.min(p.feet[0][1], p.feet[1][1])
  for (const shoe of p.feet) shoe[1] -= lift
  return p
}

// 每步先向外蹬，再把悬空的鞋从后侧收回。交接帧双脚都能接住落地动画。
function stride(ms) {
  const foot = ms % 1200 < 600 ? 0 : 1
  const t = (ms % 600) / 600
  const arc = sin(t * 180)
  const weight = (foot ? -1 : 1) * arc * arc
  const dip = sin(t * 360)
  const hip = -58 + 5 * dip
  const hands = foot
    ? [[-41 - 95 * weight, hip - 3 + 13 * sin(t * 540)], [45 + 116 * weight, hip - 4 - 15 * arc]]
    : [[-41 - 36 * weight, hip - 3 - 24 * arc], [45 + 37 * weight, hip - 4 - 10 * arc]]
  return {
    bx: -7 + 5 * weight, hip, lean: 20 + 9 * weight, tilt: 5 + 4 * weight, yaw: 48 + 11 * weight,
    nod: 2 * dip, tail: -12 + 11 * sin(t * 360), sprout: -8 + 10 * sin(t * 360 - 42),
    expression: foot && t > 0.34 && t < 0.59 ? 'joy' : 'smile',
    wind: 1.1 + 0.08 * dip, toe: [1, 1], hands, pulse: 0,
    feet: pair(foot, [mix(14, -26, t) + 29 * arc, 0, 0],
      [mix(-26, 14, t) - 44 * arc + 19 * arc * ease((t - 0.55) / 0.27),
        26 * arc + 12 * sin(180 * clamp((t - 0.62) / 0.38)), 50 * arc]),
    roll: ms * 1.5
  }
}

// 蹬地和扶稳共用最后一幅画。松手能顺着这一侧继续滑，按住能直接从这一幅伏低。
const short = [0, 27, 59, 94, 122]
const follow = foot => stride(foot * 600 + 140)

function push(ms, foot, hit) {
  const end = short.at(-1)
  if (ms >= end) return follow(foot)
  // 按下先屈膝。重拍早半幅发力，轻拍稍晚用脚尖画过更长的弧。
  const peak = hit ? 48 : 68
  const drive = ease((ms + 11) / (peak + 11)) * ease((end - ms) / (end - peak))
  const p = stride(foot * 600 + 140 * ms / end)
  p.hip += (hit ? 13 : 8) * drive
  p.lean += (hit ? 15 : 10) * drive
  p.tilt += (hit ? 8 : 5) * drive
  p.yaw += (foot ? -12 : 12) * drive
  p.nod += 3 * drive
  p.sprout -= (hit ? 24 : 13) * drive
  p.tail -= (hit ? 25 : 12) * sin(180 * clamp((ms - 10) / (end - 10)))
  const back = p.feet[1 - foot]
  p.feet[foot][0] += 6 * drive
  back[0] -= (hit ? 29 : 18) * drive
  back[1] += (hit ? 14 : 6) * drive
  back[2] += (hit ? 42 : 21) * drive
  const reach = (foot ? 1 : -1) * (hit ? 27 : 20) * drive
  p.hands[0][0] += reach
  p.hands[1][0] -= reach
  p.hands[0][1] += (foot ? 11 : -7) * drive
  p.hands[1][1] += (foot ? -12 : 9) * drive
  p.expression = hit && ms < 94 ? 'joy' : 'smile'
  p.pulse = beat(ms, hit, end)
  return p
}

// 新支撑脚先抬高越过原支撑脚，再向弯内切入。两肩随切入方向交替换边。
function cross(ms, foot, hit) {
  const neutral = stride(foot * 600)
  if (ms >= 330) return neutral
  const side = foot ? -1 : 1
  const cut = sweep(ms / (hit ? 96 : 135))
  const lift = sin(180 * cut)
  // 开头保留上一脚的肩向和手位。连点时上身顺势穿过中线，再由新支撑脚带出弯道。
  const entry = {...neutral, bx: -7 - 4 * side, hip: -53, lean: 20 - 6 * side,
    yaw: 48 - 8 * side, tilt: 5 - 5 * side,
    hands: foot ? [[-57, -68], [62, -57]] : [[6, -55], [-12, -63]]
  }
  const hold = {...neutral, bx: -8 + 10 * side, hip: -49, lean: 21 + 14 * side,
    yaw: 48 + 20 * side, tilt: 4 + 13 * side, nod: 3,
    hands: foot ? [[23, -51], [-46, -68]] : [[-73, -77], [77, -47]]
  }
  const turn = between(entry, hold, sweep(ms / (hit ? 124 : 168)))
  turn.hip -= (hit ? 9 : 5) * lift
  turn.tail -= (hit ? 20 : 12) * sin(ms * 1.95)
  turn.sprout -= 14 * side * lift
  turn.feet = pair(foot, [-35 + 65 * cut, 8 * (1 - cut) + 22 * lift, 8 * (1 - cut) - 18 * lift],
    [20 - 50 * cut, 0, (hit ? 30 : 15) * cut])
  turn.toe = pair(foot, 1, 1 - 0.36 * cut)
  // 切入后由前脚承重，后轮刚离地就收向步相交接点，压低和连点都能从这里接手。
  const glide = stride(foot * 600 + Math.min(200, Math.max(140, ms)))
  const line = sweep((ms - 96) / 39)
  const carve = between(turn, glide, 0.78 * line)
  carve.yaw = mix(turn.yaw, glide.yaw, 0.27 * line)
  carve.tilt = mix(turn.tilt, glide.tilt, 0.58 * line)
  carve.feet = pair(foot, turn.feet[foot], [
    turn.feet[1 - foot][0] - 11 * line, turn.feet[1 - foot][1] + 10 * line,
    mix(turn.feet[1 - foot][2], hit ? 27 : 19, line)])
  carve.toe = turn.toe
  carve.pulse = beat(ms, hit)
  return {...between(carve, neutral, sweep((ms - 210) / 120)), roll: 1.5 * (ms - 330) + neutral.roll}
}

// 压低的前三帧只播一次。第 100 至 500 毫秒保持伏身，头发和手腕随风起落。
function tuck(ms, foot, hit) {
  const p = follow(foot)
  if (ms === 0) return p
  const wave = (ms - 100) * 0.9
  const breath = sin(wave)
  const low = {...p, bx: foot ? -25 : -17, hip: -42 + 2 * breath, lean: (foot ? 46 : 51) + 2 * breath,
    tilt: (foot ? 6 : 12) + 2 * breath, yaw: (foot ? 48 : 61) + (hit ? 6 : -5), nod: -3 + 2 * sin(wave - 40),
    tail: -18 + 9 * sin(wave - 60), sprout: -20 + 9 * sin(2 * wave), wind: 1.27,
    expression: 'calm', feet: pair(foot, [foot ? 16 : 21, 0, 0], [foot ? -44 : -41, 0, 0]),
    // 速滑时前膝带方向，对侧手臂屈在胸前，另一手顺着后腿向后送。
    hands: hit ? pair(foot, [foot ? -58 : -77, -61 + 3 * breath], [foot ? 39 : 51, -54 - 3 * breath])
      : pair(foot, [foot ? -41 : -51, -53], [foot ? 30 : 51, -51]),
    toe: pair(foot, 1, 0.86)
  }
  // 蹬地时已经画过重音，延续同一次按住时只让手臂和压膝速度区分力度。
  const t = clamp(ms / 100)
  const ready = stride(foot * 600 + 140 + Math.min(ms, 60))
  const entering = between(ready, low, t * (1 - (hit ? 0.49 : 0.6) * (1 - t)))
  const drift = stride(foot * 600 + 140 + ms * (hit ? 0.5 : 0.77))
  entering.hands = between(drift, low, t * (0.3 + 0.7 * t)).hands
  return {...entering, roll: p.roll + 1.8 * ms}
}

function coast(ms, foot, hit) {
  const low = tuck(100, foot, hit)
  const neutral = stride(foot * 600)
  if (ms === 0) return low
  if (ms >= 200) return neutral
  const p = between(low, neutral, sweep(ms / 200))
  const spread = sin(180 * ms / 200)
  p.hands[0][0] -= (foot ? 3 : 12) * spread
  p.hands[1][0] += (foot ? 4 : 14) * spread
  p.sprout += 17 * spread
  p.roll = low.roll + 1.65 * ms
  return p
}

// 救险时先把一脚伸远承重。重音直接蹬住，轻音从内侧划半弧接住重心。
function save(ms, foot, hit) {
  if (ms >= short.at(-1)) return follow(foot)
  const open = sin(180 * clamp((ms + (hit ? 28 : 0)) / (hit ? 97 : 130)))
  const p = stride(foot * 600 + 140 * ms / short.at(-1))
  const brace = {...p, bx: 3, hip: -50 + 9 * open, lean: 6 + 9 * open,
    tilt: foot ? 4 : -6, yaw: (foot ? 35 : 23) + 8 * open, tail: -16 + 18 * open, sprout: -20 + 22 * open,
    hands: foot ? [[-76, -46 + 5 * open], [86, -77 - 6 * open]]
      : [[-79, -73 - 15 * open], [84, -57 + 9 * open]],
    feet: pair(foot, [23 + (hit ? 33 : 25) * open, 0, -16 * (1 - open)], [-33, 0, 8]),
    toe: pair(foot, 1, 0.82), expression: 'wink', pulse: beat(ms, hit)
  }
  return between(brace, p, sweep((ms - 13) / (short.at(-1) - 13)))
}

// 接住空中失败的末姿。第一幅保留歪斜的肩线和轮向，手臂再用三幅画回摆。
function contact(reason, hit) {
  switch (reason) {
    case 'spin':
      return {bx: -4, hip: -54, lean: -17, tilt: -22, tail: 11, sprout: -17, wind: 0.76,
        hands: [[-75, -108], [75, -57]], feet: [[-38, 0, -28], [25, 14, 37]], toe: [-0.76, 0.94]}
    case 'scissors':
      return {bx: -9, hip: -49, lean: 43, tilt: 23, tail: -21, sprout: -19, wind: 1.02,
        hands: [[-72, -83], [75, -48]], feet: [[12, 0, -7], [-12, 10, 45]], toe: [0.98, 0.73]}
    case 'kick':
      return {bx: -6, hip: -56, lean: hit ? -17 : -27, tilt: -22, yaw: 54, tail: 11, sprout: 16, wind: 0.86,
        hands: [[-75, hit ? -76 : -83], [73, hit ? -90 : -95]], feet: [[-21, 0, -16], [55, 28, -39]]}
    case 'dive':
      return {bx: -11, hip: hit ? -40 : -47, lean: 5, tilt: -10, yaw: 12, tail: -3, sprout: -16, wind: 1.02,
        hands: [[-68, -35], [85, -115]], feet: [[-49, 0, -20], [49, 4, -38]], toe: [0.96, 0.67]}
  }
}

// 失衡后顺着惯性摇晃，再靠摆臂找回重心。四种摔法各有自己的受力点。
function wobble(ms, reason, hit) {
  const pulse = beat(ms, hit)
  const phase = reason === 'dive' ? -90 : 0
  const sway = sin(ms * (hit ? 2 : 1.4) + phase) * (1 - ease(ms / 420))
  const swing = (hit ? 33 : 23) * sway
  const p = {...stride(0), expression: ms < 160 ? 'oops' : hit && ms === 160 ? 'blink' : 'calm',
    tail: -12 - 17 * sway, sprout: -10 - 22 * sway, nod: swing * 0.14,
    hands: [[-75, -71 + swing], [80, -73 - swing]], pulse}
  switch (reason) {
    case 'spin': {
      const turn = sweep(ms / (hit ? 118 : 144))
      const recover = ease((ms - 120) / 85)
      const lift = sin(180 * clamp((ms - 200) / 120))
      Object.assign(p, {
        lean: -9 + 17 * sway, tilt: -14 + 11 * sway, yaw: -110 + 138 * turn,
        hip: -52 + 5 * sway, toe: [ms < 240 ? -0.71 : 0.68, 0.9],
        feet: [[-37, 11 * lift, -13 - 12 * sway], [23, (18 + 9 * sway) * (1 - recover), 31 - 31 * recover]]
      })
      break
    }
    case 'scissors':
      Object.assign(p, {
        lean: (hit ? 27 : 41) + 12 * sway, tilt: 19 + 8 * sway, yaw: 69,
        hip: -49 + 6 * sway, toe: [1, 0.7], hands: [[-72, -69 + swing], [93, -42 - 0.4 * swing]],
        feet: [[14, 0, -9], [-18, 9 + 7 * sway, 39 + 10 * sway]]
      })
      break
    case 'kick':
      Object.assign(p, {
        lean: (hit ? -14 : -27) - 9 * sway, tilt: (hit ? -14 : -21) - 6 * sway, yaw: 38,
        hip: -55 + 4 * sway, hands: [[-71, -64 + swing], [52, -58 - swing]],
        feet: [[-21, 0, -18], [48, 29 + 11 * sway, -36]]
      })
      break
    case 'dive':
      Object.assign(p, {
        lean: 20 + 22 * sway, tilt: 14 + 20 * sway, yaw: 29, hip: (hit ? -39 : -46) + 4 * sway,
        hands: [[-73, -54 + swing * 0.6], [92, -56 + swing * 0.45]],
        feet: [[-49 - 6 * sway, 0, 24 * sway], [49 + 6 * sway, 0, -17 + 17 * sway]],
        toe: [0.94, 0.69]
      })
      break
  }
  if (ms < 120) Object.assign(p, between({...p, ...contact(reason, hit), nod: 0}, p, sweep(ms / 120)))
  const upright = between(p, stride(reason === 'scissors' ? 0 : 600), ease((ms - 258) / 222))
  if (ms >= 320 && ms < 440) upright.expression = 'joy'
  upright.roll = ms * 1.5
  return upright
}

module.exports = function ground(add) {
  add('g.auto', frames(30), stride)
  for (const hit of [false, true]) {
    const style = hit ? 'hit' : 'free'
    for (const foot of [0, 1]) {
      const suffix = '.' + foot + '.' + style
      add('g.push' + suffix, short, ms => push(ms, foot, hit))
      add('g.cross' + suffix, [0, 30, 62, 96, 135, 175, 215, 255, 294, 330], ms => cross(ms, foot, hit))
      add('g.crouch' + suffix, [0, 30, 65, ...frames(10).map(t => t + 100)], ms => tuck(ms, foot, hit))
      add('g.coast' + suffix, frames(6), ms => coast(ms, foot, hit))
      add('g.save' + suffix, short, ms => save(ms, foot, hit))
    }
    for (const reason of ['spin','scissors','kick','dive']) {
      add('g.wobble.' + reason + '.' + style, frames(12), ms => wobble(ms, reason, hit))
    }
  }
}

// 连续踩拍的两次变化都从自主滑行接入。发力时先让轮子走，再展开双臂，收势时指尖稍晚归位。
const beatTimes = [0, 19, 35, 51, 67, 83, 104, 137, 169, 196, 216, 236, 256, 276, 296]
function beatPose(ms, foot, flourish) {
  const neutral = stride(foot * 600)
  const end = beatTimes.at(-1)
  if (ms === 0 || ms === end) return neutral
  const side = foot ? -1 : 1
  const move = (peak, settle) => sweep(ms / peak) * sweep((end - ms) / (end - settle))
  const drive = move(88, 145)
  const arms = move(105, 173)
  const wheel = move(76, 157)
  const bob = sin(180 * clamp(ms / 92))
  const pose = flourish
    // 第四拍直起身，伸出前轮点地。近手举到耳机旁，另一只手收回腰侧。
    ? {...neutral, bx: -3, hip: -68, lean: -6 + 2 * side, tilt: -12 + 4 * side, yaw: 36 + 4 * side, nod: -2,
      tail: 14, sprout: 20, wind: 0.7, expression: 'wink',
      hands: [[-113, -188], [62 - 10 * side, -42]],
      feet: pair(foot, [46, 0, -33], [-13, 0, 0]), toe: pair(foot, 1, 0.86)}
    // 第三拍用前脚压住弧线，后脚向后上方打开。两肩随承重方向一高一低。
    : {...neutral, bx: -2, hip: -49, lean: 34, tilt: 7 + 9 * side, yaw: 37 + side * 4, nod: 3,
      tail: -35, sprout: -22, wind: 1.32, expression: 'joy',
      hands: [[-140, -81 - 20 * side], [139, -20 + 14 * side]],
      feet: pair(foot, [12, 0, 0], [-69, 31 - side, 57]), toe: pair(foot, 1, 0.94)}
  const p = between(neutral, pose, drive)
  if (flourish) p.armLimit = [144, 104]
  // 亮相时轻轻回弹，发梢比膝盖晚一些收回，避免双臂张开后定格等待。
  const settle = sin(180 * clamp((ms - 83) / 113))
  p.tilt += (flourish ? -3 : 3) * settle
  p.nod += (flourish ? 2 : -3) * settle
  p.tail -= 7 * settle
  p.hip += 6 * bob
  p.hands = between(neutral, pose, arms).hands
  p.feet = between(neutral, pose, wheel).feet
  p.pulse = beat(ms, true, 187)
  p.roll += 360 * ms / end
  return p
}

module.exports.beats = function beats(add) {
  for (const foot of [0, 1]) {
    add('g.sweep.' + foot + '.hit', beatTimes, ms => beatPose(ms, foot, false))
    add('g.flourish.' + foot + '.hit', beatTimes, ms => beatPose(ms, foot, true))
  }
}
