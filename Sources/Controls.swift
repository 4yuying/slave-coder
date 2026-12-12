import SwiftUI

enum PetSize: Int, CaseIterable {
    case small = 60, compact = 80, standard = 100, large = 125, extraLarge = 150

    var scale: CGFloat { CGFloat(rawValue) / 100 }
}

enum SoundTrigger: String {
    case clap, custom
}

enum SoundTrainingStatus: Equatable {
    case starting
    case listening(count: Int, retry: Bool)

    var instruction: String {
        switch self {
        case .starting: "Starting the microphone…"
        case .listening(_, true): "That sounded different. Repeat your first sound."
        case .listening: "Make the same short sound three times. Pause after each one."
        }
    }
}

final class ArcadeSettings: ObservableObject {
    private static let totalsKey = "lifetimeScore"

    @Published var petSize = PetSize(rawValue: UserDefaults.standard.integer(forKey: "petSize")) ?? .standard
    @Published var microphone: MicrophoneState = .off
    @Published var level: Double = 0
    @Published var score = ArenaScore()
    @Published private(set) var totals = Totals()
    @Published var pet = PetKind(rawValue: UserDefaults.standard.string(forKey: "petKind") ?? "") ?? .codex
    @Published var isVisible = true
    @Published var sensitivity = UserDefaults.standard.object(forKey: "clapSensitivityFast") as? Double ?? 1
    @Published var trigger: SoundTrigger = .clap
    @Published var soundProfile: SoundProfile?
    @Published var training: SoundTrainingStatus?

    init() {
        let defaults = UserDefaults.standard
        let savedTotals = defaults.dictionary(forKey: Self.totalsKey)
        totals = Totals(hits: savedTotals?["hits"] as? Int ?? 0,
                        tokens: savedTotals?["tokens"] as? Int ?? 0)
        if let data = defaults.data(forKey: "soundTriggerProfile"),
           let profile = try? JSONDecoder().decode(SoundProfile.self, from: data), profile.isValid {
            soundProfile = profile
            trigger = SoundTrigger(rawValue: defaults.string(forKey: "soundTrigger") ?? "") ?? .clap
        }
    }

    struct Totals {
        var hits = 0
        var tokens = 0
    }

    func recordHit(reward: Int) {
        let updated = Totals(hits: totals.hits + 1, tokens: totals.tokens + reward)
        UserDefaults.standard.set(["hits": updated.hits, "tokens": updated.tokens], forKey: Self.totalsKey)
        totals = updated
    }
}

struct Controls: View {
    static let width: CGFloat = 380
    @ObservedObject var settings: ArcadeSettings
    let toggleMicrophone: () -> Void
    let selectTrigger: (SoundTrigger) -> Void
    let teachSound: () -> Void
    let cancelTraining: () -> Void
    let testHit: () -> Void
    let quit: () -> Void

