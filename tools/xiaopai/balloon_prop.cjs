// 三个扎口的位置与绳索共用同一套坐标。角度以度计，气球之间保留轻微的相位差。
const { at, ink, line, oval, path, sin } = require('./draw.cjs')

function ties(t) {
  return [
    [2 * sin(t - 20), -78 + 2 * sin(t)],
    [-39 + 2 * sin(t - 114), -32 + 3 * sin(t - 53)],
    [35 + 2 * sin(t + 14), -13 + 2 * sin(t + 32)]
  ]
}

function balloon(fill, shade) {
  const edge = 'M0 1 C-6 -5 -39 -20 -44 -56 C-50 -89 -30 -111 -3 -111 C27 -113 47 -91 44 -61 Q42 -26 4 -1 L0 2'
  return path('M-3 -3 L-8 7 Q-2 5 7 8 L2 -4Z', fill, 4.4)
    + path(edge, fill)
    + path('M-35 -35 C-17 -11 27 -24 42 -74 Q46 -31 1 -1 Q-19 -12 -35 -35Z', shade)
    + line(edge, 5.6, ink, '113 7 86 6 109')
    + line('M-43 -49 Q-47 -66 -43 -78 M37 -36 L29 -24', 6.8)
    + line('M-29 -78 Q-26 -91 -13 -94', 9.8, '#fffdf7')
    + oval(-31, -64, 4.4, 5.3, '#fffdf7')
}

// 三根绳子由整人画稿分别连接到手掌，绘制在气球后面。
function prop(t) {
  const [high, left, right] = ties(t)
  return at(...high, -2 + 2 * sin(t - 72), balloon('#ff3038', '#cf1832'))
    + at(...left, -13 + 2 * sin(t - 41), balloon('#eb2439', '#ba152e'), 0.99, 1.03)
    + at(...right, 10 + 2 * sin(t - 103), balloon('#ff4439', '#dd202c'), 1.05, 1.05)
}

module.exports = { prop, ties }
