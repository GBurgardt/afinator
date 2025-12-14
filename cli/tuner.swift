import AVFoundation
import Foundation

struct Config {
  var a4Hz: Double = 440
  var okCents: Double = 5
  var minFreqHz: Double = 70
  var maxFreqHz: Double = 370
  var yinThreshold: Double = 0.15
  var minRms: Double = 0.012
  var minClarity: Double = 0.80
  var emaAlpha: Double = 0.20
  var showHz: Bool = true
  var showDebug: Bool = false
  var frameSize: AVAudioFrameCount = 2048
}

struct GuitarString {
  var name: String
  var midi: Int
}

let standardTuning: [GuitarString] = [
  .init(name: "E2", midi: 40),
  .init(name: "A2", midi: 45),
  .init(name: "D3", midi: 50),
  .init(name: "G3", midi: 55),
  .init(name: "B3", midi: 59),
  .init(name: "E4", midi: 64),
]

func midiToHz(midi: Int, a4Hz: Double) -> Double {
  return a4Hz * pow(2, Double(midi - 69) / 12.0)
}

func centsBetween(hz: Double, targetHz: Double) -> Double {
  return 1200.0 * log2(hz / targetHz)
}

func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
  return max(lo, min(hi, x))
}

final class TerminalRenderer {
  private var lastWidth: Int = 0

  func renderLine(_ line: String) {
    let padding = max(0, lastWidth - line.count)
    let padded = line + String(repeating: " ", count: padding)
    lastWidth = max(lastWidth, line.count)
    FileHandle.standardOutput.write(Data(("\r" + padded).utf8))
    fflush(stdout)
  }

  func newline() {
    FileHandle.standardOutput.write(Data("\n".utf8))
    fflush(stdout)
  }
}

struct YinResult {
  var hz: Double
  var clarity: Double
}

func yinPitch(samples: UnsafePointer<Float>, count: Int, sampleRate: Double, config: Config) -> YinResult? {
  if count < 512 { return nil }

  let minTau = max(2, Int(sampleRate / config.maxFreqHz))
  let maxTau = min(count - 2, Int(sampleRate / config.minFreqHz))
  if minTau >= maxTau { return nil }

  var difference = Array(repeating: Double(0), count: maxTau + 1)

  for tau in minTau...maxTau {
    var sum: Double = 0
    let limit = count - tau
    var i = 0
    while i < limit {
      let d = Double(samples[i] - samples[i + tau])
      sum += d * d
      i += 1
    }
    difference[tau] = sum
  }

  var cmnd = Array(repeating: Double(1), count: maxTau + 1)
  var runningSum: Double = 0
  if maxTau >= 2 {
    for tau in 1...maxTau {
      runningSum += difference[tau]
      cmnd[tau] = runningSum > 0 ? difference[tau] * Double(tau) / runningSum : 1
    }
  }

  var tauEstimate: Double? = nil
  var tau = minTau
  while tau <= maxTau {
    if cmnd[tau] < config.yinThreshold {
      var t = tau
      while t + 1 <= maxTau && cmnd[t + 1] < cmnd[t] { t += 1 }
      tauEstimate = Double(t)
      break
    }
    tau += 1
  }

  if tauEstimate == nil {
    var bestTau = minTau
    var bestVal = cmnd[minTau]
    if minTau < maxTau {
      for t in (minTau + 1)...maxTau {
        if cmnd[t] < bestVal {
          bestVal = cmnd[t]
          bestTau = t
        }
      }
    }
    tauEstimate = Double(bestTau)
  }

  guard var refinedTau = tauEstimate else { return nil }
  let tInt = Int(refinedTau.rounded())
  if tInt - 1 >= 1 && tInt + 1 <= maxTau {
    let s0 = cmnd[tInt - 1]
    let s1 = cmnd[tInt]
    let s2 = cmnd[tInt + 1]
    let denom = 2.0 * (2.0 * s1 - s2 - s0)
    if denom != 0 {
      let delta = (s2 - s0) / denom
      refinedTau = Double(tInt) + delta
    }
  }

  if refinedTau <= 0 { return nil }
  let hz = sampleRate / refinedTau

  let tClamped = max(minTau, min(maxTau, tInt))
  let cmndAt = cmnd[tClamped]
  let clarity = clamp(1.0 - cmndAt, 0, 1)

  if !hz.isFinite || hz <= 0 { return nil }
  return YinResult(hz: hz, clarity: clarity)
}

