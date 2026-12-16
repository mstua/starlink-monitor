import SwiftUI
import AppKit
import ImageCaptureCore

struct ContentView: View {
    @EnvironmentObject var sc: ScannerManager
    @AppStorage("kind") private var kind: ScanKind = .document
    @AppStorage("color") private var color: ColorKind = .color
    @AppStorage("dpi") private var dpi: Int = 300
    @AppStorage("format") private var format: ImageFormat = .jpeg
    @AppStorage("folder") private var folderPath: String = ""
    @State private var fileName = ""

    private let dpiOptions = [150, 200, 300, 600]

    private var desktop: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    }
    private var folderURL: URL {
        if folderPath.isEmpty { return desktop }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: folderPath, isDirectory: &isDir), isDir.boolValue {
            return URL(fileURLWithPath: folderPath)
        }
        return desktop
    }
    private var isDesktop: Bool { folderURL.standardizedFileURL.path == desktop.standardizedFileURL.path }

    var body: some View {
        HStack(spacing: 0) {
            settingsPanel
                .frame(width: 330)
                .padding(20)
            Divider()
            previewPanel
                .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(NSColor.underPageBackgroundColor))
        }
        .frame(minWidth: 780, minHeight: 600)
    }

    // MARK: ліва панель — налаштування
    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            scannerRow

            section("Що скануємо") {
                Picker("", selection: $kind) {
                    Text("Документ (PDF)").tag(ScanKind.document)
                    Text("Зображення").tag(ScanKind.image)
                }
                .pickerStyle(SegmentedPickerStyle()).labelsHidden()
            }

            section("Колір") {
                Picker("", selection: $color) {
                    Text("Кольоровий").tag(ColorKind.color)
                    Text("Сірий").tag(ColorKind.gray)
                    Text("Чорно-білий").tag(ColorKind.bw)
                }
                .pickerStyle(SegmentedPickerStyle()).labelsHidden()
            }

            section("Якість, DPI") {
                Picker("", selection: $dpi) {
                    ForEach(dpiOptions, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(SegmentedPickerStyle()).labelsHidden()
                Text(dpiHint).font(.caption).foregroundColor(.secondary)
            }

            if kind == .image {
                section("Формат") {
                    Picker("", selection: $format) {
                        Text("JPEG").tag(ImageFormat.jpeg)
                        Text("PNG").tag(ImageFormat.png)
                    }
                    .pickerStyle(SegmentedPickerStyle()).labelsHidden()
                    .disabled(color == .bw)
                    if color == .bw {
                        Text("Чорно-біле зберігається як PNG").font(.caption).foregroundColor(.secondary)
                    }
                }
            }

            section("Куди зберігати") {
                HStack(spacing: 8) {
                    Image(systemName: "folder").foregroundColor(.accentColor)
                    Text(isDesktop ? "Робочий стіл" : folderURL.lastPathComponent)
                        .lineLimit(1).truncationMode(.middle)
                        .help(folderURL.path)
                    Spacer()
                    Button("Змінити…", action: chooseFolder)
                }
                if !isDesktop {
                    Button("Повернути «Робочий стіл»") { folderPath = "" }
                        .buttonStyle(LinkButtonStyle()).font(.caption)
                }
            }

            section("Назва файлу") {
                TextField("Автоматично: «Скан дата час»", text: $fileName)
            }

            Spacer(minLength: 0)

            actionButtons

            Text(sc.status)
                .font(.callout)
                .foregroundColor(sc.statusIsError ? .red : .secondary)
                .fixedSize(horizontal: false, vertical: true)

            if sc.notFound {
                HStack {
                    Button("Шукати знову") { sc.startSearch() }
                    Button("Відкрити «Захоплення зображень»") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Image Capture.app"))
                    }
                }
                .font(.caption)
            }
        }
    }

    private var scannerRow: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(sc.current == nil ? Color.orange : Color.green)
                .frame(width: 9, height: 9)
            if sc.scanners.count > 1 {
                Picker("", selection: $sc.selectedID) {
                    ForEach(sc.scanners, id: \.self) { s in
                        Text(s.name ?? "Сканер").tag(s.uuidString ?? "")
                    }
                }
                .labelsHidden()
            } else {
                Text(sc.current?.name ?? "Сканер не знайдено")
                    .font(.headline).lineLimit(1)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        if sc.busy {
            HStack {
                ProgressView().scaleEffect(0.7)
                Text("Зачекайте…")
                Spacer()
                Button("Скасувати") { sc.cancel() }
            }
        } else {
            Button(action: scan) {
                HStack {
                    Image(systemName: "scanner")
                    Text(kind == .document && !sc.pages.isEmpty ? "Сканувати ще сторінку" : "Сканувати")
                }
                .frame(maxWidth: .infinity)
            }
            .keyboardShortcut(.defaultAction)
            .controlSize(.large)

            if kind == .document && !sc.pages.isEmpty {
                HStack {
                    Button(action: savePDF) {
                        Text("Зберегти PDF (\(sc.pages.count) стор.)").frame(maxWidth: .infinity)
                    }
                    .keyboardShortcut("s", modifiers: .command)
                    .controlSize(.large)
                    Button("Очистити") { sc.clearPages() }
                        .controlSize(.large)
                }
            }
        }
    }

    // MARK: права панель — перегляд
    @ViewBuilder
    private var previewPanel: some View {
        VStack(spacing: 0) {
            if kind == .document && !sc.pages.isEmpty {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 18)], spacing: 18) {
                        ForEach(Array(sc.pages.enumerated()), id: \.element.id) { i, p in
                            pageCard(index: i, page: p)
                        }
                    }
                    .padding(20)
                }
            } else if let img = sc.lastImage {
                Image(nsImage: img)
                    .resizable().aspectRatio(contentMode: .fit)
                    .shadow(radius: 4)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "doc.text.viewfinder")
                        .font(.system(size: 64, weight: .light))
                        .foregroundColor(.secondary)
                    Text("Покладіть аркуш на скло лицем донизу\nі натисніть «Сканувати»")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                    if kind == .document {
                        Text("Кілька сторінок збираються в один PDF")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let u = sc.lastSaved {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                    Text(u.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Відкрити") { NSWorkspace.shared.open(u) }
                    Button("Показати у Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Color(NSColor.windowBackgroundColor))
            }
        }
    }

    private func pageCard(index i: Int, page p: PageData) -> some View {
        VStack(spacing: 6) {
            Image(nsImage: p.thumb)
                .resizable().aspectRatio(contentMode: .fit)
                .frame(height: 220)
                .shadow(radius: 3)
            HStack(spacing: 4) {
                Button(action: { sc.movePage(p.id, by: -1) }) { Image(systemName: "chevron.left") }
                    .buttonStyle(BorderlessButtonStyle()).disabled(i == 0).help("Перемістити вліво")
                Text("Стор. \(i + 1)").font(.caption)
                Button(action: { sc.movePage(p.id, by: 1) }) { Image(systemName: "chevron.right") }
                    .buttonStyle(BorderlessButtonStyle()).disabled(i == sc.pages.count - 1).help("Перемістити вправо")
                Spacer()
                Button(action: { sc.removePage(p.id) }) { Image(systemName: "trash") }
                    .buttonStyle(BorderlessButtonStyle()).help("Видалити сторінку")
            }
        }
    }

    // MARK: дії
    private var dpiHint: String {
        switch dpi {
        case 150: return "Швидко, для чернеток і відправки"
        case 200: return "Звичайний документ"
        case 300: return "Чітко — рекомендовано"
        default: return "Фото і дрібний текст, сканує повільно"
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundColor(.secondary)
            content()
        }
    }

    private func scan() {
        let s = ScanSettings(kind: kind, color: color, dpi: dpi, format: format)
        sc.startScan(settings: s, folder: folderURL, name: ImageTools.cleanName(fileName))
    }

    private func savePDF() {
        sc.savePDF(folder: folderURL, name: ImageTools.cleanName(fileName))
        fileName = ""
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        p.directoryURL = folderURL
        p.prompt = "Вибрати"
        p.message = "Куди зберігати скани"
        if p.runModal() == .OK, let u = p.url { folderPath = u.path }
    }
}
