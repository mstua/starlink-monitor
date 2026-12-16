import Foundation
import AppKit
import ImageCaptureCore

/// Робота зі сканером через ImageCaptureCore (той самий механізм, що й «Захоплення зображень»)
final class ScannerManager: NSObject, ObservableObject, ICDeviceBrowserDelegate, ICScannerDeviceDelegate {
    @Published var scanners: [ICScannerDevice] = []
    @Published var selectedID: String = ""
    @Published var busy = false
    @Published var status = "Пошук сканера…"
    @Published var statusIsError = false
    @Published var pages: [PageData] = []
    @Published var lastImage: NSImage?
    @Published var lastSaved: URL?
    @Published var notFound = false

    private let browser = ICDeviceBrowser()
    private enum Stage { case idle, opening, selecting, scanning }
    private var stage: Stage = .idle
    private var active: ICScannerDevice?
    private var settings = ScanSettings()
    private var folder: URL = FileManager.default.homeDirectoryForCurrentUser
    private var baseName = ""
    private var docName = ""
    private var actualDPI = 300
    private var scannedFiles: [URL] = []
    private var retries = 0
    private var readyWork: DispatchWorkItem?
    private var selectWork: DispatchWorkItem?
    private let tempDir: URL

    override init() {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Skaner-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        super.init()
        browser.delegate = self
        let mask = ICDeviceTypeMask.scanner.rawValue
            | ICDeviceLocationTypeMask.local.rawValue
            | ICDeviceLocationTypeMask.shared.rawValue
            | ICDeviceLocationTypeMask.bonjour.rawValue
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: mask) ?? .scanner
        startSearch()
        NotificationCenter.default.addObserver(self, selector: #selector(appWillQuit),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    var current: ICScannerDevice? {
        scanners.first { ($0.uuidString ?? "") == selectedID } ?? scanners.first
    }

