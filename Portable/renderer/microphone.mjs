import { ClapDetector, CustomDetector, matches } from './detection.mjs'

class ArcadeMicrophone extends AudioWorkletProcessor {
  constructor() {
    super()
    this.configure({ mode: 'clap', sensitivity: 1 })
    this.peak = this.count = 0
    this.port.onmessage = event => this.configure(event.data)
  }

  configure({ mode, sensitivity, profile }) {
    if (mode !== this.mode || profile !== this.profile) {
      this.detector = mode === 'clap' ? new ClapDetector(sampleRate) : new CustomDetector(sampleRate)
    }
    this.mode = mode
    this.profile = profile
    this.sensitivity = sensitivity
  }

  process(inputs) {
    const samples = inputs[0]?.[0]
    if (!samples) return true
    for (const value of samples) this.peak = Math.max(Math.abs(value), this.peak)
    this.count += samples.length
    if (this.count >= sampleRate / 14) {
      this.port.postMessage({ level: this.peak })
      this.peak = this.count = 0
    }
    if (this.mode === 'clap') this.detector.process(samples, this.sensitivity, () => {
      this.port.postMessage({ trigger: true })
    })
    else this.detector.process(samples, this.sensitivity, this.profile, sound => {
      if (this.mode === 'training') this.port.postMessage({ sound })
      else if (matches(this.profile, sound, this.sensitivity)) this.port.postMessage({ trigger: true })
    })
    return true
  }
}
registerProcessor('arcade-microphone', ArcadeMicrophone)
