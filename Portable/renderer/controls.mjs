import { distance } from './detection.mjs'

const byId = id => document.getElementById(id)
const { control, on, initial } = window.arcade
const state = await initial()
let stream, context, processor, requesting = false, training = null, generation = 0
let lastKey = -Infinity
document.addEventListener('keydown', () => { lastKey = performance.now() })
document.addEventListener('keyup', () => { lastKey = performance.now() })

function configure() {
  processor?.port.postMessage({
    mode: training ? 'training' : state.custom ? 'custom' : 'clap',
    sensitivity: training ? 1 : state.sensitivity,
    profile: !training && state.custom ? state.profile : null
  })
}

function updateTraining() {
  byId('training').hidden = !training
  byId('triggerControls').hidden = Boolean(training)
  byId('teach').textContent = state.profile ? 'Teach again…' : 'Teach sound…'
  byId('trigger').options[1].disabled = !state.profile
  byId('trigger').value = state.custom ? 'custom' : 'clap'
  byId('samples').textContent = `Samples ${training?.length ?? 0}/3`
  byId('instruction').textContent = 'Make the same short sound three times. Pause after each one.'
}

function releaseAudio() {
  stream?.getTracks().forEach(track => track.stop())
  if (context?.state !== 'closed') context?.close()
  stream = context = processor = undefined
}

function stop() {
  generation++
  releaseAudio()
  training = null
  requesting = false
  control('listening', false)
  byId('mic').disabled = false
  byId('mic').textContent = 'Enable mic'
  byId('micStatus').textContent = 'Mic off'
  byId('level').value = 0
  updateTraining()
}

async function start() {
  if (stream || requesting) return
  requesting = true
  const request = ++generation
  byId('mic').disabled = true
  byId('micStatus').textContent = 'Waiting for permission'
  try {
    const input = await navigator.mediaDevices.getUserMedia({
      audio: { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false }
    })
    if (request !== generation) {
      input.getTracks().forEach(track => track.stop())
      return
    }
    stream = input
    context = new AudioContext()
    await context.audioWorklet.addModule('microphone.mjs')
    if (request !== generation) return
    processor = new AudioWorkletNode(context, 'arcade-microphone')
    processor.port.onmessage = event => {
      if (request !== generation) return
      const { level, trigger, sound } = event.data
      if (level !== undefined) byId('level').value = Math.min(1, Math.sqrt(level * 2))
      if (trigger && !training && (state.custom || performance.now() - lastKey > 85)) control('trigger')
      if (sound && training) train(sound)
    }
    context.createMediaStreamSource(stream).connect(processor).connect(context.destination)
    stream.getAudioTracks().forEach(track => track.addEventListener('ended', stop, { once: true }))
    configure()
    await context.resume()
    if (request !== generation) return
    byId('micStatus').textContent = 'Listening'
    byId('mic').textContent = 'Pause'
    control('listening', true)
  } catch (error) {
    if (request !== generation) return
    console.error(error)
    stop()
    byId('micStatus').textContent = error.name === 'NotAllowedError' ? 'Microphone access is off' : 'Microphone unavailable'
  } finally {
    if (request === generation) {
      requesting = false
      byId('mic').disabled = false
    }
  }
}

function train(sound) {
  if (training.some(example => distance(example, sound) > .44)) {
    byId('instruction').textContent = 'That sounded different. Repeat your first sound.'
    return
  }
  training.push(sound)
  if (training.length === 3) {
    state.profile = training
    state.custom = true
    control('profile', training)
    training = null
    configure()
  }
  updateTraining()
}

function totals(score) {
  byId('hits').textContent = score.hits.toLocaleString()
  byId('tokens').textContent = score.tokens.toLocaleString()
}

on('total', totals)
on('visibility', value => { byId('visible').checked = value })
on('stop-mic', stop)
byId('mic').onclick = () => stream ? stop() : start()
byId('teach').onclick = () => { training = []; updateTraining(); stream ? configure() : start() }
byId('cancel').onclick = () => { training = null; updateTraining(); requesting ? stop() : configure() }
byId('trigger').onchange = ({ target }) => { state.custom = target.value === 'custom'; configure(); control('custom', state.custom) }
byId('sensitivity').oninput = ({ target }) => { state.sensitivity = +target.value; configure(); control('sensitivity', state.sensitivity) }
byId('visible').onchange = ({ target }) => control('visible', target.checked)
byId('size').onchange = ({ target }) => control('size', +target.value)
byId('pet').onchange = ({ target }) => control('pet', target.value)
byId('test').onclick = () => control('test')
byId('quit').onclick = () => control('quit')

byId('size').value = state.size
byId('pet').value = state.pet
byId('visible').checked = state.visible
byId('sensitivity').value = state.sensitivity
totals(state)
updateTraining()
