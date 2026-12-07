document.documentElement.dataset.theme = location.hash.includes('light') ? 'light' : 'dark'
if (location.hash.includes('linux')) document.documentElement.dataset.skin = 'linux'

const TODAY = new Date(2026, 11, 7)
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
const INITIALS = ['M', 'T', 'W', 'T', 'F', 'S', 'S']

let seed = 7
const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647)
const key = d => `${d.getFullYear()}-${d.getMonth() + 1}-${d.getDate()}`
const COUNTS = {}
const UNREAD = {}
const NEEDS = {}
;(function fill() {
  const start = new Date(2026, 0, 12)
  for (let d = new Date(start); d <= TODAY; d.setDate(d.getDate() + 1)) {
    const dow = d.getDay()
    const m = d.getMonth()
    let base = dow === 0 || dow === 6 ? 0.8 : 4.2
    if (m === 6 && d.getDate() > 4 && d.getDate() < 26) base = 0.15
    if (m >= 8) base *= 1.45
    if (m === 9 && d.getDate() >= 12 && d.getDate() <= 16) base *= 2.4
    if (m === 10 && d.getDate() >= 20) base *= 1.3
    const r = rnd()
    let n = r < 0.18 && base < 2 ? 0 : Math.max(0, Math.round(base * (0.35 + rnd() * 1.3)))
    if (dow === 0 && rnd() < 0.55) n = 0
    if (n > 0) COUNTS[key(d)] = n
  }
  COUNTS['2026-11-23'] = 6
  COUNTS['2026-11-24'] = 4
  COUNTS['2026-12-7'] = 5
  COUNTS['2026-12-6'] = 1
  COUNTS['2026-12-5'] = 0
  UNREAD['2026-12-7'] = 3
  UNREAD['2026-12-4'] = 1
  UNREAD['2026-11-23'] = 2
  UNREAD['2026-11-27'] = 1
  NEEDS['2026-12-7'] = 1
  NEEDS['2026-11-29'] = 1
})()

const nonzero = Object.values(COUNTS).filter(n => n > 0).sort((a, b) => a - b)
const q = p => nonzero[Math.min(nonzero.length - 1, Math.floor(p * nonzero.length))]
const CUTS = [q(0.25), q(0.5), q(0.75)]
function level(n) {
  if (!n) return 0
  if (n <= CUTS[0]) return 1
  if (n <= CUTS[1]) return 2
  if (n <= CUTS[2]) return 3
  return 4
}
const count = (y, m, d) => COUNTS[`${y}-${m + 1}-${d}`] || 0

function monthCells(y, m) {
  const first = new Date(y, m, 1)
  const lead = (first.getDay() + 6) % 7
  const days = new Date(y, m + 1, 0).getDate()
  const cells = []
  for (let i = 0; i < 42; i++) {
    const date = new Date(y, m, 1 - lead + i)
    cells.push({ date, inMonth: date.getMonth() === m })
  }
  const rows = Math.ceil((lead + days) / 7)
  return { cells: cells.slice(0, rows * 7), rows }
}

function monthGrid(y, m, opts = {}) {
  const { cells } = monthCells(y, m)
  const sel = opts.selected
  const html = cells.map(({ date, inMonth }) => {
    const k = key(date)
    const n = COUNTS[k] || 0
    const lv = inMonth ? level(n) : 0
    const future = date > TODAY
    const isToday = key(date) === key(TODAY)
    const isSel = inMonth && sel && date.getDate() === sel
    const mark = !inMonth || future ? '' : NEEDS[k] ? 'needs' : UNREAD[k] ? 'unread' : ''
    const cls = ['d', `l${lv}`, inMonth ? '' : 'out', future ? 'future' : '', isToday ? 'today' : '', isSel ? 'sel' : '', opts.press === date.getDate() && inMonth ? 'press' : ''].join(' ')
    return `<div class="${cls}"><span class="n">${date.getDate()}</span>${mark ? `<i class="mk ${mark}"></i>` : ''}</div>`
  }).join('')
  return `<div class="grid">${html}</div>`
}