func rms(samples: UnsafePointer<Float>, count: Int) -> Double {
  var sum: Double = 0
  for i in 0..<count {
    let v = Double(samples[i])
    sum += v * v
  }
  return sqrt(sum / Double(count))
}

func formatSigned(_ x: Double, digits: Int) -> String {
  let sign = x >= 0 ? "+" : "-"
  let absVal = abs(x)
  let fmt = "%@%0.\(digits)f"
  return String(format: fmt, sign, absVal)
}

func printHelp() {
  print(
    """
    tuner — afinador de guitarra en terminal (EADGBE)

    Uso:
      tuner

    Opciones:
      --a4 <hz>        Calibración (default 440)
      --no-hz          Ocultar Hz
      --target <E2|A2|D3|G3|B3|E4>  Afinar una cuerda específica
      --debug          Mostrar claridad/RMS
      -h, --help       Ayuda
    """
  )
}

func parseArgs() -> (Config, String?) {
  var config = Config()
  var explicitTarget: String? = nil

  let args = Array(CommandLine.arguments.dropFirst())
  var i = 0
  while i < args.count {
    let arg = args[i]
    switch arg {
    case "-h", "--help":
      printHelp()
      exit(0)
    case "--a4":
      i += 1
      guard i < args.count, let hz = Double(args[i]), hz > 0 else { exit(2) }
      config.a4Hz = hz
    case "--hz":
      config.showHz = true
    case "--no-hz":
      config.showHz = false
    case "--debug":
      config.showDebug = true
    case "--target":
      i += 1
      guard i < args.count else { exit(2) }
      explicitTarget = args[i].uppercased()
    default:
      if arg.hasPrefix("--") {
        fputs("Unknown option: \(arg)\n", stderr)
        exit(2)
      }
    }
    i += 1
  }

  return (config, explicitTarget)
}

func nearestString(hz: Double, config: Config) -> (GuitarString, Double) {
  var best = standardTuning[0]
  var bestAbsCents = Double.infinity
  for s in standardTuning {
    let targetHz = midiToHz(midi: s.midi, a4Hz: config.a4Hz)
    let cents = centsBetween(hz: hz, targetHz: targetHz)
    let absCents = abs(cents)
    if absCents < bestAbsCents {
      best = s
      bestAbsCents = absCents
    }
  }
  let bestTargetHz = midiToHz(midi: best.midi, a4Hz: config.a4Hz)
  let cents = centsBetween(hz: hz, targetHz: bestTargetHz)
  return (best, cents)
}

let (config, explicitTarget) = parseArgs()
let renderer = TerminalRenderer()

let engine = AVAudioEngine()
let input = engine.inputNode
let format = input.inputFormat(forBus: 0)
let sampleRate = format.sampleRate

var targetString: GuitarString? = nil
if let t = explicitTarget {
  targetString = standardTuning.first(where: { $0.name == t })
  if targetString == nil {
    fputs("Invalid --target. Use one of: E2 A2 D3 G3 B3 E4\n", stderr)
    exit(2)
  }
}

var smoothedHz: Double? = nil
var lastPrintedAt = DispatchTime.now()
var lastDetectionAt: DispatchTime? = nil
var lastDetection: (GuitarString, Double, Double, Double, Double)? = nil // (string, cents, hz, rms, clarity)

let statusHoldNs: UInt64 = 250_000_000 // 250ms hysteresis to avoid flapping into "silencio"

