// 使用与导出器相同的全部原画，检查投影骨长、轮底接触、承重和地面动作的交接位置。
// 运行 node tools/xiaopai/skating/check_rig.cjs，无需 Godot、sharp 或已生成的图集。
const {strict: assert} = require('node:assert')
const {solve, RADIUS} = require('./rig.cjs')
const {clips} = require('./clips.cjs')
const distance = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])
let label = '', count = 0, ground = 0, seams = 0
let shortest = Infinity, longest = 0, maxSwing = 0, maxSpeed = 0

function equal(actual, target) {
  assert(Math.abs(actual - target) < 1e-6, `${label}，实际 ${actual}，预期 ${target}`)
}

function chain(a, joint, b, lengths) {
  assert(lengths.every(n => n > 0), `${label}，投影骨长必须为正`)
  equal(distance(a, joint), lengths[0])
  equal(distance(joint, b), lengths[1])
}

// 握拳或转身时，肩腕直线可以缩短，两段骨长仍须稳定。比较相邻帧的骨向，防止翻肘。
function checkArm(arm, previous, elapsed, hip) {
  const {shoulder, elbow, wrist, lengths} = arm
  const span = lengths[0] + lengths[1]
  shortest = Math.min(shortest, span)
  longest = Math.max(longest, span)
  assert(span >= 38 && span <= 42, `${label}，两段臂长合计 ${span} 超出短臂范围`)
  assert(distance(shoulder, wrist) <= 43, `${label}，手掌超出肩部活动范围`)
  assert(wrist[1] <= hip, `${label}，掌心垂到髋以下`)
  if (!previous) return
  for (const [a, b] of [['shoulder', 'elbow'], ['elbow', 'wrist']]) {
    const dot = (arm[b][0] - arm[a][0]) * (previous[b][0] - previous[a][0])
      + (arm[b][1] - arm[a][1]) * (previous[b][1] - previous[a][1])
    assert(dot >= 0, `${label}，${a} 到 ${b} 在相邻两帧间反向`)
  }
  const travel = distance(previous.wrist, wrist)
  maxSwing = Math.max(maxSwing, travel)
  maxSpeed = Math.max(maxSpeed, travel / elapsed)
}

for (const {id, frames} of clips.values()) {
  const onFloor = id.startsWith('g.')
  let previous
  for (const frame of frames) {
    label = `${id} @ ${frame.ms}ms`
    const source = structuredClone(frame.pose)
    const {pose, root, chest, neck, arms, legs} = solve(frame.pose)
    assert.deepEqual(frame.pose, source, `${label}，求解时改写了输入姿态`)
    equal(distance(root, chest), 31)
    assert(neck.every(Number.isFinite), `${label}，头部坐标无效`)
    assert.equal(!!pose.airborne, !onFloor, label)
    assert.equal(arms.length, 2, label)
    assert.equal(legs.length, 2, label)
    for (const [i, arm] of arms.entries()) {
      chain(arm.shoulder, arm.elbow, arm.wrist, arm.lengths)
      equal(distance(arm.wrist, pose.hands[i]), 0)
      checkArm(arm, previous?.arms[i], previous ? frame.ms - previous.ms : 0, pose.hip)
    }
    previous = {arms, ms: frame.ms}
    for (const [i, leg] of legs.entries()) {
      chain(leg.hip, leg.knee, leg.ankle, leg.lengths)
      equal(distance(leg.ankle, leg.boot), 16)
      const bottom = Math.max(...leg.wheels.map(p => p[1])) + RADIUS
      equal(bottom, -pose.feet[i][1])
      equal(leg.contact[1], bottom)
      assert(leg.load >= 0 && leg.load <= 1, `${label}，无效的单腿承重`)
      if (leg.load > 0) equal(bottom, 0)
    }
    equal(legs[0].load + legs[1].load, onFloor ? 1 : 0)
    if (onFloor) {
      equal(Math.max(...legs.map(leg => leg.contact[1])), 0)
      ground++
    }
    count++
  }
}

// 不同力度、不同先行脚都应能从同一幅画继续。交叉或余速完成后回到对应的自主步相。
function join(a, b) {
  assert.deepEqual(solve(a.pose), solve(b.pose), `${label}，交接帧的姿态不一致`)
  seams++
}

// 在常规步频下短按后松开。检查切回滑行、交叉或余速时的手腕位置，
// 防止压低的上一张画把手甩到背后，松开后又在一帧内穿过整个身体。
let maxTravel = 0
function at(frames, ms) {
  return solve(frames.findLast(f => f.ms <= ms).pose)
}
function checkRelease(before, after, ms) {
  for (const i of [0, 1]) {
    const travel = distance(before.arms[i].wrist, after.arms[i].wrist)
    maxTravel = Math.max(maxTravel, travel)
    assert(travel < 28, `${label}，${ms} 毫秒松开时手腕 ${i} 跳过一个手掌的宽度`)
  }
}

for (const foot of [0, 1]) {
  for (const style of ['hit', 'free']) {
    label = `${foot}.${style}`
    const framesOf = kind => clips.get(`g.${kind}.${label}`).frames
    const glide = clips.get('g.auto').frames
    const neutral = glide.find(f => f.ms === foot * 600)
    const crouch = framesOf('crouch'), coast = framesOf('coast')
    join(framesOf('push').at(-1), crouch[0])
    join(framesOf('save').at(-1), crouch[0])
    join(crouch.find(f => f.ms === 100), coast[0])
    join(framesOf('cross').at(-1), neutral)
    join(coast.at(-1), neutral)
    if (style === 'hit') {
      for (const kind of ['sweep', 'flourish']) {
        const beat = framesOf(kind)
        join(beat[0], neutral)
        join(beat.at(-1), neutral)
        assert.equal(beat.at(-1).ms + beat.at(-1).duration, 320)
        const {pose, arms} = at(beat, 110)
        if (kind === 'sweep') {
          assert(pose.feet[1 - foot][1] > 25 && arms[1].wrist[0] - arms[0].wrist[0] > 90,
            `交替脚 ${foot}，侧滑需要抬起后脚并展开双臂`)
        } else {
          assert(arms[0].wrist[1] < arms[0].shoulder[1] - 20 && pose.feet[foot][2] < -25,
            `交替脚 ${foot}，亮相时手掌应举过肩膀，鞋尖上翘`)
        }
      }
    }
    for (let ms = 140; ms < 220; ms++) {
      const held = at(crouch, ms - 140)
      checkRelease(held, at(glide, foot * 600 + ms), ms)
      checkRelease(held, at(framesOf('cross'), ms), ms)
    }
    for (const ms of [220, ...crouch.filter(f => f.ms >= 100).map(f => 140 + f.ms)]) {
      checkRelease(at(crouch, ms - 140), at(coast, 0), ms)
    }
  }
}
console.log(`骨架检查通过。${clips.size} 条序列，${count} 帧，${ground} 帧地面支撑，${seams} 处交接。`)
console.log(`两段臂长合计 ${shortest.toFixed(2)}～${longest.toFixed(2)}。相邻帧腕移最大 ${maxSwing.toFixed(2)}，最高速度 ${maxSpeed.toFixed(2)} 画稿单位/毫秒。`)
console.log(`常规步频下松手，手腕最大位移为 ${maxTravel.toFixed(2)} 个画稿单位。`)