function weekdayRow() {
  return `<div class="wk">${INITIALS.map(c => `<span>${c}</span>`).join('')}</div>`
}

function miniMonth(y, m, opts = {}) {
  const { cells } = monthCells(y, m)
  let total = 0
  const sq = cells.map(({ date, inMonth }) => {
    if (!inMonth) return '<i class="s void"></i>'
    const n = COUNTS[key(date)] || 0
    total += n
    const future = date > TODAY
    const isToday = key(date) === key(TODAY)
    return `<i class="s l${level(n)} ${future ? 'future' : ''} ${isToday ? 'today' : ''}"></i>`
  }).join('')
  const name = opts.short ? MONTHS[m].slice(0, 3) : MONTHS[m]
  const future = new Date(y, m, 1) > TODAY
  return `<div class="mini ${opts.cls || ''} ${future ? 'futurem' : ''}"><div class="mh"><span class="mn">${name}</span>${total && !future ? `<span class="mc">${total}</span>` : ''}</div><div class="sq">${sq}</div></div>`
}

function yearStats(y) {
  let chats = 0, days = 0, best = null, run = 0, longest = 0
  for (let d = new Date(y, 0, 1); d <= TODAY && d.getFullYear() === y; d.setDate(d.getDate() + 1)) {
    const n = COUNTS[key(d)] || 0
    chats += n
    if (n) { days++; run++; longest = Math.max(longest, run) } else run = 0
    if (!best || n > best.n) best = { n, date: new Date(d) }
  }
  return { chats, days, best, longest }
}

const S = (d, w = 14, sw = 1.6) => `<svg viewBox="0 0 16 16" width="${w}" height="${w}" fill="none" stroke="currentColor" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`
const ICON = {
  back: S('<path d="M10.5 2.5 5 8l5.5 5.5"/>', 18, 2),
  left: S('<path d="M10 3 5 8l5 5"/>', 15, 2),
  right: S('<path d="M6 3l5 5-5 5"/>', 15, 2),
  down: S('<path d="M4 6l4 4 4-4"/>', 12, 2),
  cal: S('<rect x="2" y="3" width="12" height="11" rx="2.2"/><path d="M2 6.6h12M5.2 1.6v2.6M10.8 1.6v2.6"/>', 16, 1.5),
  calsm: S('<rect x="2" y="3" width="12" height="11" rx="2.2"/><path d="M2 6.6h12M5.2 1.6v2.6M10.8 1.6v2.6"/>', 13, 1.6),
  list: S('<path d="M5.5 4h8.5M5.5 8h8.5M5.5 12h8.5"/><circle cx="2.4" cy="4" r=".8" fill="currentColor"/><circle cx="2.4" cy="8" r=".8" fill="currentColor"/><circle cx="2.4" cy="12" r=".8" fill="currentColor"/>', 16, 1.5),
  funnel: S('<circle cx="8" cy="8" r="6.6"/><path d="M4.8 6h6.4M5.9 8.2h4.2M7 10.4h2"/>', 18, 1.4),
  select: S('<circle cx="3.6" cy="4.4" r="2"/><path d="M2.7 4.4l.7.7 1.2-1.3"/><circle cx="3.6" cy="11.6" r="2"/><path d="M7.5 4.4H14M7.5 11.6H14"/>', 18, 1.4),
  compose: S('<path d="M13 8.6V13a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h4.4"/><path d="M11.6 1.8l2.6 2.6L8 10.6l-3.2.6.6-3.2z"/>', 18, 1.4),
  bookmark: S('<path d="M4.2 2.4h7.6v11.2L8 10.9l-3.8 2.7z"/>', 18, 1.4),
  search: S('<circle cx="7" cy="7" r="4.6"/><path d="M10.4 10.4l3.6 3.6"/>', 16, 1.7),
  envelope: S('<rect x="1.8" y="3.6" width="12.4" height="9" rx="1.6"/><path d="M2.4 4.6 8 8.8l5.6-4.2"/>', 15, 1.4),
  checklist: S('<circle cx="3.6" cy="4.4" r="2"/><path d="M2.7 4.4l.7.7 1.2-1.3"/><circle cx="3.6" cy="11.6" r="2"/><path d="M7.5 4.4H14M7.5 11.6H14"/>', 15, 1.4),
  copy: S('<rect x="5" y="5" width="9" height="9" rx="1.6"/><path d="M11 5V3.2A1.2 1.2 0 0 0 9.8 2H3.2A1.2 1.2 0 0 0 2 3.2v6.6A1.2 1.2 0 0 0 3.2 11H5"/>', 15, 1.4),
  open: S('<path d="M9.5 2.5h4v4M13.5 2.5 8 8M12 9.5V13a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1h3.5"/>', 15, 1.4),
  pin: S('<path d="M5.4 2.2h5.2l-.7 4.1 2.1 2.3H4l2.1-2.3z"/><path d="M8 8.8v5"/>', 15, 1.4),
  archive: S('<rect x="2" y="3" width="12" height="3.2" rx=".8"/><path d="M3.2 6.2v6.4h9.6V6.2M6.4 9h3.2"/>', 15, 1.4),
  star: S('<path d="M8 2.2l1.7 3.6 3.9.5-2.9 2.7.8 3.9L8 11 4.5 12.9l.8-3.9L2.4 6.3l3.9-.5z"/>', 15, 1.4),
  bolt: S('<path d="M9 1.8 3.6 9h4l-1 5.2L12.4 7h-4z"/>', 15, 1.4),
  ellipsis: S('<circle cx="3.6" cy="8" r=".9" fill="currentColor"/><circle cx="8" cy="8" r=".9" fill="currentColor"/><circle cx="12.4" cy="8" r=".9" fill="currentColor"/>', 16),
}