func formatDetectionLine(
  string: GuitarString,
  cents: Double,
  hz: Double,
  rms: Double,
  clarity: Double,
  config: Config
) -> String {
  let isOk = abs(cents) <= config.okCents
  let arrow = isOk ? "OK" : (cents < 0 ? "↓" : "↑")
  let action = isOk ? "" : (cents < 0 ? " subí" : " bajá")

  var parts: [String] = []
  parts.append(string.name)
  parts.append(String(format: "%@c", formatSigned(cents, digits: 1)))
  parts.append(arrow)
  if config.showHz {
    parts.append(String(format: "%.2fHz", hz))
  }
  if config.showDebug {
    parts.append(String(format: "rms=%.3f", rms))
    parts.append(String(format: "cl=%.2f", clarity))
  }
  return parts.joined(separator: "  ") + action
}

let signalSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
signal(SIGINT, SIG_IGN)
signalSource.setEventHandler {
  engine.stop()
  renderer.newline()
  exit(0)
}
signalSource.resume()

input.installTap(onBus: 0, bufferSize: config.frameSize, format: format) { buffer, _ in
  guard let channelData = buffer.floatChannelData else { return }
  let ch0 = channelData[0]
  let count = Int(buffer.frameLength)

  let r = rms(samples: ch0, count: count)
  if r < config.minRms {
    let now = DispatchTime.now()
    if let lastAt = lastDetectionAt, now.uptimeNanoseconds - lastAt.uptimeNanoseconds < statusHoldNs {
      return
    }
    if now.uptimeNanoseconds - lastPrintedAt.uptimeNanoseconds > 80_000_000 {
      if let (s, cents, hz, lastRms, lastClarity) = lastDetection {
        renderer.renderLine(
          formatDetectionLine(
            string: s,
            cents: cents,
            hz: hz,
            rms: lastRms,
            clarity: lastClarity,
            config: config
          ) + "  … silencio"
        )
      } else {
        renderer.renderLine("… silencio (acercá la guitarra al mic)")
      }
      lastPrintedAt = now
    }
    return
  }

  guard let yin = yinPitch(samples: ch0, count: count, sampleRate: sampleRate, config: config) else {
    return
  }

  if yin.clarity < config.minClarity {
    let now = DispatchTime.now()
    if let lastAt = lastDetectionAt, now.uptimeNanoseconds - lastAt.uptimeNanoseconds < statusHoldNs {
      return
    }
    if now.uptimeNanoseconds - lastPrintedAt.uptimeNanoseconds > 80_000_000 {
      if let (s, cents, hz, lastRms, lastClarity) = lastDetection {
        renderer.renderLine(
          formatDetectionLine(
            string: s,
            cents: cents,
            hz: hz,
            rms: lastRms,
            clarity: lastClarity,
            config: config
          ) + "  … buscando"
        )
      } else {
        let dbg = config.showDebug ? String(format: " rms=%.3f cl=%.2f", r, yin.clarity) : ""
        renderer.renderLine("… buscando tono\(dbg)")
      }
      lastPrintedAt = now
    }
    return
  }

  smoothedHz = smoothedHz == nil ? yin.hz : (smoothedHz! * (1.0 - config.emaAlpha) + yin.hz * config.emaAlpha)
  guard let sHz = smoothedHz else { return }

  let now = DispatchTime.now()
  if now.uptimeNanoseconds - lastPrintedAt.uptimeNanoseconds < 60_000_000 { return }
  lastPrintedAt = now

  let chosen = targetString ?? nearestString(hz: sHz, config: config).0
  let chosenHz = midiToHz(midi: chosen.midi, a4Hz: config.a4Hz)
  let chosenCents = centsBetween(hz: sHz, targetHz: chosenHz)

  lastDetection = (chosen, chosenCents, sHz, r, yin.clarity)
  lastDetectionAt = now
  renderer.renderLine(
    formatDetectionLine(string: chosen, cents: chosenCents, hz: sHz, rms: r, clarity: yin.clarity, config: config)
  )
}

engine.prepare()
do {
  try engine.start()
} catch {
  fputs("Failed to start audio engine: \(error)\n", stderr)
  exit(1)
}

print("tuner: escuchando… (Ctrl+C para salir)")
RunLoop.main.run()
