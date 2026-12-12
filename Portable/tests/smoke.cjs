const { app, BrowserWindow } = require('electron')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const { tmpdir } = require('node:os')
const { join } = require('node:path')

const profile = fs.mkdtempSync(join(tmpdir(), 'clap-arcade-smoke-'))
app.setPath('userData', profile)
app.commandLine.appendSwitch('use-fake-device-for-media-stream')
require('../main.cjs')

const sleep = time => new Promise(resolve => setTimeout(resolve, time))
async function until(read) {
  const end = Date.now() + 12000
  while (Date.now() < end) {
    const result = await read()
    if (result) return result
    await sleep(150)
  }
  throw new Error('Clap Arcade did not reach the expected UI state')
}

async function verify() {
  await app.whenReady()
  const window = suffix => BrowserWindow.getAllWindows().find(win => win.webContents.getURL().endsWith(suffix))
  const controls = await until(() => window('controls.html'))
  const overlay = await until(() => window('overlay.html'))
  const execute = (window, source) => window.webContents.executeJavaScript(source, true)
  await until(() => execute(overlay, 'document.querySelector("canvas")?.dataset.art === "Codex"'))
  await execute(controls, `const model = document.getElementById('pet'); model.value = 'Claude';
    model.dispatchEvent(new Event('change')); document.getElementById('test').click()`)
  await until(() => execute(overlay, 'document.querySelector("canvas")?.dataset.art === "Claude"'))
  await until(() => execute(controls, 'document.getElementById("hits").textContent === "1"'))
  await execute(controls, 'document.getElementById("mic").click()')
  await until(() => execute(controls, 'document.getElementById("micStatus").textContent === "Listening"'))
  await execute(controls, 'document.getElementById("mic").click()')
  const saved = JSON.parse(fs.readFileSync(join(profile, 'settings.json'), 'utf8'))
  assert.equal(saved.pet, 'Claude')
  assert.equal(saved.hits, 1)
  assert.equal(saved.tokens, 128)
  console.log('Canvas, model selection, score persistence and microphone worklet passed.')
}

verify().then(() => app.exit(0), error => { console.error(error); app.exit(1) })
process.on('exit', () => fs.rmSync(profile, { recursive: true, force: true }))