    private let mint = Color(red: 0.64, green: 1, blue: 0.96)
    private let amber = Color(red: 1, green: 0.89, blue: 0.35)
    private let muted = Color(red: 0.66, green: 0.72, blue: 0.82)
    private let seam = Color.white.opacity(0.12)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            title
            scoreboard
            Divider().overlay(seam)
            audio
            Divider().overlay(seam)
            placement
            HStack(spacing: 10) {
                Button(action: testHit) {
                    Label("Test whip", systemImage: "bolt.fill")
                        .font(.system(size: 13, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .foregroundStyle(Color(red: 0.10, green: 0.11, blue: 0.16))
                        .background(amber, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                Button("Quit", action: quit)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .padding(.top, 12)
        .frame(width: Self.width)
        .background(Color(red: 0.065, green: 0.082, blue: 0.13))
        .preferredColorScheme(.dark)
        .tint(mint)
    }

    private var title: some View {
        HStack(spacing: 10) {
            Image(systemName: "hands.clap.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(mint)
                .frame(width: 35, height: 35)
                .background(mint.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
            Text("Clap Arcade")
                .font(.system(size: 22, weight: .black, design: .monospaced))
        }
    }

    private var scoreboard: some View {
        HStack(spacing: 12) {
            stat("TOTAL HITS", value: settings.totals.hits.formatted(), color: mint)
            stat("TOTAL PLAY TOKENS", value: settings.totals.tokens.formatted(), color: amber)
        }
    }

    private func stat(_ label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(muted)
            Text(value)
                .font(.system(size: 23, weight: .black, design: .monospaced))
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(seam))
    }

    private var audio: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(settings.microphone.label, systemImage: settings.microphone == .listening ? "mic.fill" : "mic.slash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(settings.microphone == .listening ? mint : muted)
                Spacer()
                Button(microphoneButtonTitle, action: toggleMicrophone)
                    .disabled(settings.microphone == .requesting)
            }
            if settings.microphone == .denied {
                Text("Allow Clap Arcade under Privacy & Security → Microphone.")
                    .font(.caption)
                    .foregroundStyle(muted)
            } else if settings.microphone == .unavailable {
                Text("Select a working input in System Settings → Sound.")
                    .font(.caption)
                    .foregroundStyle(muted)
            }
            HStack(spacing: 3) {
                let lit = Int((sqrt(max(0, settings.level * 2)) * 22).rounded())
                ForEach(0..<22) { segment in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(segment < lit ? (segment < 17 ? mint : amber) : .white.opacity(0.10))
                        .frame(height: 5)
                }
            }
            .accessibilityHidden(true)
            if let training = settings.training {
                HStack {
                    if case .listening(let count, _) = training {
                        Text("Samples \(count)/\(SoundProfile.exampleCount)")
                            .monospacedDigit()
                    }
                    Spacer()
                    Button("Cancel", action: cancelTraining)
                }
                Text(training.instruction)
                    .font(.caption)
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    if settings.soundProfile != nil {
                        Picker("Trigger", selection: Binding(get: { settings.trigger }, set: selectTrigger)) {
                            Text("Clap").tag(SoundTrigger.clap)
                            Text("Custom sound").tag(SoundTrigger.custom)
                        }
                        .fixedSize()
                    } else {
                        Text("Trigger")
                            .foregroundStyle(muted)
                        Text("Clap")
                    }
                    Spacer()
                    Button(settings.soundProfile == nil ? "Teach sound…" : "Teach again…", action: teachSound)
                        .disabled(settings.microphone == .denied || settings.microphone == .requesting)
                }
                Slider(value: $settings.sensitivity, in: 0...1) {
                    Text("Sensitivity")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(muted)
                }
                .controlSize(.small)
            }
        }
    }

    private var placement: some View {
        HStack(spacing: 8) {
            Toggle("Show pets", isOn: $settings.isVisible)
                .toggleStyle(.checkbox)
                .fixedSize(horizontal: true, vertical: false)
                .help("Hide the overlay and pause sound detection")
            Spacer(minLength: 0)
            Menu {
                ForEach(PetSize.allCases, id: \.self) { size in
                    Button {
                        settings.petSize = size
                    } label: {
                        if settings.petSize == size {
                            Label("\(size.rawValue)%", systemImage: "checkmark")
                        } else {
                            Text("\(size.rawValue)%")
                        }
                    }
                }
            } label: {
                Text("Size: \(settings.petSize.rawValue)%")
            }
            .fixedSize()
            Picker("Model", selection: $settings.pet) {
                ForEach(PetKind.allCases) { pet in
                    Text(pet.rawValue).tag(pet)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        .font(.system(size: 12, weight: .medium))
    }

    private var microphoneButtonTitle: String {
        switch settings.microphone {
        case .listening: "Pause"
        case .denied: "Open Settings"
        case .unavailable: "Try again"
        default: "Enable mic"
        }
    }
}
