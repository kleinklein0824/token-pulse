import AVFoundation
import CoreHaptics
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var feedback: TokenPulseFeedback?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TokenPulseFeedback") {
      feedback = TokenPulseFeedback(messenger: registrar.messenger())
    }
  }
}

/// Handles `tokenpulse/feedback` calls from Dart:
/// - `playSound` {asset, volume}: AVAudioPlayer on an ambient session (mixes
///   with other audio and respects the ring/silent switch).
/// - `playHaptic` {pattern, strength}: custom Core Haptics patterns per
///   glazed-light style, with UIFeedbackGenerator fallback on unsupported
///   devices (e.g. the simulator).
private final class TokenPulseFeedback: NSObject {
  private let channel: FlutterMethodChannel
  private var players: [String: AVAudioPlayer] = [:]
  private var audioSessionConfigured = false
  private var hapticEngine: CHHapticEngine?
  private var hapticEngineRunning = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "tokenpulse/feedback", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleWillResignActive),
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    channel.setMethodCallHandler(nil)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    switch call.method {
    case "playSound":
      let asset = arguments?["asset"] as? String ?? ""
      let volume = (arguments?["volume"] as? NSNumber)?.floatValue ?? 0.6
      DispatchQueue.main.async { [weak self] in
        self?.playSound(asset: asset, volume: volume)
      }
      result(nil)
    case "playHaptic":
      let pattern = arguments?["pattern"] as? String ?? ""
      let strength = (arguments?["strength"] as? NSNumber)?.doubleValue ?? 0.8
      DispatchQueue.main.async { [weak self] in
        self?.playHaptic(pattern: pattern, strength: strength)
      }
      result(nil)
    case "prepare":
      // Warm the haptic engine so the first island tap feels immediate.
      DispatchQueue.main.async { [weak self] in
        self?.prepareHaptics()
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Sound

  private func configureAudioSessionIfNeeded() {
    guard !audioSessionConfigured else { return }
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
      try session.setActive(true)
      audioSessionConfigured = true
    } catch {
      // Keep going: AVAudioPlayer still works without an explicit session.
    }
  }

  private func playSound(asset: String, volume: Float) {
    guard !asset.isEmpty else { return }
    let key = FlutterDartProject.lookupKey(forAsset: asset)
    guard let path = Bundle.main.path(forResource: key, ofType: nil) else { return }
    configureAudioSessionIfNeeded()
    let player: AVAudioPlayer
    if let cached = players[key] {
      player = cached
    } else {
      guard let created = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) else { return }
      created.prepareToPlay()
      players[key] = created
      player = created
    }
    player.volume = max(0, min(1, volume))
    player.currentTime = 0
    player.play()
  }

  // MARK: - Haptics

  private struct Transient {
    let time: TimeInterval
    let intensity: Float
    let sharpness: Float
  }

  private struct Continuous {
    let time: TimeInterval
    let duration: TimeInterval
    let intensity: Float
    let sharpness: Float
    let attack: TimeInterval
    let decay: TimeInterval
  }

  private struct HapticSpec {
    let transients: [Transient]
    let continuous: [Continuous]
  }

  private func spec(for pattern: String) -> HapticSpec {
    switch pattern {
    case "liquid":
      // Rising droplets: three light taps over a soft bloom.
      return HapticSpec(
        transients: [
          Transient(time: 0.0, intensity: 0.55, sharpness: 0.32),
          Transient(time: 0.12, intensity: 0.42, sharpness: 0.40),
          Transient(time: 0.27, intensity: 0.30, sharpness: 0.48),
        ],
        continuous: [
          Continuous(time: 0.0, duration: 0.52, intensity: 0.32, sharpness: 0.16, attack: 0.06, decay: 0.30),
        ]
      )
    case "aurora":
      // Long airy swell with two distant glints.
      return HapticSpec(
        transients: [
          Transient(time: 0.06, intensity: 0.26, sharpness: 0.14),
          Transient(time: 0.44, intensity: 0.22, sharpness: 0.22),
        ],
        continuous: [
          Continuous(time: 0.0, duration: 0.95, intensity: 0.34, sharpness: 0.08, attack: 0.24, decay: 0.42),
        ]
      )
    case "nebula":
      // Deep, slow pressure with a late sparkle.
      return HapticSpec(
        transients: [
          Transient(time: 0.02, intensity: 0.32, sharpness: 0.10),
          Transient(time: 0.24, intensity: 0.24, sharpness: 0.12),
          Transient(time: 0.58, intensity: 0.18, sharpness: 0.24),
        ],
        continuous: [
          Continuous(time: 0.0, duration: 0.90, intensity: 0.40, sharpness: 0.05, attack: 0.16, decay: 0.48),
        ]
      )
    case "solar":
      // Warm flare: one firm tap then a bright double accent.
      return HapticSpec(
        transients: [
          Transient(time: 0.0, intensity: 0.58, sharpness: 0.42),
          Transient(time: 0.16, intensity: 0.38, sharpness: 0.55),
          Transient(time: 0.30, intensity: 0.26, sharpness: 0.62),
        ],
        continuous: [
          Continuous(time: 0.0, duration: 0.48, intensity: 0.40, sharpness: 0.26, attack: 0.035, decay: 0.30),
        ]
      )
    case "neon":
      // Two crisp pulses and a short electric tick.
      return HapticSpec(
        transients: [
          Transient(time: 0.0, intensity: 0.50, sharpness: 0.72),
          Transient(time: 0.09, intensity: 0.36, sharpness: 0.66),
          Transient(time: 0.18, intensity: 0.50, sharpness: 0.80),
        ],
        continuous: [
          Continuous(time: 0.0, duration: 0.22, intensity: 0.22, sharpness: 0.45, attack: 0.01, decay: 0.16),
        ]
      )
    case "islandClose":
      // Short collapsing tap.
      return HapticSpec(
        transients: [Transient(time: 0.0, intensity: 0.42, sharpness: 0.20)],
        continuous: [
          Continuous(time: 0.0, duration: 0.20, intensity: 0.26, sharpness: 0.10, attack: 0.015, decay: 0.15),
        ]
      )
    case "tabSwitch":
      return HapticSpec(
        transients: [Transient(time: 0.0, intensity: 0.40, sharpness: 0.55)],
        continuous: []
      )
    case "exportSuccess":
      // Two-note rising confirmation.
      return HapticSpec(
        transients: [
          Transient(time: 0.0, intensity: 0.44, sharpness: 0.34),
          Transient(time: 0.12, intensity: 0.58, sharpness: 0.44),
        ],
        continuous: [
          Continuous(time: 0.0, duration: 0.30, intensity: 0.26, sharpness: 0.18, attack: 0.02, decay: 0.20),
        ]
      )
    default:
      // islandOpen and unknown patterns: soft bloom.
      return HapticSpec(
        transients: [
          Transient(time: 0.0, intensity: 0.52, sharpness: 0.32),
          Transient(time: 0.15, intensity: 0.34, sharpness: 0.38),
        ],
        continuous: [
          Continuous(time: 0.0, duration: 0.46, intensity: 0.30, sharpness: 0.14, attack: 0.06, decay: 0.28),
        ]
      )
    }
  }

  private func makePattern(_ pattern: String, strength: Double) throws -> CHHapticPattern {
    let spec = spec(for: pattern)
    let scale = Float(max(0.0, min(1.0, strength)))
    var events: [CHHapticEvent] = []
    for transient in spec.transients {
      let parameters = [
        CHHapticEventParameter(
          parameterID: .hapticIntensity,
          value: max(0.0, min(1.0, transient.intensity * scale))
        ),
        CHHapticEventParameter(
          parameterID: .hapticSharpness,
          value: max(0.0, min(1.0, transient.sharpness))
        ),
      ]
      events.append(
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: parameters,
          relativeTime: transient.time
        )
      )
    }
    for continuous in spec.continuous {
      let parameters = [
        CHHapticEventParameter(
          parameterID: .hapticIntensity,
          value: max(0.0, min(1.0, continuous.intensity * scale))
        ),
        CHHapticEventParameter(
          parameterID: .hapticSharpness,
          value: max(0.0, min(1.0, continuous.sharpness))
        ),
        CHHapticEventParameter(parameterID: .attackTime, value: Float(continuous.attack)),
        CHHapticEventParameter(parameterID: .decayTime, value: Float(continuous.decay)),
      ]
      events.append(
        CHHapticEvent(
          eventType: .hapticContinuous,
          parameters: parameters,
          relativeTime: continuous.time,
          duration: continuous.duration
        )
      )
    }
    return try CHHapticPattern(events: events, parameters: [])
  }

  private func ensureHapticEngine() -> CHHapticEngine? {
    if let engine = hapticEngine { return engine }
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
    do {
      let engine = try CHHapticEngine()
      engine.playsHapticsOnly = true
      engine.isAutoShutdownEnabled = true
      engine.stoppedHandler = { [weak self] _ in
        DispatchQueue.main.async { self?.hapticEngineRunning = false }
      }
      engine.resetHandler = { [weak self] in
        DispatchQueue.main.async {
          self?.hapticEngineRunning = false
          self?.hapticEngine = nil
        }
      }
      hapticEngine = engine
      return engine
    } catch {
      return nil
    }
  }

  private func prepareHaptics() {
    guard let engine = ensureHapticEngine(), !hapticEngineRunning else { return }
    do {
      try engine.start()
      hapticEngineRunning = true
    } catch {
      // Retry lazily on the next playHaptic call.
    }
  }

  private func playHaptic(pattern: String, strength: Double) {
    guard let engine = ensureHapticEngine() else {
      playFallbackHaptic(pattern: pattern, strength: strength)
      return
    }
    do {
      if !hapticEngineRunning {
        try engine.start()
        hapticEngineRunning = true
      }
    } catch {
      playFallbackHaptic(pattern: pattern, strength: strength)
      return
    }
    do {
      let hapticPattern = try makePattern(pattern, strength: strength)
      let player = try engine.makePlayer(with: hapticPattern)
      try player.start(atTime: CHHapticTimeImmediate)
    } catch {
      playFallbackHaptic(pattern: pattern, strength: strength)
    }
  }

  private func playFallbackHaptic(pattern: String, strength: Double) {
    let intensity = CGFloat(max(0.0, min(1.0, strength)))
    switch pattern {
    case "tabSwitch":
      let generator = UISelectionFeedbackGenerator()
      generator.prepare()
      generator.selectionChanged()
    case "exportSuccess":
      let generator = UINotificationFeedbackGenerator()
      generator.prepare()
      generator.notificationOccurred(.success)
    case "liquid", "neon":
      let generator = UIImpactFeedbackGenerator(style: .light)
      generator.prepare()
      generator.impactOccurred(intensity: intensity)
    case "solar", "islandOpen":
      let generator = UIImpactFeedbackGenerator(style: .medium)
      generator.prepare()
      generator.impactOccurred(intensity: intensity)
    default:
      let generator = UIImpactFeedbackGenerator(style: .soft)
      generator.prepare()
      generator.impactOccurred(intensity: intensity)
    }
  }

  @objc private func handleWillResignActive() {
    hapticEngine?.stop(completionHandler: { _ in })
    hapticEngineRunning = false
    players.values.forEach { $0.stop() }
    if audioSessionConfigured {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      audioSessionConfigured = false
    }
  }
}
