const { app, BrowserWindow, Menu, Tray, nativeImage, ipcMain, screen, session, protocol, net } = require('electron')
const fs = require('node:fs')
const path = require('node:path')
const { pathToFileURL } = require('node:url')

if (process.platform === 'linux' && process.env.XDG_SESSION_TYPE === 'wayland') {
  app.commandLine.appendSwitch('ozone-platform', 'x11')
}

protocol.registerSchemesAsPrivileged([{
  scheme: 'arcade', privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true }
}])

const sizes = [60, 80, 100, 125, 150]
const pets = ['Codex', 'Claude', 'Antigravity']
const defaults = { pet: 'Codex', size: 100, sensitivity: 1, custom: false, profile: null, hits: 0, tokens: 0 }
const limits = { impact: 75, gap: 25, combo: 1250 }
let options, file, controls, overlay, tray, quitting, ready
let listening = false
let pending = 0
let hitTimer
let lastHit = -Infinity
let hits = 0
let tokens = 0
let combo = 0

function save() {
  try {
    fs.writeFileSync(file + '.tmp', JSON.stringify(options))
    fs.renameSync(file + '.tmp', file)
  } catch (error) {
    console.error('Could not save Clap Arcade settings', error.message)
  }
}

function send(window, topic, payload) {
  if (window && !window.isDestroyed()) window.webContents.send(topic, payload)
}

function setup() {
  file = path.join(app.getPath('userData'), 'settings.json')
  try { options = { ...defaults, ...JSON.parse(fs.readFileSync(file, 'utf8')) } }
  catch { options = { ...defaults } }
  const webPreferences = {
    preload: path.join(__dirname, 'preload.cjs'),
    contextIsolation: true, sandbox: true, nodeIntegration: false
  }
  controls = new BrowserWindow({ width: 380, height: 417, useContentSize: true, resizable: false,
    backgroundColor: '#111521', autoHideMenuBar: true, show: false, webPreferences })
  overlay = new BrowserWindow({ width: 603, height: 351, frame: false, transparent: true,
    resizable: false, hasShadow: false, alwaysOnTop: true, skipTaskbar: true,
    show: false, webPreferences: { ...webPreferences, backgroundThrottling: false } })
  overlay.setMenu(null)
  controls.setMenu(null)
  for (const window of [controls, overlay]) {
    window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
    window.webContents.on('will-navigate', event => event.preventDefault())
  }
  const microphoneOnly = (contents, permission, audioOnly) =>
    contents === controls?.webContents && permission === 'media' && audioOnly
  session.defaultSession.setPermissionCheckHandler((contents, permission, _, details) =>
    microphoneOnly(contents, permission, details.mediaType === 'audio'))
  session.defaultSession.setPermissionRequestHandler((contents, permission, callback, details) =>
    callback(microphoneOnly(contents, permission, details.mediaTypes?.length === 1 && details.mediaTypes[0] === 'audio')))

  const root = path.join(__dirname, 'renderer')
  protocol.handle('arcade', request => {
    const url = new URL(request.url)
    const relative = decodeURIComponent(url.pathname.slice(1))
    const requested = path.resolve(root, relative)
    if (url.hostname !== 'app' || !requested.startsWith(root + path.sep)) return new Response(null, { status: 404 })
    return net.fetch(pathToFileURL(requested).href)
  })
  controls.loadURL('arcade://app/controls.html')
  overlay.loadURL('arcade://app/overlay.html')
  positionOverlay()
  overlay.once('ready-to-show', () => {
    ready = true
    visible(true)
  })
  controls.once('ready-to-show', () => controls.show())
  controls.on('close', event => {
    if (quitting) return
    event.preventDefault()
    controls.hide()
    visible(false)
  })
  overlay.on('moved', () => {
    if (!ready) return
    const [x, y] = overlay.getPosition()
    options.position = { x, y }
    save()
  })
  screen.on('display-removed', positionOverlay)
  screen.on('display-metrics-changed', positionOverlay)
  tray = new Tray(nativeImage.createFromPath(path.join(__dirname, 'renderer', 'art', 'icon.png'))
    .resize({ width: 20, height: 20 }))
  tray.setToolTip('Clap Arcade')
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: 'Show controls', click: () => controls.show() },
    { label: 'Show or hide pets', click: () => visible(!overlay.isVisible()) },
    { label: 'Quit', click: () => app.quit() }
  ]))
  tray.on('click', () => controls.show())
}

