import AVFoundation
import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

@main struct InkadiumPad: App {
  @UIApplicationDelegateAdaptor(Scenes.self) var scenes
  @AppStorage("AquaTheme") var appearance = "System"
  @AppStorage("NWDesign") var design = "Kompakt"
  @Environment(\.scenePhase) var phase
  @StateObject var m = Board(
    root: CommandLine.arguments.contains("-Test")
      ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) : nil)
  var scheme: ColorScheme? {
    if design == "Revu" { return .dark }
    return appearance == "System" ? nil : (appearance == "Dunkel" ? .dark : .light)
  }
  init() {
    Appearance.settle()
    let defaults = UserDefaults.standard
    if !defaults.bool(forKey: "NWPadMacDesign") && !CommandLine.arguments.contains("-Test") {
      if [nil, "Kompakt"].contains(defaults.string(forKey: "NWDesign")) {
        defaults.set("macOS", forKey: "NWDesign")
      }
      defaults.set(true, forKey: "NWPadMacDesign")
    }
    // Playback also works with the mute switch on. Recording needs the same category.
    try? AVAudioSession.sharedInstance().setCategory(
      .playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
    // Copies handed to the share sheet or a file picker are not needed after a restart.
    let fm = FileManager.default
    for u in (try? fm.contentsOfDirectory(
      at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
    { try? fm.removeItem(at: u) }
  }
  var body: some Scene {
    WindowGroup {
      Desk(m: m).tint(teal).preferredColorScheme(scheme)
        // A call or Siri ends the recording. What was said so far is kept.
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: DispatchQueue.main)) { note in
          guard m.recording, note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
          else { return }
          if m.finishRecording() { m.notice = "Die Aufnahme wurde unterbrochen und gesichert." }
        }
        .onChange(of: phase) { _, now in
          if now == .active { return }
          if now == .background { m.stopPresenting() }
          m.finishInline()
          if now == .background { m.finishRecording() }
          m.save(whole: now == .background)
          if now == .background { BookSyncer.plan() }
        }
    }.backgroundTask(.appRefresh(BookSyncer.wake)) { await BookSyncer.woken() }.commands {
      CommandGroup(replacing: .newItem) {
        Button("Neue Seite") { m.newPage() }.keyboardShortcut("n")
        Button("PDF importieren …") { m.choose(.pdf) }.keyboardShortcut("o")
        Button("PDF exportieren …") { m.export([m.page]) }.keyboardShortcut("e", modifiers: [.command, .shift])
      }
      CommandGroup(replacing: .help) {
        Button("Inkadium-Hilfe") { m.handbook = true }.keyboardShortcut("?")
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Rückgängig") { m.performUndo(false) }.keyboardShortcut("z")
          .disabled((m.past.isEmpty && m.writing == nil && m.spreadsheet == nil) || m.editor != nil)
        Button("Wiederholen") { m.performUndo(true) }.keyboardShortcut(
          "z", modifiers: [.shift, .command])
          .disabled((m.future.isEmpty && m.writing == nil && m.spreadsheet == nil) || m.editor != nil)
      }
      CommandMenu("Tafel") {
        Button("Präsentieren") { m.present() }.keyboardShortcut("p", modifiers: [.command, .shift])
        Button(m.still == nil ? "Standbild für Zuschauer" : "Live fortsetzen") { m.toggleStill() }
          .disabled(m.projector == nil)
        Button("Vorlesen") { m.readAloud() }.keyboardShortcut("l", modifiers: [.command, .option])
        Button("Bereich vorlesen") { m.pickReadingArea() }
        Button("Ganze Seite vorlesen") { m.readPage() }
        Button("Vorige Seite") { m.neighbor(-1) }.keyboardShortcut(
          .leftArrow, modifiers: [.command, .option]).disabled(!m.canStep(-1))
        Button("Nächste Seite") { m.neighbor(1) }.keyboardShortcut(
          .rightArrow, modifiers: [.command, .option]).disabled(!m.canStep(1))
        Button("Alles zeigen") { m.fit() }.keyboardShortcut("0")
        Button("Duplizieren") { m.duplicate() }.keyboardShortcut("d").disabled(m.selection.isEmpty)
        Button("Link einfügen …") { m.link() }.keyboardShortcut("k")
      }
    }
  }
}

