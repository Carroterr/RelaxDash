// 轮滑原稿共用的画笔。调用方指定整幅画的手脚落点，输出一帧透明底角色。
// 坐标原点在轮底，头、手、髋使用负 y 向上，鞋的第二项是正数向上的离地量。
const { at, path, line, wheel, hoodie, head, hand, ink, yellow, cream, hair, jersey, trainer, shorts: fabric,
  sin, cos, clamp, mix } = require('../draw.cjs')
const {solve, RADIUS, SPINE} = require('./rig.cjs')

const degrees = 180 / Math.PI

function skate({pose: p, legs}, i) {
  const {hip, knee, ankle, boot, wheels, angle} = legs[i]
  const leather = trainer(true)
  const shoe = at(...boot, angle, leather, p.toe[i], 1)
    + wheel(...wheels[0], RADIUS, hair, angle + p.roll)
    + wheel(...wheels[1], RADIUS, hair, angle + p.roll + 15)

  // 弯曲处留一小段圆弧。裤腿顺大腿转，最后盖上鞋口，屈膝时没有断缝。
  const before = knee.map((v, j) => mix(v, hip[j], 0.38))
  const after = knee.map((v, j) => mix(v, ankle[j], 0.47))
  const leg = `M${hip} L${before} Q${knee} ${after} L${ankle}`
  const shorts = at(...hip, Math.atan2(hip[0] - knee[0], knee[1] - hip[1]) * degrees,
    path('M-15 -7 L14 -8 L14 17 Q5 20 -14 17 L-15 5 Z', fabric, 5.1))
  return line(leg, 25) + line(leg, 15.5, cream) + shorts + shoe
}

function arm({pose: p, arms}, i) {
  const {shoulder, elbow, wrist} = arms[i]
  const angle = Math.atan2(wrist[1] - shoulder[1], wrist[0] - shoulder[0]) * degrees
  const distance = Math.hypot(wrist[0] - shoulder[0], wrist[1] - shoulder[1])
  const dx = elbow[0] - shoulder[0], dy = elbow[1] - shoulder[1]
  const along = dx * cos(angle) + dy * sin(angle)
  const bow = dy * cos(angle) - dx * sin(angle)
  // 袖管在肘部略微鼓起。卷边跟随小臂转动，手掌中心外露。
  const slope = Math.atan2(-bow, distance - along) * 0.74
  const hem = (x, y) => [distance + x * Math.cos(slope) - y * Math.sin(slope),
    x * Math.sin(slope) + y * Math.cos(slope)]
  const sleeve = path(`M-2 -9 Q${along} ${bow * 1.44 - 20} ${hem(-11,-11)}
    L${hem(-10,11)} Q${along} ${bow * 1.44 + 21} -3 10`, jersey, 4.7, ink, '26 6 137')
  const cuff = path(`M${hem(-12,-11)} Q${hem(-10,-15)} ${hem(-5,-10)}
    Q${hem(-2,1)} ${hem(-6,11)} Q${hem(-11,15)} ${hem(-12,10)}
    Q${hem(-9,0)} ${hem(-12,-11)}Z`, jersey, 3.6)
  return hand(p, i) + at(...shoulder, angle, sleeve + cuff)
}

function accent(p) {
  const u = clamp(p.pulse)
  if (!u) return ''
  const [x, lift] = p.feet[p.feet[0][0] <= p.feet[1][0] ? 0 : 1]
  return at(Math.max(x - 24, -100), -lift - 9, 0,
    path('M0 -5 Q-7 -4 -41 -14 L-50 -19 Q-28 -18 0 -9 Z', hair)
      + line('M-6 2 Q-20 1 -37 -4', 5, yellow), u, u)
}

function draw(pose) {
  const rig = solve(pose)
  const {pose: p, root, neck} = rig
  const near = p.near, far = 1 - near
  const legs = at(...root, p.lean, path('M-21 -8 L21 -8 L20 11 L-18 11 Z', ink))
    + skate(rig, far) + skate(rig, near)
  const shirt = legs + hoodie(p)
  const front = arm(rig, near)
  const face = head({...p, hx: neck[0], nod: neck[1] - p.hip + SPINE})
  // 近臂盖住领口，手在耳罩前收回。转背后发梢在前，袖口仍露在衣身外。
  const figure = shirt + (p.back ? front + face : face + front)
  return accent(p) + arm(rig, far) + figure + (p.fx || '')
}

module.exports = {draw}