function positionOverlay() {
  const size = (sizes.includes(options.size) ? options.size : 100) / 100
  const saved = options.position
  const area = (saved ? screen.getDisplayNearestPoint(saved) : screen.getPrimaryDisplay()).workArea
  const scale = Math.min(1.3 * size, area.width / 464, area.height / 270)
  const width = Math.round(464 * scale)
  const height = Math.round(270 * scale)
  const x = Math.max(area.x, Math.min(saved?.x ?? area.x + area.width - width - 10, area.x + area.width - width))
  const y = Math.max(area.y, Math.min(saved?.y ?? area.y + area.height - height - 7, area.y + area.height - height))
  overlay.setBounds({ x, y, width, height })
}

function visible(show) {
  if (show) overlay.showInactive()
  else {
    overlay.hide()
    clearTimeout(hitTimer)
    hitTimer = undefined
    pending = 0
    listening = false
    send(controls, 'stop-mic')
  }
  send(controls, 'visibility', show)
}

function swing() {
  if (!ready || !overlay.isVisible()) return
  pending = Math.min(pending + 1, 12)
  if (!hitTimer) play()
}

function play() {
  if (pending === 0) {
    hitTimer = undefined
    return
  }
  pending--
  send(overlay, 'swing')
  hitTimer = setTimeout(() => {
    const now = performance.now()
    combo = now - lastHit <= limits.combo ? Math.min(combo + 1, 5) : 1
    lastHit = now
    const reward = 128 * combo
    hits++
    tokens += reward
    options.hits++
    options.tokens += reward
    save()
    send(controls, 'total', { hits: options.hits, tokens: options.tokens })
    send(overlay, 'impact', { hits, tokens, reward, combo, date: Date.now() })
    hitTimer = setTimeout(play, limits.gap)
  }, limits.impact)
}

ipcMain.handle('initial', event => {
  if (![controls?.webContents, overlay?.webContents].includes(event.sender)) return null
  return { ...options, visible: !ready || overlay.isVisible(), listening }
})
ipcMain.on('control', (event, name, value) => {
  if (event.sender !== controls?.webContents) return
  switch (name) {
    case 'quit': app.quit(); return
    case 'test': visible(true); swing(); return
    case 'trigger': if (listening) swing(); return
    case 'visible': visible(value === true); return
    case 'listening':
      listening = value === true
      if (listening) visible(true)
      send(overlay, 'listening', listening)
      return
    case 'pet':
      if (!pets.includes(value)) return
      options.pet = value
      send(overlay, 'pet', value)
      break
    case 'size':
      if (!sizes.includes(value)) return
      options.size = value
      positionOverlay()
      break
    case 'sensitivity':
      if (!Number.isFinite(value) || value < 0 || value > 1) return
      options.sensitivity = value
      break
    case 'custom': options.custom = Boolean(value && options.profile); break
    case 'profile':
      if (!Array.isArray(value) || value.length !== 3 || !value.every(example =>
        Array.isArray(example) && example.length === 11 && example.every(Number.isFinite))) return
      options.profile = value
      options.custom = true
      break
    default: return
  }
  save()
})

if (!app.requestSingleInstanceLock()) app.quit()
else {
  app.on('second-instance', () => controls?.show())
  app.on('before-quit', () => { quitting = true })
  app.whenReady().then(setup).catch(error => { console.error(error); app.quit() })
}
