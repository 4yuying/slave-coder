// Match the native detector's five-millisecond analysis windows and sensitivity curve.
export class ClapDetector {
  constructor(rate) {
    this.frame = new Float32Array(Math.round(rate * .005))
    this.firstLag = Math.max(1, Math.floor(rate * .00019))
    this.lastLag = Math.min(this.frame.length - 1, Math.floor(rate * .0014))
    this.lowCoefficient = 1 - Math.exp(-2 * Math.PI * 450 / rate)
    this.midCoefficient = 1 - Math.exp(-2 * Math.PI * 2400 / rate)
    this.index = this.energy = this.midEnergy = this.highEnergy = this.peak = this.low = this.mid = 0
    this.floor = .0012
    this.previous = this.cooldown = 0
    this.burst = null
  }

  process(samples, sensitivity, hit) {
    for (const sample of samples) {
      this.low += (sample - this.low) * this.lowCoefficient
      this.mid += (sample - this.mid) * this.midCoefficient
      this.energy += sample ** 2
      this.midEnergy += (this.mid - this.low) ** 2
      this.highEnergy += (sample - this.mid) ** 2
      this.peak = Math.max(this.peak, Math.abs(sample))
      this.frame[this.index++] = sample - this.low
      if (this.index < this.frame.length) continue
      const rms = Math.sqrt(this.energy / this.frame.length)
      const crest = this.peak / Math.max(rms, 1e-8)
      const broadband = rms > this.floor * 1.3 && this.highEnergy > this.energy * .10 &&
        this.midEnergy > this.energy * .027 && crest > 1.7 && crest < 7.5 && !this.ringing()
      if (this.evaluate(rms, broadband, sensitivity)) hit()
      this.previous = rms
      this.index = this.energy = this.midEnergy = this.highEnergy = this.peak = 0
    }
  }

  ringing() {
    for (let lag = this.firstLag; lag <= this.lastLag; lag += 2) {
      let cross = 0, before = 0, after = 0
      for (let index = lag; index < this.frame.length; index++) {
        const a = this.frame[index - lag], b = this.frame[index]
        cross += a * b
        before += a * a
        after += b * b
      }
      if (cross * cross > .55 * before * after) return true
    }
    return false
  }

  evaluate(rms, broadband, sensitivity) {
    if (this.cooldown > 0) {
      this.cooldown--
      return false
    }
    const threshold = Math.max(.047 - sensitivity * .046525, this.floor * (5.4 - sensitivity * 4.05))
    const addEnergy = burst => {
      if (!broadband || rms <= Math.max(threshold * .68, burst.loudest * .18)) return
      const energy = Math.max(0, rms ** 2 - this.floor ** 2)
      burst.windows++
      burst.energy += energy
      burst.peak = Math.max(energy, burst.peak)
    }
    if (this.burst) {
      const burst = this.burst
      burst.age++
      burst.loudest = Math.max(burst.loudest, rms)
      addEnergy(burst)
      burst.quiet = rms < Math.max(threshold, burst.loudest * .46) ? burst.quiet + 1 : 0
      if (burst.age >= 3 && burst.quiet >= 2) {
        this.burst = null
        const minimum = burst.loudest < .009 && sensitivity >= .8 ? 2 : 3
        if (burst.windows >= minimum && burst.energy >= burst.peak * 1.2) {
          this.cooldown = 4
          return true
        }
      } else if (burst.age >= 11) this.burst = null
    } else if (rms >= threshold && rms > this.previous * 1.4 && broadband) {
      this.burst = { loudest: rms, windows: 0, energy: 0, peak: 0, quiet: 0, age: 0 }
      addEnergy(this.burst)
    } else {
      this.floor += (Math.min(rms, this.floor * 2.5) - this.floor) * (rms < this.floor ? .055 : .018)
      this.floor = Math.max(.00032, this.floor)
    }
    return false
  }
}

const edges = [260, 550, 1100, 2200, 4400, 8800]
function spectrum(frame, rate) {
  const count = 2 ** Math.ceil(Math.log2(frame.length))
  const real = new Float64Array(count), imaginary = new Float64Array(count)
  for (let source = 0, target = 0; source < count; source++) {
    if (source < frame.length) real[target] = frame[source] *
      (.54 - .46 * Math.cos(2 * Math.PI * source / (frame.length - 1)))
    let bit = count >> 1
    while (target & bit) { target ^= bit; bit >>= 1 }
    target ^= bit
  }
  for (let step = 2; step <= count; step *= 2) {
    for (let offset = 0; offset < step / 2; offset++) {
      const angle = -2 * Math.PI * offset / step
      const cosine = Math.cos(angle), sine = Math.sin(angle)
      for (let index = offset; index < count; index += step) {
        const pair = index + step / 2
        const re = real[pair] * cosine - imaginary[pair] * sine
        const im = real[pair] * sine + imaginary[pair] * cosine
        real[pair] = real[index] - re
        imaginary[pair] = imaginary[index] - im
        real[index] += re
        imaginary[index] += im
      }
    }
  }

  const bands = Array(7).fill(0)
  let total = 0, strongest = 0, previous = 0, older = 0, band = 0
  for (let bin = 1; bin < count / 2; bin++) {
    const power = real[bin] ** 2 + imaginary[bin] ** 2
    while (band < edges.length && bin * rate / count >= edges[band]) band++
    bands[band] += power
    total += power
    strongest = Math.max(strongest, older + previous + power)
    older = previous
    previous = power
  }
  return total ? [...bands.map(value => value / total), Math.min(1, strongest / total)] : [...bands, 0]
}

