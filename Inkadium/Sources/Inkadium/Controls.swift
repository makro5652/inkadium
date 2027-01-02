import AVFoundation
import SwiftUI

struct AudioControls: View {
  @ObservedObject var m: Board
  let player: AVAudioPlayer
  func time(_ value: Double) -> String {
    String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
  }
  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.2)) { _ in
      HStack {
        Text(time(player.currentTime)).monospacedDigit()
        Slider(
          value: Binding(get: { player.currentTime }, set: { player.currentTime = $0 }),
          in: 0...max(player.duration, 0.01)
        ).frame(width: 125)
        Text(time(player.duration)).monospacedDigit()
      }
    }
  }
}
struct LessonClock: View {
  // Kompakt shows the clock only while it runs or after it was asked for.
  var ask: Binding<Bool>? = nil
  @ObservedObject private var timers = LabTimers.shared
  @State private var configure = false
  var body: some View {
    // The stack stays in the hierarchy while the clock is hidden, so the handlers still run.
    HStack(spacing: 0) {
      if ask == nil || ask?.wrappedValue == true || timers.running > 0 || !timers.ringing.isEmpty || configure {
        Button {
          configure.toggle()
        } label: {
          // Only the label counts down. Nothing around it is built again every second.
          TimelineView(.periodic(from: .now, by: 0.5)) { ctx in label(ctx.date) }
            .padding(.horizontal, ask == nil ? 0 : 8).frame(minHeight: ask == nil ? nil : 44)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Timer")
          .popover(isPresented: $configure) { TimerPanel(timers: timers) { configure = false } }
      }
    }
    .onChange(of: ask?.wrappedValue, initial: true) { _, asked in
      // The button must be on screen before its popover can open.
      if asked == true { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { configure = true } }
    }
    .onChange(of: configure) { _, open in if !open { ask?.wrappedValue = false } }
  }
  // What ran out, otherwise what runs out next, otherwise the quick timer.
  func label(_ now: Date) -> some View {
    let ringing = timers.ringing
    let shown = ringing.first ?? timers.next ?? timers.quick
    let time = LabTimer.clock(ringing.isEmpty ? shown.remaining(now) : 0)
    var text = shown.id == timers.quick.id ? time : shown.name + " " + time
    if !ringing.isEmpty {
      if ringing.count > 1 || ringing[0].id != timers.quick.id { text = ringing.map(\.name).joined(separator: ", ") + " " + time }
    } else if timers.running > 1 {
      text += " · \(timers.running)"
    }
    return Label(text, systemImage: "timer").labelStyle(.titleAndIcon).monospacedDigit().lineLimit(1)
      .foregroundStyle(ringing.isEmpty ? Color.primary : Color.red)
      .accessibilityLabel("Timer " + text + (ringing.isEmpty ? "" : ", abgelaufen"))
  }
}

struct TimerPanel: View {
  @ObservedObject var timers: LabTimers
  var close: () -> Void
  @State private var minutes = 5
  @State private var seconds = 0
  @State private var count = 4
  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        Text("Timer").font(.headline)
        let quick = timers.quick
        HStack {
          ForEach([1, 3, 5, 10, 15], id: \.self) { n in
            Button("\(n) min") { timers.set(quick.id, n * 60) }
          }
        }
        time(quick).font(.title)
        HStack {
          Button(quick.running ? "Pause" : "Start") {
            if quick.running {
              timers.pause(quick.id)
            } else {
              timers.start(quick.id)
              close()
            }
          }.buttonStyle(.borderedProminent)
          Button("Zurücksetzen") { timers.set(quick.id, 300) }
        }
        Divider()
        Text("Versuchstimer").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
        ForEach(timers.groups) { row($0) }
        HStack {
          Text("Dauer")
          field($minutes, "Minuten")
          Text("min")
          field($seconds, "Sekunden")
          Text("s")
          Spacer()
          Button("Timer hinzufügen") { timers.add(length) }.disabled(length == 0)
        }
        HStack {
          Stepper("\(count) Gruppen", value: $count, in: 2...12).fixedSize()
          Spacer()
          Button("Für alle Gruppen anlegen") { timers.add(length, count: count) }.disabled(length == 0)
        }
      }.padding()
    }
    // A popover does not grow with a scroll view by itself.
    .frame(width: 370, height: min(620, 260 + CGFloat(timers.groups.count) * 96))
  }
  var length: Int { max(0, minutes) * 60 + max(0, seconds) }
  func time(_ t: LabTimer) -> some View {
    TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
      Text(LabTimer.clock(t.rang ? 0 : t.remaining(ctx.date))).monospacedDigit()
        .foregroundStyle(t.rang ? Color.red : Color.primary)
    }
  }
  func field(_ value: Binding<Int>, _ name: String) -> some View {
    TextField(name, value: value, format: .number)
      .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 54)
      .accessibilityLabel(name)
      #if os(iOS)
        .keyboardType(.numberPad)
      #endif
  }
  func row(_ t: LabTimer) -> some View {
    VStack(spacing: 2) {
      HStack {
        TextField("Name", text: Binding(get: { t.name }, set: { timers.rename(t.id, $0) }))
          .textFieldStyle(.roundedBorder).accessibilityLabel("Name des Timers")
        time(t).font(.title3)
      }
      HStack {
        Text(t.rang ? "Abgelaufen" : "von " + LabTimer.clock(t.duration))
          .font(.caption).foregroundStyle(t.rang ? Color.red : Color.secondary)
        Spacer()
        key(t.running ? "pause.fill" : "play.fill", t.name + (t.running ? " anhalten" : " starten")) {
          if t.running { timers.pause(t.id) } else { timers.start(t.id) }
        }
        key("arrow.counterclockwise", t.name + " zurücksetzen") { timers.reset(t.id) }
        key("trash", t.name + " löschen") { timers.remove(t.id) }
      }
    }
  }
  func key(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
    }.buttonStyle(.borderless).help(name).accessibilityLabel(name)
  }
}
