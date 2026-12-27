//
//  JitView.swift
//  lara
//
//  Created by ruter on 06.04.26.
//

import SwiftUI

struct proc: Identifiable {
    let id = UUID()
    let name: String
    let bundle: String
    let executable: String
    let path: String
    let icon: UIImage?
}

struct JitView: View {
    @ObservedObject private var mgr = laramgr.shared
    @State private var query = ""
    @State private var allprocs: [proc] = []
    @State private var enablingbid: String? = nil
    @State private var status: String? = nil

    private var filteredprocs: [proc] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return allprocs }

        let q = trimmed.lowercased()
        return allprocs.filter { process in
            process.name.lowercased().contains(q) || process.bundle.lowercased().contains(q)
        }
    }
    
    var body: some View {
        NavigationStack {
            List {
                if !mgr.sbxready {
                    Section {
                        Text("Sandbox escape not ready. Run the sandbox escape first.")
                            .foregroundColor(.secondary)
                    } header: {
                        Text("Status")
                    }
                }

                if let status {
                    Section {
                        Text(status)
                    } header: {
                        Text("Last Result")
                    }
                }

                HStack {
                    TextField("Search", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        loadprocs()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(!mgr.sbxready)
                }

                Section {
                    if filteredprocs.isEmpty {
                        Text(query.isEmpty ? "No apps found." : "No matches.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(filteredprocs) { proc in
                            HStack {
                                if let icon = proc.icon {
                                    Image(uiImage: icon)
                                        .resizable()
                                        .frame(width: 40, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                } else {
                                    Image("unknown")
                                        .resizable()
                                        .frame(width: 40, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                }

                                VStack(alignment: .leading) {
                                    Text(proc.name)
                                        .font(.headline)
                                    Text(proc.bundle)
                                        .font(.caption)
                                        .foregroundColor(.gray)
                                }

                                Spacer()

                                Button {
                                    enablejit(proc)
                                } label: {
                                    if enablingbid == proc.bundle {
                                        ProgressView()
                                    } else {
                                        Text("Enable")
                                    }
                                }
                                .disabled(enablingbid != nil || !mgr.dsready || mgr.rcrunning)
                            }
                        }
                    }
                } footer: {
                    Text("Opens the app and enables JIT until it is closed. Only works on apps with the `get-task-allow` entitlement (signed with a development certificate).")
                }
            }
            .navigationTitle("LaraJIT")
        }
        .onAppear {
            if mgr.sbxready {
                loadprocs()
            } else {
                allprocs.removeAll()
            }
        }
        .onChange(of: mgr.sbxready) { ready in
            if ready {
                loadprocs()
            } else {
                allprocs.removeAll()
            }
        }
    }

    func loadprocs() {
        guard mgr.sbxready else {
            DispatchQueue.main.async {
                allprocs.removeAll()
            }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            var apps: [proc] = []
            let paths = ["/Applications", "/var/containers/Bundle/Application"]

            for path in paths {
                guard let items = try? FileManager.default.contentsOfDirectory(atPath: path) else { continue }

                for item in items {
                    let itempath = path + "/" + item
                    var isdir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: itempath, isDirectory: &isdir), isdir.boolValue {
                        if path == "/var/containers/Bundle/Application" {
                            guard let uuiditems = try? FileManager.default.contentsOfDirectory(atPath: itempath) else { continue }

                            for uuidItem in uuiditems {
                                let appbundlepath = itempath + "/" + uuidItem
                                if appbundlepath.hasSuffix(".app") {
                                    addapp(atPath: appbundlepath, to: &apps)
                                }
                            }
                        } else {
                            if itempath.hasSuffix(".app") {
                                addapp(atPath: itempath, to: &apps)
                            }
                        }
                    }
                }
            }

            apps.sort { $0.name.lowercased() < $1.name.lowercased() }

            DispatchQueue.main.async {
                allprocs = apps
            }
        }
    }

    private func enablejit(_ app: proc) {
        guard enablingbid == nil, mgr.dsready, !mgr.rcrunning else { return }

        enablingbid = app.bundle
        status = nil
        globallogger.log("(jit) enabling for \(app.bundle)...")

        // Opening the app sends lara to the background; it must keep running while attached.
        let startedka = !kaenabled
        if startedka { toggleka() }
        var bgtask = UIBackgroundTaskIdentifier.invalid
        let endbgtask = {
            guard bgtask != .invalid else { return }
            UIApplication.shared.endBackgroundTask(bgtask)
            bgtask = .invalid
        }
        bgtask = UIApplication.shared.beginBackgroundTask(withName: "jit", expirationHandler: endbgtask)

        let done: (String) -> Void = { message in
            finish(message)
            if startedka && kaenabled { toggleka() }
            endbgtask()
        }

        withsession(done) { sbProc in
            launchandattach(app, sbProc, retry: true, done: done)
        }
    }

    // Calls ready on the main thread with a working SpringBoard session, reconnecting if
    // the old one died (rcready stays true after a respring).
    private func withsession(_ done: @escaping (String) -> Void, ready: @escaping (RemoteCall) -> Void) {
        let connect = {
            mgr.rcinit(process: "SpringBoard", migbypass: false) { success in
                if success, let sbProc = mgr.sbProc {
                    ready(sbProc)
                } else {
                    done("RemoteCall init failed: \(mgr.rcLastError ?? "unknown error"). Respring and try again.")
                }
            }
        }

        guard mgr.rcready, let sbProc = mgr.sbProc else {
            connect()
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let alive = sbProc.isAlive()
            DispatchQueue.main.async {
                if alive {
                    ready(sbProc)
                } else {
                    globallogger.log("(jit) RemoteCall session is dead, reconnecting...")
                    if mgr.rcready {
                        mgr.rcdestroy { connect() }
                    } else {
                        connect()
                    }
                }
            }
        }
    }

    private func launchandattach(_ app: proc, _ sbProc: RemoteCall, retry: Bool, done: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            // The app must be in the foreground: a suspended app can't be detached from.
            if launch_app(app.bundle) != 0 {
                globallogger.log("(jit) couldn't open \(app.bundle), trying anyway")
            }
            let err = enable_jit(sbProc, app.executable, app.path)

            DispatchQueue.main.async {
                if err == ESTALE && retry {
                    withsession(done) { launchandattach(app, $0, retry: false, done: done) }
                } else {
                    done(describe(err, app: app))
                }
            }
        }
    }

    private func finish(_ message: String) {
        globallogger.log("(jit) \(message)")
        status = message
        enablingbid = nil
    }

    private func describe(_ err: Int32, app: proc) -> String {
        switch err {
        case 0:
            return "JIT enabled for \(app.name)."
        case ESRCH:
            return "\(app.name) isn't running. Open it, then try again."
        case ESTALE:
            return "Lost the RemoteCall connection to SpringBoard. Respring, run the exploit again and retry."
        case EPERM, EACCES:
            return "iOS refused to attach to \(app.name) (error \(err)). Check that it has get-task-allow."
        case ENOTSUP:
            return "Attached to \(app.name), but iOS didn't mark it as debugged. Check that it has get-task-allow."
        case EBUSY:
            return "\(app.name) is being debugged or didn't respond. Force quit it and try again."
        case EIO:
            return "Attached to \(app.name), but couldn't confirm that JIT is on."
        default:
            return "Failed for \(app.name): \(String(cString: strerror(err))) (\(err))"
        }
    }

    func addapp(atPath apppath: String, to apps: inout [proc]) {
        let infopath = apppath + "/Info.plist"
        var name = (apppath as NSString).lastPathComponent
        var bundle = "unknown"
        var executable = (name as NSString).deletingPathExtension
        var icon: UIImage? = nil
        
        if let info = NSDictionary(contentsOfFile: infopath) {
            
            if let displayname = info["CFBundleDisplayName"] as? String {
                name = displayname
            } else if let bundlename = info["CFBundleName"] as? String {
                name = bundlename
            }
            
            if let bid = info["CFBundleIdentifier"] as? String {
                bundle = bid
            }

            if let exec = info["CFBundleExecutable"] as? String {
                executable = exec
            }
            
            if let icons = info["CFBundleIcons"] as? [String: Any],
               let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
               let iconfiles = primary["CFBundleIconFiles"] as? [String],
               let iconname = iconfiles.last {
                
                let iconpath = apppath + "/" + iconname
                
                if let image = UIImage(contentsOfFile: iconpath) {
                    icon = image
                } else if let image = UIImage(contentsOfFile: iconpath + "@2x.png") {
                    icon = image
                } else if let image = UIImage(contentsOfFile: iconpath + ".png") {
                    icon = image
                }
            }
        }
        
        let finalicon = icon ?? UIImage(named: "unknown")
        apps.append(proc(name: name, bundle: bundle, executable: executable, path: apppath, icon: finalicon))
    }
}
