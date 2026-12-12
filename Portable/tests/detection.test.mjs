import assert from 'node:assert/strict'
import test from 'node:test'
import { ClapDetector, CustomDetector, matches } from '../renderer/detection.mjs'

for (const rate of [44100, 48000]) {
  const feed = (clip, callback) => {
    for (let index = 0; index < clip.length; index += 128) callback(clip.slice(index, index + 128))
  }

  test(`claps and sustained noise at ${rate} Hz`, () => {
    let seed = 4321
    const noise = () => {
      seed = (Math.imul(1664525, seed) + 1013904223) >>> 0
      return seed / 2 ** 31 - 1
    }
    const detector = new ClapDetector(rate)
    let hits = 0
    function run(frame) { detector.process(frame, 1, () => { hits++ }) }
    feed(Float32Array.from({ length: rate }, (_, index) => {
      const t = index / rate - .3
      const burst = t < 0 ? 0 : Math.exp(-(t % .10) / .007) * .20
      return noise() * (index / rate < .77 ? .0008 + burst : .0008)
    }), run)
    assert.equal(hits, 5)
    feed(Float32Array.from({ length: rate }, () => .012 * noise()), run)
    assert.equal(hits, 5)
  })

  test(`custom sounds retain shape and accept quieter inputs at ${rate} Hz`, () => {
    function tone(frequency, gain, duration = .12) {
      return Float32Array.from({ length: Math.floor(rate * .60) }, (_, index) => {
        const time = index / rate - .33
        if (time < 0 || time >= duration) return 0
        return gain * Math.min(1, time / .02, (duration - time) / .02) * Math.sin(time * 2 * Math.PI * frequency)
      })
    }
    function capture(detector, clip, profile, examples) {
      feed(clip, frame => detector.process(frame, 1, profile, value => examples.push(value)))
    }
    const samples = []
    const trainer = new CustomDetector(rate)
    for (const pitch of [1420, 1460, 1410]) capture(trainer, tone(pitch, .1), null, samples)
    assert.equal(samples.length, 3)
    const audition = []
    const detector = new CustomDetector(rate)
    capture(detector, tone(1450, .005), samples, audition)
    capture(detector, tone(2700, .1), samples, audition)
    assert.equal(audition.length, 2)
    assert.deepEqual(audition.map(sound => matches(samples, sound, 1)), [true, false])
  })
}
