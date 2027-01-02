import Foundation

func timerTests() {
  let name = "InkadiumTimerTests"
  let defaults = UserDefaults(suiteName: name)!
  defaults.removePersistentDomain(forName: name)
  defer { defaults.removePersistentDomain(forName: name) }
  var now = Date(timeIntervalSince1970: 1000)
  var rings = 0
  func open() -> LabTimers { LabTimers(defaults, now: { now }, sound: { rings += 1 }) }
  func expect(_ ok: Bool, line: UInt = #line) {
    guard !ok else { return }
    print("FEHLER: TimerTests Zeile \(line)")
    exit(1)
  }

  var t = open()
  expect(t.list.count == 1 && t.quick.duration == 300 && t.next == nil)
  t.remove(t.quick.id)
  expect(t.list.count == 1)
  t.add(90, count: 3)
  expect(t.groups.map(\.name) == ["Gruppe 1", "Gruppe 2", "Gruppe 3"] && t.groups[0].left == 90)
  let (a, b) = (t.groups[0].id, t.groups[1].id)
  t.remove(a)
  t.add(30)
  expect(t.groups.map(\.name) == ["Gruppe 2", "Gruppe 3", "Gruppe 1"])
  let c = t.groups[2].id
  t.start(b)
  t.start(c)
  expect(t.running == 2 && t.next?.id == c)
  now += 10
  t.pause(c)
  expect(t.running == 1 && t.list.first { $0.id == c }!.left == 20)
  now += 10
  expect(t.list.first { $0.id == c }!.remaining(now) == 20)
  t.start(c)
  // A restart, long after both ran out: both ring, once.
  now += 1000
  t = open()
  expect(t.running == 2)
  t.check()
  t.check()
  expect(rings == 1 && t.running == 0 && t.ringing.count == 2)
  t = open()
  t.check()
  expect(rings == 1 && t.ringing.count == 2)
  // Started again it counts its whole duration.
  t.start(b)
  expect(t.list.first { $0.id == b }!.remaining(now) == 90)
  t.reset(b)
  expect(t.running == 0 && t.list.first { $0.id == b }!.left == 90)
  t.rename(b, "Säure")
  expect(open().list.first { $0.id == b }!.name == "Säure")
}
