const { initial, on } = window.arcade
const canvas = document.getElementById('arena')
const context = canvas.getContext('2d')
const motion = matchMedia('(prefers-reduced-motion: reduce)')
const number = new Intl.NumberFormat()
const compact = new Intl.NumberFormat(undefined, { notation: 'compact', minimumFractionDigits: 1, maximumFractionDigits: 1 })
const clock = new Intl.DateTimeFormat(undefined, { hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' })
let state = await initial()
let sheets = []
let scene = 'idle'
let started = -Infinity
let impacted = -Infinity
let score = { hits: 0, tokens: 0 }
let rewards = []
let assetRequest = 0

async function loadArt() {
  const request = ++assetRequest
  const kind = motion.matches ? 'reduced' : 'hit'
  const paths = [`${state.pet}-idle-0.png`, ...[0, 1, 2].map(index => `${state.pet}-${kind}-${index}.png`)]
  const loaded = await Promise.all(paths.map(async name => {
    const image = new Image()
    image.src = 'art/' + name
    await image.decode()
    return image
  }))
  if (request === assetRequest) {
    sheets = loaded
    canvas.dataset.art = state.pet
  }
}

function label(text, left, y, width, color, align = 'left', weight = 900, fontSize = 10) {
  const font = size => `${weight} ${size}px ui-monospace, Consolas, monospace`
  context.font = font(fontSize)
  const size = fontSize * Math.min(1, width / Math.max(1, context.measureText(text).width))
  context.font = font(size)
  context.fillStyle = color
  context.textAlign = align
  context.fillText(text, align === 'right' ? left + width : left, y)
}

function ticker(now) {
  const fresh = now - impacted < 2240
  rewards = rewards.filter(event => now - event.at < 1000)
  const rate = rewards.reduce((total, event) => total + event.reward, 0)
  context.beginPath()
  context.roundRect(20, 239, 424, 24, 5)
  context.fillStyle = '#10192beb'
  context.fill()
  context.strokeStyle = fresh ? '#85e8ff76' : '#d6eeff3d'
  context.stroke()
  context.fillStyle = state.listening ? '#85e8ff' : '#64738c'
  context.fillRect(29, 249, 4, 4)
  for (const x of [106, 212, 318]) {
    context.fillStyle = '#d6eeff33'
    context.fillRect(x, 245, 1, 12)
  }
  label(`${number.format(score.hits)} ${score.hits === 1 ? 'HIT' : 'HITS'}`, 40, 254, 58, '#d6eeff')
  label(`${score.tokens >= 1000 ? compact.format(score.tokens) : number.format(score.tokens)} TOKENS`,
    116, 254, 86, fresh ? '#ffe359' : '#d6eeff')
  label(`LAST ${score.date ? clock.format(score.date) : '—'}`, 222, 254, 86, '#a7bed2', 'left', 500)
  const color = rate >= 2000 ? '#ff747d' : rate >= 1000 ? '#ffdc66' : '#80edae'
  if (rate >= 1000) {
    context.fillStyle = color
    context.beginPath()
    const points = rate >= 2000 ? [[5, 0], [10, 11], [0, 11]] : [[6, -1], [1, 6], [5, 6], [4, 12], [10, 4], [6, 4]]
    points.forEach(([x, y], index) => index ? context.lineTo(325 + x, 245 + y) : context.moveTo(325 + x, 245 + y))
    context.fill()
    if (rate >= 2000) {
      context.fillStyle = '#10192b'
      context.fillRect(329.5, 248, 1, 4)
      context.fillRect(329.5, 253, 1, 1)
    }
  }
  label(`${number.format(rate)} TOKENS/S`, rate >= 1000 ? 340 : 325, 254, rate >= 1000 ? 89 : 104, color, 'right')
  if (fresh) {
    const text = `+${score.reward}${score.combo > 1 ? ' ×' + score.combo : ' TOKENS'}`
    const width = text.length * 5.5 + 12
    const left = 236 - width / 2
    context.beginPath()
    context.roundRect(left, 207, width, 15, 6)
    context.fillStyle = '#10192bed'
    context.fill()
    context.strokeStyle = '#ffe35980'
    context.stroke()
    label(text, left + 6, 217.5, width - 12, '#ffe359', 'left', 900, 9)
  }
}

function paint(now) {
  context.clearRect(0, 0, 464, 270)
  const age = Math.max(0, now - started)
  const active = age < 2400 && scene === 'hit'
  const index = active ? Math.min(71, Math.floor(age * .03)) : motion.matches ? 0 : Math.floor(now * .006) % 24
  const sheet = sheets[active ? 1 + Math.floor(index / 24) : 0]
  if (sheet) {
    const cell = index % 24
    context.drawImage(sheet, cell % 6 * 464, Math.floor(cell / 6) * 270, 464, 270, 0, 0, 464, 270)
  }
  ticker(now)
  requestAnimationFrame(paint)
}

on('pet', pet => { state.pet = pet; loadArt().catch(console.error) })
on('listening', value => { state.listening = value })
on('swing', () => { scene = 'hit'; started = performance.now() })
on('impact', value => {
  impacted = performance.now()
  rewards.push({ at: impacted, reward: value.reward })
  score = value
})
motion.addEventListener('change', () => loadArt().catch(console.error))
await loadArt()
requestAnimationFrame(paint)