function rainbow(word) {
  const n = word.length
  const light = document.documentElement.dataset.theme === 'light' ? '78% 42%' : '88% 66%'
  return [...word].map((c, i) => `<span style="color:hsl(${Math.round(i * 300 / (n - 1))} ${light})">${c}</span>`).join('')
}
function chip(m, e) {
  const hue = { Opus: 'var(--opus)', Fable: 'var(--fable)', Sonnet: 'var(--sonnet)' }[m] || 'var(--ink2)'
  const heat = { xhigh: 'var(--hot)', high: 'var(--warm)', medium: 'var(--ink2)' }[e]
  const effort = e === 'ultracode' ? rainbow(e) : `<span style="color:${heat}">${e}</span>`
  return `<span class="chip"><span style="color:${hue}">${m}</span> ${effort}</span>`
}

const DAY_ROWS = [
  { t: 'Storyboard for the 30s ad', proj: 'pulse-ios', host: 'studio', m: 'Opus', e: 'ultracode', at: '17:42', unread: true, said: 'Six shots, each held under the beat; the phone enters on shot three and stays to the end.' },
  { t: 'Pitch deck for the seed round', proj: 'acme-web', host: 'workshop', m: 'Fable', e: 'high', at: '14:05', unread: true, said: 'Twelve slides, the traction chart moved up front and the ask on its own page.' },
  { t: 'Refactor the auth middleware', proj: 'acme-api', host: 'studio', m: 'Opus', e: 'xhigh', at: '11:40' },
  { t: 'Shot list for the music video', proj: 'pulse-ios', host: 'studio', m: 'Opus', e: 'high', at: '10:16', began: true },
  { t: 'Debug the flaky CI test', proj: 'pulse-server', host: 'studio', m: 'Opus', e: 'ultracode', at: '09:12' },
  { t: 'Name ideas for the coffee brand', proj: 'scratch', host: 'workshop', m: 'Sonnet', e: 'medium', at: '08:30' },
]
