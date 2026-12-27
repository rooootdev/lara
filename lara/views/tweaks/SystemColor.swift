import SwiftUI
import Foundation
import UniformTypeIdentifiers

struct carcolorentry {
    let name: String
    let coloroff: Int

    let ogb: UInt8
    let ogg: UInt8
    let ogr: UInt8
    let oga: UInt8

    var b: UInt8
    var g: UInt8
    var r: UInt8
    var a: UInt8
}

enum carparser {
    static func tou32be(_ data: Data, _ off: Int) -> UInt32 {
        (UInt32(data[off]) << 24) |
        (UInt32(data[off + 1]) << 16) |
        (UInt32(data[off + 2]) << 8) |
        UInt32(data[off + 3])
    }

    static func tou16be(_ data: Data, _ off: Int) -> UInt16 {
        (UInt16(data[off]) << 8) |
        UInt16(data[off + 1])
    }

    static func parse(_ data: Data) throws -> [carcolorentry] {
        let magic = String(bytes: data[0..<8], encoding: .ascii)
        guard magic == "BOMStore" else {
            throw NSError(domain: "CAR", code: 1, userInfo: [NSLocalizedDescriptionKey: "invalid file"])
        }

        let idxoff = Int(tou32be(data, 0x10))
        let varoff = Int(tou32be(data, 0x18))

        let varcount = Int(tou32be(data, varoff))
        var p = varoff + 4

        var blocks: [String: Int] = [:]

        for _ in 0..<varcount {
            let id = Int(tou32be(data, p)); p += 4
            let len = Int(data[p]); p += 1

            let name = String(bytes: data[p..<p+len], encoding: .ascii) ?? ""
            p += len

            blocks[name] = id
        }

        guard let colorsblock = blocks["COLORS"] else {
            throw NSError(domain: "CAR", code: 2)
        }

        let nptr = Int(tou32be(data, idxoff))
        var ptrs: [(Int, Int)] = []

        for i in 0..<nptr {
            let off = Int(tou32be(data, idxoff + 4 + i*8))
            let len = Int(tou32be(data, idxoff + 4 + i*8 + 4))
            ptrs.append((off, len))
        }

        let root = ptrs[colorsblock]

        let treemagic = String(bytes: data[root.0..<root.0+4], encoding: .ascii)
        guard treemagic == "tree" else { throw NSError(domain: "CAR", code: 3) }

        let childid = Int(tou32be(data, root.0 + 8))
        let child = ptrs[childid]

        let isleaf = tou16be(data, child.0)
        let count = Int(tou16be(data, child.0 + 2))

        guard isleaf != 0 else { throw NSError(domain: "CAR", code: 4) }

        var result: [carcolorentry] = []

        for i in 0..<count {
            let eOff = child.0 + 12 + i*8

            let valblk = Int(tou32be(data, eOff))
            let keyblk = Int(tou32be(data, eOff + 4))

            let key = ptrs[keyblk]
            let val = ptrs[valblk]

            var s = key.0
            let end = key.0 + key.1

            while s < end && data[s] == 0 { s += 1 }

            var e = s
            while e < end && data[e] != 0 { e += 1 }

            let name = String(bytes: data[s..<e], encoding: .ascii) ?? "?"

            let cOff = val.0 + 8

            let b = data[cOff]
            let g = data[cOff+1]
            let r = data[cOff+2]
            let a = data[cOff+3]

            result.append(carcolorentry(
                name: name,
                coloroff: cOff,
                ogb: b, ogg: g, ogr: r, oga: a,
                b: b, g: g, r: r, a: a
            ))
        }

        return result.sorted { $0.name < $1.name }
    }
}

struct entry: Identifiable {
    let id = UUID()
    let name: String

    let ogr: UInt8
    let ogg: UInt8
    let ogb: UInt8
    let oga: UInt8

    var r: UInt8
    var g: UInt8
    var b: UInt8
    var a: UInt8

    var edited: Bool {
        r != ogr || g != ogg || b != ogb || a != oga
    }

    var color: Color {
        Color(
            red: Double(r)/255,
            green: Double(g)/255,
            blue: Double(b)/255,
            opacity: Double(a)/255
        )
    }

    var hex: String {
        "#" + String(format: "%02X%02X%02X (%02X)", r, g, b, a)
    }

    var themehex: String {
        String(format: "%02X%02X%02X%02X", r, g, b, a)
    }
}

struct systemcolortheme: Codable, Equatable {
    var version: Int = 1
    var files: [String: [String: String]] = [:]