export function distance(a, b) {
  let shape = 0
  for (let index = 0; index < 7; index++) shape += (Math.sqrt(a[index]) - Math.sqrt(b[index])) ** 2 / 2
  const tone = Math.min(1, Math.abs(a[7] - b[7]) / .30)
  const duration = Math.min(1, Math.abs(Math.log(a[8] / b[8])) / 1.7)
  const energy = Math.min(1, Math.abs(Math.log(a[9] / b[9])) / 1.3)
  return Math.sqrt(.57 * shape + .19 * tone ** 2 + .10 * duration ** 2 + .14 * energy ** 2)
}

export function matches(examples, sound, sensitivity) {
  const variation = Math.max(distance(examples[0], examples[1]), distance(examples[0], examples[2]),
    distance(examples[1], examples[2]))
  const tolerance = .12 + .075 * sensitivity + Math.min(.055, variation * .20)
  return examples.some(example => distance(example, sound) <= tolerance +
    (sound[10] < example[10] * .5 ? sensitivity * .025 : 0))
}

export class CustomDetector {
  constructor(rate) {
    this.rate = rate
    this.frame = new Float32Array(Math.round(rate * .005))
    this.floor = .0012
    this.warmup = 50
    this.index = this.energy = this.peak = this.previous = this.cooldown = 0
    this.burst = null
    this.waiting = false
  }

  process(samples, sensitivity, profile, capture) {
    for (const sample of samples) {
      this.frame[this.index++] = sample
      this.energy += sample ** 2
      this.peak = Math.max(this.peak, Math.abs(sample))
      if (this.index < this.frame.length) continue
      const rms = Math.sqrt(this.energy / this.frame.length)
      const sound = this.evaluate(rms, sensitivity, profile)
      if (sound) {
        this.cooldown = profile ? 3 : 24
        capture(sound)
      }
      this.previous = rms
      this.index = this.energy = this.peak = 0
    }
  }

  evaluate(rms, sensitivity, profile) {
    const updateFloor = (speed = .035) => {
      this.floor = Math.max(.0003, this.floor + (Math.min(rms, this.floor * 2.5) - this.floor) * speed)
    }
    if (this.warmup || this.cooldown) {
      if (this.warmup) { this.warmup--; updateFloor(.12) }
      else { this.cooldown--; updateFloor() }
      return
    }
    const reference = profile ? Math.min(...profile.map(example => example[10])) : 0
    const boost = profile ? sensitivity ** 2 : 0
    const threshold = Math.max(.002 - .0014 * boost, this.floor * (4 - 1.3 * sensitivity - .55 * boost),
      reference * (.36 - .27 * sensitivity - .0675 * boost))

    if (this.waiting) {
      this.waiting = rms >= threshold
      updateFloor()
      return
    }
    let burst = this.burst
    if (burst && rms < Math.max(.0006, this.floor * 1.9, burst.loudest * .12)) {
      if (++burst.quiet === 3) {
        this.burst = null
        const total = burst.bands.reduce((sum, value) => sum + value, 0)
        if (total) return [...burst.bands.map(value => value / total), burst.tonal / burst.energy,
          burst.frames, burst.energy / burst.loudest ** 2, burst.loudest]
      }
      return
    }
    if (!burst && !(rms >= threshold && (this.previous < threshold || rms > this.previous * 1.4) &&
      this.peak < rms * 10)) {
      updateFloor()
      return
    }
    if (!burst || rms > burst.loudest * 4) {
      burst = { frames: 0, quiet: 0, loudest: 0, energy: 0, tonal: 0, bands: Array(7).fill(0) }
    }
    const powers = spectrum(this.frame, this.rate)
    const energy = rms ** 2
    burst.frames += burst.quiet + 1
    burst.quiet = 0
    burst.loudest = Math.max(rms, burst.loudest)
    burst.energy += energy
    burst.tonal += energy * powers[7]
    for (let index = 0; index < 7; index++) burst.bands[index] += energy * powers[index]
    this.waiting = burst.frames >= 100
    this.burst = this.waiting ? null : burst
  }
}