    func startSearch() {
        notFound = false
        if !busy { setStatus("Пошук сканера…") }
        browser.stop()
        browser.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self = self, self.scanners.isEmpty else { return }
            self.notFound = true
            self.setStatus("Сканер не знайдено. Перевірте, що принтер увімкнений і підключений кабелем USB.", error: true)
        }
    }

    @objc private func appWillQuit() {
        for s in scanners where s.hasOpenSession { s.requestCloseSession() }
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func setStatus(_ s: String, error: Bool = false) { status = s; statusIsError = error }

    private func fail(_ msg: String) {
        stage = .idle; busy = false
        readyWork?.cancel(); selectWork?.cancel()
        setStatus(msg, error: true)
    }

    // MARK: пошук пристроїв
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let s = device as? ICScannerDevice else { return }
        s.delegate = self
        if !scanners.contains(where: { $0 === s }) { scanners.append(s) }
        if current == nil || selectedID.isEmpty { selectedID = s.uuidString ?? "" }
        notFound = false
        if !busy { setStatus("Готово до сканування") }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        let wasActive = device === active
        scanners.removeAll { $0 === device }
        if wasActive && busy { fail("Сканер відключився під час роботи") }
        if scanners.isEmpty && !busy { notFound = true; setStatus("Сканер відключено", error: true) }
    }

    // MARK: ICDeviceDelegate
    func didRemove(_ device: ICDevice) {
        scanners.removeAll { $0 === device }
        if device === active && busy { fail("Сканер відключився під час роботи") }
    }

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        guard stage == .opening, device === active, let s = active else { return }
        if let e = error { fail("Не вдалося підключитися до сканера: \(e.localizedDescription)"); return }
        stage = .selecting
        setStatus("Підготовка сканера…")
        // чекаємо «готовий», але не довше 3 секунд
        let w = DispatchWorkItem { [weak self] in self?.selectUnit(s) }
        readyWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
        if device === active && busy && stage != .idle { fail("Зв'язок зі сканером перервано") }
    }

    func deviceDidBecomeReady(_ device: ICDevice) {
        guard stage == .selecting, device === active, let s = active, let w = readyWork, !w.isCancelled else { return }
        selectUnit(s)
    }

    func device(_ device: ICDevice, didEncounterError error: Error?) {
        if let e = error, device === active, busy { fail("Помилка сканера: \(e.localizedDescription)") }
    }

    // MARK: сканування
    func startScan(settings: ScanSettings, folder: URL, name: String) {
        guard !busy else { return }
        guard let s = current else {
            notFound = true
            setStatus("Сканер не знайдено. Перевірте, що принтер увімкнений і підключений кабелем USB.", error: true)
            return
        }
        self.settings = settings
        self.folder = folder
        self.baseName = name
        busy = true
        scannedFiles = []
        retries = 0
        active = s
        s.delegate = self
        if s.hasOpenSession {
            stage = .selecting
            selectUnit(s)
        } else {
            stage = .opening
            setStatus("Підключення до сканера…")
            s.requestOpenSession()
        }
    }

    func cancel() {
        guard busy else { return }
        if stage == .scanning, let s = active { s.cancelScan() }
        fail("Скасовано")
        statusIsError = false
    }

    private func selectUnit(_ s: ICScannerDevice) {
        readyWork?.cancel(); readyWork = nil
        guard stage == .selecting else { return }
        let types = s.availableFunctionalUnitTypes.compactMap { ICScannerFunctionalUnitType(rawValue: $0.uintValue) }
        let wanted: ICScannerFunctionalUnitType = types.contains(.flatbed) ? .flatbed : (types.first ?? .flatbed)
        // якщо сканер не відповість на вибір — пробуємо з поточним модулем
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, self.stage == .selecting else { return }
            if let fu = s.value(forKey: "selectedFunctionalUnit") as? ICScannerFunctionalUnit {
                self.configureAndScan(s, fu)
            } else {
                self.fail("Сканер не відповідає. Вимкніть і ввімкніть принтер, потім спробуйте ще раз.")
            }
        }
        selectWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
        s.requestSelect(wanted)
    }

    func scannerDevice(_ scanner: ICScannerDevice, didSelect functionalUnit: ICScannerFunctionalUnit, error: Error?) {
        guard stage == .selecting, scanner === active else { return }
        selectWork?.cancel(); selectWork = nil
        configureAndScan(scanner, functionalUnit)
    }

    private func nearest(_ v: Int, in set: IndexSet) -> Int {
        if set.isEmpty || set.contains(v) { return v }
        var best = set.first ?? v
        for r in set where abs(r - v) < abs(best - v) { best = r }
        return best
    }

    private func configureAndScan(_ s: ICScannerDevice, _ fu: ICScannerFunctionalUnit) {
        stage = .scanning
        fu.measurementUnit = .inches
        fu.resolution = nearest(settings.dpi, in: fu.supportedResolutions)
        switch settings.color {
        case .color:
            fu.pixelDataType = .RGB
        case .gray, .bw:
            fu.pixelDataType = .gray   // ч/б робимо самі з сірого — так чистіше
        }
        fu.bitDepth = .depth8Bits
        let size = fu.physicalSize
        if size.width > 0 && size.height > 0 { fu.scanArea = NSRect(origin: .zero, size: size) }

        s.transferMode = .fileBased
        s.downloadsDirectory = tempDir
        docName = "scan-\(Int(Date().timeIntervalSince1970 * 1000))"
        s.documentName = docName
        s.documentUTI = "public.tiff"
        actualDPI = fu.resolution > 0 ? fu.resolution : settings.dpi
        setStatus("Сканування… \(actualDPI) DPI")
        s.requestScan()
    }

    func scannerDevice(_ scanner: ICScannerDevice, didScanTo url: URL) {
        if scanner === active { scannedFiles.append(url) }
    }

    func scannerDevice(_ scanner: ICScannerDevice, didCompleteScanWithError error: Error?) {
        guard stage == .scanning, scanner === active else { return }
        stage = .idle
        if scannedFiles.isEmpty {
            let found = (try? FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)) ?? []
            scannedFiles = found.filter { $0.lastPathComponent.hasPrefix(docName) }
        }
        if scannedFiles.isEmpty {
            // після ввімкнення принтер часто ще «прогрівається» — пробуємо ще раз сам
            if retries < 1, let s = active {
                retries += 1
                stage = .selecting
                setStatus("Сканер ще не готовий — повторна спроба…")
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.selectUnit(s) }
                return
            }
            let code = (error as NSError?).map { " (код \($0.code))" } ?? ""
            fail(error.map { "Помилка сканування: \($0.localizedDescription)\(code). Спробуйте ще раз." } ?? "Сканер не передав зображення. Спробуйте ще раз.")
            return
        }
        process()
    }

    // MARK: обробка і збереження
    private func process() {
        let files = scannedFiles, st = settings, dpi = actualDPI, dest = folder, name = baseName
        setStatus("Обробка…")
        DispatchQueue.global(qos: .userInitiated).async {
            var newPages: [PageData] = []
            var saved: (URL, NSImage)?
            var problem: String?
            for f in files {
                defer { try? FileManager.default.removeItem(at: f) }
                guard let img = ImageTools.load(f) else { problem = "Не вдалося прочитати скан"; continue }
                if st.kind == .document {
                    if let p = ImageTools.makePage(img, color: st.color, dpi: dpi) { newPages.append(p) }
                } else {
                    saved = ImageTools.writeImage(img, color: st.color, format: st.format, dpi: dpi, folder: dest, name: name)
                    if saved == nil { problem = "Не вдалося зберегти файл у папку «\(dest.lastPathComponent)». Перевірте доступ до папки." }
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                if st.kind == .document {
                    guard !newPages.isEmpty else { self.setStatus(problem ?? "Не вдалося обробити скан", error: true); return }
                    self.pages.append(contentsOf: newPages)
                    self.setStatus("Сторінок: \(self.pages.count). Покладіть наступну сторінку і натисніть «Сканувати» — або «Зберегти PDF».")
                } else if let res = saved {
                    let (u, t) = res
                    self.lastSaved = u
                    self.lastImage = t
                    self.setStatus("Збережено: \(u.lastPathComponent)")
                } else {
                    self.setStatus(problem ?? "Не вдалося зберегти", error: true)
                }
            }
        }
    }

    func savePDF(folder: URL, name: String) {
        guard !pages.isEmpty, !busy else { return }
        busy = true
        setStatus("Збереження PDF…")
        let ps = pages
        DispatchQueue.global(qos: .userInitiated).async {
            let url = ImageTools.uniqueURL(folder: folder, base: name, ext: "pdf")
            let ok = ImageTools.writePDF(ps, to: url)
            DispatchQueue.main.async {
                self.busy = false
                if ok {
                    self.lastSaved = url
                    self.lastImage = ps.first?.thumb
                    self.pages.removeAll()
                    self.setStatus("Збережено: \(url.lastPathComponent) (\(ps.count) стор.)")
                } else {
                    self.setStatus("Не вдалося зберегти PDF у папку «\(folder.lastPathComponent)». Перевірте доступ до папки.", error: true)
                }
            }
        }
    }

    func removePage(_ id: UUID) { pages.removeAll { $0.id == id } }

    func movePage(_ id: UUID, by delta: Int) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard j >= 0, j < pages.count else { return }
        pages.swapAt(i, j)
    }

    func clearPages() { pages.removeAll(); setStatus("Готово до сканування") }
}