    static func rgba(_ hex: String) -> (UInt8, UInt8, UInt8, UInt8)? {
        guard hex.count == 8, let v = UInt32(hex, radix: 16) else { return nil }
        return (UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }
}

enum systemcolorstore {
    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("SystemColor", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static var themeurl: URL { dir.appendingPathComponent("theme.json") }

    static func backupurl(_ file: String) -> URL {
        dir.appendingPathComponent("stock-" + file)
    }

    static func loadtheme() -> systemcolortheme {
        guard let data = try? Data(contentsOf: themeurl),
              let t = try? JSONDecoder().decode(systemcolortheme.self, from: data) else {
            return systemcolortheme()
        }
        return t
    }

    static func savetheme(_ t: systemcolortheme) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(t) {
            try? data.write(to: themeurl, options: .atomic)
        }
    }

    static func stockdata(_ file: String) throws -> Data {
        let sys = try Data(contentsOf: URL(fileURLWithPath: SystemColor.repodir + "/" + file))
        let bk = backupurl(file)
        if let backup = try? Data(contentsOf: bk), backup.count == sys.count {
            return backup
        }
        try? sys.write(to: bk, options: .atomic)
        return sys
    }
}

struct SystemColor: View {
    @ObservedObject var mgr: laramgr
    @State private var entries: [entry] = []
    @State private var status = "Not loaded"
    @State private var carfiles: [String] = []
    @State private var selectedfile: String = ""
    @State private var theme = systemcolorstore.loadtheme()
    @State private var showimport = false
    @State private var showresetconfirm = false
    @AppStorage("systemcolor.applyboth") private var applyboth = true
    @Environment(\.colorScheme) private var colorscheme

    static let repodir = "/System/Library/PrivateFrameworks/CoreUI.framework/DesignLibrary-iOS.bundle/iOSRepositories"
    static let pairfiles = ["LightStandard.car", "DarkStandard.car"]

    var targetfiles: [String] {
        if applyboth && SystemColor.pairfiles.contains(selectedfile) {
            return SystemColor.pairfiles.filter { carfiles.contains($0) }
        }
        return [selectedfile]
    }

