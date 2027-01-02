import SwiftUI
#if os(iOS)
  import AudioToolbox
#endif

// A countdown. While it runs only its end counts, so sleep and background do not falsify it.
struct LabTimer: Codable, Identifiable, Equatable {
  var id = UUID()
  var name: String
  var duration = 300
  var left = 300  // while not running
  var end: Date?
  var rang = false

  var running: Bool { end != nil && !rang }
  func remaining(_ now: Date) -> Int {
    end.map { max(0, Int(ceil($0.timeIntervalSince(now)))) } ?? left
  }
  static func clock(_ s: Int) -> String { String(format: "%02d:%02d", s / 60, s % 60) }
}

// The timers of this device. The first one is the simple quick timer and always exists.
final class LabTimers: ObservableObject {
  static let shared = LabTimers()
  static let key = "NWTimer"
  @Published private(set) var list: [LabTimer] {
    didSet {
      defaults.set(try? JSONEncoder().encode(list), forKey: Self.key)
      watch()
    }
  }
  private let defaults: UserDefaults
  private let now: () -> Date
  private let sound: () -> Void
  private var wake: Timer?

  init(_ defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init, sound: @escaping () -> Void = LabTimers.chime) {
    self.defaults = defaults
    self.now = now
    self.sound = sound
    let stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([LabTimer].self, from: $0) } ?? []
    list = stored.isEmpty ? [LabTimer(name: "Timer")] : stored
    watch()
  }

  var quick: LabTimer { list[0] }
  var groups: [LabTimer] { Array(list.dropFirst()) }
  var running: Int { list.filter(\.running).count }
  var ringing: [LabTimer] { list.filter(\.rang) }
  var next: LabTimer? { list.filter(\.running).min { $0.end! < $1.end! } }

  private func change(_ id: UUID, _ edit: (inout LabTimer) -> Void) {
    if let i = list.firstIndex(where: { $0.id == id }) { edit(&list[i]) }
  }
  func start(_ id: UUID) {
    let date = now()
    change(id) {
      if $0.rang || $0.left <= 0 { $0.left = $0.duration }
      $0.rang = false
      $0.end = date.addingTimeInterval(Double($0.left))
    }
  }
  func pause(_ id: UUID) {
    let date = now()
    change(id) {
      $0.left = $0.remaining(date)
      $0.end = nil
    }
  }
  func reset(_ id: UUID) { set(id, list.first { $0.id == id }?.duration ?? 300) }
  func set(_ id: UUID, _ seconds: Int) {
    change(id) {
      $0.duration = max(1, seconds)
      $0.left = $0.duration
      $0.end = nil
      $0.rang = false
    }
  }
  func rename(_ id: UUID, _ name: String) { change(id) { $0.name = name } }
  func remove(_ id: UUID) {
    if id != quick.id { list.removeAll { $0.id == id } }
  }
  func add(_ seconds: Int, count: Int = 1) {
    var number = 1
    var fresh: [LabTimer] = []
    for _ in 0..<max(1, count) {
      while list.contains(where: { $0.name == "Gruppe \(number)" }) { number += 1 }
      let s = max(1, seconds)
      fresh.append(LabTimer(name: "Gruppe \(number)", duration: s, left: s))
      number += 1
    }
    list += fresh
  }

  // Rings once for everything that ran out, also for what ran out while the app was away.
  func check() {
    let date = now()
    var fresh = list
    for i in fresh.indices where fresh[i].running && fresh[i].end! <= date { fresh[i].rang = true }
    if fresh != list {
      list = fresh
      sound()
    }
  }
  // A repeating look at the clock: a single long timer would stand still while the Mac sleeps.
  private func watch() {
    if running == 0 {
      wake?.invalidate()
      wake = nil
    } else if wake == nil {
      let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.check() }
      RunLoop.main.add(timer, forMode: .common)
      wake = timer
    }
  }
  static func chime() {
    #if os(macOS)
      NSSound(named: "Glass")?.play()
    #else
      AudioServicesPlayAlertSound(SystemSoundID(1005))
    #endif
  }
}