// Part of the palette menu, since there is no settings window.
struct PadSettings: View {
  @AppStorage("AquaTheme") var appearance = "System"
  @AppStorage("NWDesign") var design = "Kompakt"
  @AppStorage(PadInput.key) var finger = true
  var body: some View {
    Picker("Darstellung", selection: $appearance) {
      Text("Hell").tag("Aqua")
      Text("Dunkel").tag("Dunkel")
      Text("Wie das iPad").tag("System")
    }.pickerStyle(.inline).disabled(design == "Revu")
    Toggle("Mit dem Finger zeichnen", isOn: $finger)
  }
}

// Document pickers and share sheet. The delegate lives as long as its picker.
final class Files: NSObject, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
  fileprivate static var running: Files?
  fileprivate var done: ([URL]) -> Void = { _ in }
  fileprivate var missed: (String) -> Void = { _ in }
  static var top: UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var c = scenes.filter { $0.session.role == .windowApplication }.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
    while let next = c?.presentedViewController { c = next }
    return c
  }
  private static func show(_ c: UIViewController) {
    if let pop = c.popoverPresentationController, let view = top?.view {
      pop.sourceView = view
      // The menu that asked is gone by then, so no arrow may point anywhere.
      pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
      pop.permittedArrowDirections = []
    }
    // Menus close first, otherwise nothing can be presented.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { top?.present(c, animated: true) }
  }
  static func open(
    _ types: [UTType], multiple: Bool, _ done: @escaping ([URL]) -> Void
  ) {
    let f = Files()
    f.done = done
    running = f
    let folder = types.contains(.folder)  // Folders cannot be picked as copies.
    func files() {
      let p = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: !folder)
      p.allowsMultipleSelection = multiple
      p.delegate = f
      show(p)
    }
    guard types == [.image] else {
      files()
      return
    }
    let ask = UIAlertController(title: "Bild einfügen", message: nil, preferredStyle: .actionSheet)
    ask.addAction(
      UIAlertAction(title: "Aus Fotos", style: .default) { _ in
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = multiple ? 0 : 1
        let p = PHPickerViewController(configuration: config)
        p.delegate = f
        show(p)
      })
    ask.addAction(UIAlertAction(title: "Aus Dateien", style: .default) { _ in files() })
    ask.addAction(UIAlertAction(title: "Abbrechen", style: .cancel))
    show(ask)
  }
  static func temporary(_ name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
  }
  static func save(_ name: String, _ write: (URL) throws -> Void) throws {
    let url = try temporary(name)
    try write(url)
    show(UIActivityViewController(activityItems: [url], applicationActivities: nil))
  }
  static func saveFolder(_ name: String, _ write: @escaping (URL) throws -> Void) throws {
    let url = try temporary(name)
    try write(url)
    show(UIDocumentPickerViewController(forExporting: [url], asCopy: true))
  }
}
extension Board {
  func pickFiles(
    _ types: [UTType], multiple: Bool = false, prompt: String? = nil,
    _ done: @escaping ([URL]) -> Void
  ) {
    Files.open(types, multiple: multiple, done)
    Files.running?.missed = { [weak self] in self?.error = $0 }
  }
  func saveFile(
    _ name: String, type: UTType? = nil, reveal: Bool = false, _ write: (URL) throws -> Void
  ) {
    do { try Files.save(name, write) } catch { self.error = error.localizedDescription }
  }
  func saveFolder(_ name: String, prompt: String, _ write: @escaping (URL) throws -> Void) {
    do { try Files.saveFolder(name, write) } catch { self.error = error.localizedDescription }
  }
}
extension Files {
  func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let open = urls.filter { $0.startAccessingSecurityScopedResource() }
    done(urls)
    for u in open { u.stopAccessingSecurityScopedResource() }
    Self.running = nil
  }
  func picker(_ p: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    p.dismiss(animated: true)
    let group = DispatchGroup()
    var found = [Int: URL]()
    for (i, r) in results.enumerated() {
      group.enter()
      r.itemProvider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
        // Photos are often HEIC. JPEG opens on every device and in the course server.
        let jpeg = data.flatMap(UIImage.init(data:))?.jpegData(compressionQuality: 0.9)
        let url = try? Files.temporary("Foto \(i + 1).jpg")
        DispatchQueue.main.async {
          if let jpeg, let url, (try? jpeg.write(to: url)) != nil { found[i] = url }
          group.leave()
        }
      }
    }
    group.notify(queue: .main) { [self] in
      if !found.isEmpty { done(found.sorted { $0.key < $1.key }.map(\.value)) }
      if found.count < results.count {
        missed("\(found.count) von \(results.count) Bildern eingefügt. Die übrigen ließen sich nicht lesen. Prüfe, ob sie auf dem iPad geladen sind.")
      }
      Self.running = nil
    }
  }
}