    var exporturl: URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lara-systemcolors.json")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(theme) {
            try? data.write(to: url, options: .atomic)
        }
        return url
    }

    var editedcount: Int {
        theme.files.values.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Apply to Light & Dark", isOn: $applyboth)
                    Picker(applyboth ? "Edit colors from" : "Appearance", selection: $selectedfile) {
                        ForEach(carfiles, id: \.self) { f in
                            Text(f.replacingOccurrences(of: ".car", with: "")).tag(f)
                        }
                    }
                } footer: {
                    Text(applyboth
                         ? "Color changes are written to both the light and dark mode color files."
                         : "Light and dark mode use separate color files. Only the selected one is patched.")
                }

                Section {
                    ForEach(entries.indices, id: \.self) { i in
                        let e = entries[i]

                        HStack {
                            ColorPicker("", selection: Binding(
                                get: { e.color },
                                set: { newColor in
                                    let ui = UIColor(newColor)
                                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                                    ui.getRed(&r, green: &g, blue: &b, alpha: &a)

                                    entries[i].r = clamptouint8(r)
                                    entries[i].g = clamptouint8(g)
                                    entries[i].b = clamptouint8(b)
                                    entries[i].a = clamptouint8(a)
                                    recordedit(entries[i])
                                }
                            ))
                            .labelsHidden()
                            .frame(width: 40)

                            VStack(alignment: .leading) {
                                Text(e.name)
                                    .font(.caption)
                                    .bold()

                                Text(e.hex)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            if e.edited {
                                Button {
                                    revert(i)
                                } label: {
                                    Image(systemName: "arrow.uturn.backward.circle")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                } footer: {
                    Text("[Respring](https://roooot.dev/respring.html) to apply. \n")
                    + Text(status)
                }

                Section {
                    ShareLink(item: exporturl) {
                        Label("Export Theme", systemImage: "square.and.arrow.up")
                    }
                    .disabled(editedcount == 0)

                    Button {
                        showimport = true
                    } label: {
                        Label("Import Theme", systemImage: "square.and.arrow.down")
                    }

                    Button(role: .destructive) {
                        showresetconfirm = true
                    } label: {
                        Label("Reset to Stock", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("Theme")
                } footer: {
                    Text("Your colors are saved automatically (\(editedcount) changed). After a reboot, open this page and tap ✓ to reapply them.")
                }

                Section {
                    HStack(alignment: .top) {
                        AsyncImage(url: URL(string: "https://github.com/yupa-tt.png")) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            ProgressView()
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())

                        VStack(alignment: .leading) {
                            Text("Yupa")
                                .font(.headline)

                            Text("The original [SystemColors Patcher](https://yupa-tt.github.io/SystemColor/).")
                                .font(.subheadline)
                                .foregroundColor(Color.secondary)
                        }

                        Spacer()
                    }
                    .onTapGesture {
                        if let url = URL(string: "https://github.com/yupa-tt"),
                           UIApplication.shared.canOpenURL(url) {
                            UIApplication.shared.open(url)
                        }
                    }
                } header: {
                    Text("Credits")
                }
            }
            .navigationTitle("SystemColors")
            .toolbar {
                Button {
                    apply()
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                }
            }
            .onAppear {
                if carfiles.isEmpty { discoverfiles() }
                load()
            }
            .onChange(of: selectedfile) { _ in
                load()
            }
            .fileImporter(isPresented: $showimport, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    importtheme(url)
                }
            }
            .confirmationDialog("Reset colors to stock?", isPresented: $showresetconfirm, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { resettostock() }
            } message: {
                Text("This clears your saved theme and restores the original color files.")
            }
        }
    }

    func discoverfiles() {
        let found = (try? FileManager.default.contentsOfDirectory(atPath: SystemColor.repodir))?
            .filter { $0.hasSuffix(".car") }
            .sorted() ?? []
        carfiles = found.isEmpty ? SystemColor.pairfiles : found

        let preferred = colorscheme == .dark ? "DarkStandard.car" : "LightStandard.car"
        selectedfile = carfiles.contains(preferred) ? preferred : (carfiles.first ?? preferred)
    }

    func load() {
        guard !selectedfile.isEmpty else { return }
        entries = []

        do {
            let parsed = try carparser.parse(systemcolorstore.stockdata(selectedfile))
            let overrides = theme.files[selectedfile] ?? [:]

            entries = parsed.map { p in
                var e = entry(
                    name: p.name,
                    ogr: p.ogr, ogg: p.ogg, ogb: p.ogb, oga: p.oga,
                    r: p.ogr, g: p.ogg, b: p.ogb, a: p.oga
                )
                if let hex = overrides[p.name], let c = systemcolortheme.rgba(hex) {
                    (e.r, e.g, e.b, e.a) = c
                }
                return e
            }

            status = "Loaded \(entries.count) colors"
        } catch {
            status = "Failed: \(error.localizedDescription)"
            print(error)
        }
    }

    func recordedit(_ e: entry) {
        for f in targetfiles {
            var o = theme.files[f] ?? [:]
            o[e.name] = e.edited ? e.themehex : nil
            theme.files[f] = o.isEmpty ? nil : o
        }
        systemcolorstore.savetheme(theme)
    }

    func revert(_ i: Int) {
        entries[i].r = entries[i].ogr
        entries[i].g = entries[i].ogg
        entries[i].b = entries[i].ogb
        entries[i].a = entries[i].oga
        recordedit(entries[i])
    }

    func apply() {
        var results: [String] = []

        for f in targetfiles {
            do {
                var data = try systemcolorstore.stockdata(f)
                let overrides = theme.files[f] ?? [:]
                var patched = 0

                for e in try carparser.parse(data) {
                    guard let hex = overrides[e.name], let (r, g, b, a) = systemcolortheme.rgba(hex) else { continue }
                    data[e.coloroff]     = b
                    data[e.coloroff + 1] = g
                    data[e.coloroff + 2] = r
                    data[e.coloroff + 3] = a
                    patched += 1
                }

                let res = mgr.lara_overwritefile(target: SystemColor.repodir + "/" + f, data: data)
                let label = f.replacingOccurrences(of: ".car", with: "")
                results.append(res.ok ? "\(label): patched \(patched)" : "\(label): failed (\(res.message))")
            } catch {
                results.append("\(f): \(error.localizedDescription)")
            }
        }

        status = results.joined(separator: "\n")
    }

    func importtheme(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            let t = try JSONDecoder().decode(systemcolortheme.self, from: data)
            theme = t
            systemcolorstore.savetheme(t)
            load()
            status = "Imported theme. Tap ✓ to apply."
        } catch {
            status = "Import failed: \(error.localizedDescription)"
        }
    }

    func resettostock() {
        theme = systemcolortheme()
        systemcolorstore.savetheme(theme)

        var results: [String] = []
        for f in carfiles where FileManager.default.fileExists(atPath: systemcolorstore.backupurl(f).path) {
            guard let data = try? systemcolorstore.stockdata(f) else { continue }
            let res = mgr.lara_overwritefile(target: SystemColor.repodir + "/" + f, data: data)
            if !res.ok { results.append("\(f): \(res.message)") }
        }

        load()
        status = results.isEmpty ? "Restored stock colors" : "Reset errors:\n" + results.joined(separator: "\n")
    }

    func clamptouint8(_ value: CGFloat) -> UInt8 {
        UInt8(max(0, min(255, Int(value * 255))))
    }
}