// Shows an attachment. Pictures and PDFs can be marked up here, everything else goes on to its app with the share button.
final class FilePreview: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
  private static var running: FilePreview?
  private let url: URL, changed: () -> Void
  private init(_ url: URL, _ changed: @escaping () -> Void) { (self.url, self.changed) = (url, changed) }
  static func show(_ url: URL, _ changed: @escaping () -> Void) {
    let p = FilePreview(url, changed), c = QLPreviewController()
    running = p
    c.dataSource = p
    c.delegate = p
    Files.top?.present(c, animated: true)
  }
  func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
  func previewController(_ controller: QLPreviewController, editingModeFor previewItem: QLPreviewItem) -> QLPreviewItemEditingMode {
    .updateContents
  }
  func previewController(_ controller: QLPreviewController, didUpdateContentsOf previewItem: QLPreviewItem) { changed() }
  func previewControllerDidDismiss(_ controller: QLPreviewController) { Self.running = nil }
}

// The class display needs several scenes, but the library has only one canvas: a second window closes again.
final class Scenes: NSObject, UIApplicationDelegate {
  func application(_ app: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
    guard session.role == .windowApplication, Self.main(app, besides: session) != nil else { return session.configuration }
    let c = UISceneConfiguration(name: nil, sessionRole: session.role)
    c.delegateClass = SecondWindow.self
    return c
  }
  static func main(_ app: UIApplication, besides session: UISceneSession) -> UISceneSession? {
    app.connectedScenes.map(\.session).first { $0.role == .windowApplication && $0 != session }
  }
}
final class SecondWindow: UIResponder, UIWindowSceneDelegate {
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    let app = UIApplication.shared
    if let main = Scenes.main(app, besides: session) { app.requestSceneSessionActivation(main, userActivity: nil, options: nil) }
    app.requestSceneSessionDestruction(session, options: nil)
  }
}

// The external screen stays black until the teacher explicitly starts the presentation.
final class ClassDisplay: UIResponder, UIWindowSceneDelegate {
  weak static var connected: ClassDisplay?
  var window: UIWindow?
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    guard let scene = scene as? UIWindowScene, session.role == .windowExternalDisplayNonInteractive else { return }
    let w = UIWindow(windowScene: scene)
    w.backgroundColor = .black
    w.rootViewController = UIViewController()
    w.isHidden = false
    window = w
    Self.connected = self
  }
  func sceneDidDisconnect(_ scene: UIScene) {
    (window?.contentView as? Audience)?.board?.stopPresenting()
    window = nil
    if Self.connected === self { Self.connected = nil }
  }
}

extension Board {
  func present() {
    guard let w = ClassDisplay.connected?.window else {
      error = "Für das Klassenfenster einen externen Bildschirm anschließen. Beim Spiegeln des gesamten iPads sind auch private Inhalte sichtbar."
      return
    }
    if projector == nil { startPresenting(on: w) }
  }
  func startPresenting(on w: UIWindow) {
    let controller = UIViewController()
    controller.view = Audience(self)
    w.rootViewController = controller
    blackout = false
    still = nil
    projector = w
  }
  func stopPresenting() {
    guard let w = projector else { return }
    w.rootViewController = UIViewController()
    projector = nil
    still = nil
    blackout = false
  }
}
