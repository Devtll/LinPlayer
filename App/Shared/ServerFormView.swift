import SwiftUI
import SwiftData
import CoreModels
import PersistenceKit

/// 添加 / 编辑流媒体服务器表单（Emby / Jellyfin）。
struct ServerFormView: View {
    let kind: ServerKind
    let editing: ServerConfig?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(ServerManager.self) private var serverManager

    @State private var name: String
    @State private var note: String
    @State private var host: String
    @State private var path: String
    @State private var portText: String
    @State private var useHTTPS: Bool
    @State private var username: String
    @State private var password = ""

    @State private var isSaving = false
    @State private var errorMessage: String?

    init(kind: ServerKind, editing: ServerConfig? = nil) {
        self.kind = editing?.kind ?? kind
        self.editing = editing
        _name = State(initialValue: editing?.name ?? "")
        _note = State(initialValue: editing?.note ?? "")
        _host = State(initialValue: editing?.host ?? "")
        _path = State(initialValue: editing?.path ?? "")
        _portText = State(initialValue: editing.map { String($0.port) } ?? "8096")
        _useHTTPS = State(initialValue: editing?.useHTTPS ?? false)
        _username = State(initialValue: editing?.username ?? "")
    }

    var body: some View {
        Form {
            Section {
                TextField("名称（可选）", text: $name)
                TextField("备注（可选）", text: $note)
            }

            Section("服务器地址") {
                TextField("主机（必填）", text: $host)
                    .textContentType(.URL)
                    #if os(iOS)
                    .keyboardType(.URL).textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                TextField("路径（可选）", text: $path).autocorrectionDisabled()
                TextField("端口", text: $portText)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Toggle("https", isOn: $useHTTPS)
            }

            Section("登录信息") {
                TextField("用户名（可选）", text: $username)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                SecureField(editing == nil ? "密码（可选）" : "密码（留空则不修改）", text: $password)
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(editing == nil ? kind.displayName : "编辑 · \(kind.displayName)")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        #if os(macOS)
        .frame(width: 480, height: 540)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                if isSaving { ProgressView() }
                else { Button("保存") { Task { await save() } }.disabled(host.isEmpty) }
            }
        }
        .onChange(of: useHTTPS) { _, on in
            if portText == "8096", on { portText = "8920" }
        }
    }

    private func save() async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }

        let port = Int(portText) ?? (useHTTPS ? 443 : 8096)
        let target = editing ?? ServerConfig(kind: kind, host: host)
        target.name = name; target.note = note; target.host = host; target.path = path
        target.port = port; target.useHTTPS = useHTTPS; target.username = username

        guard let baseURL = target.baseURL else {
            errorMessage = "无效的服务器地址"
            return
        }

        // 新增必须登录；编辑时仅在填了密码时重新登录刷新令牌。
        if editing == nil || !password.isEmpty {
            do {
                let session = try await serverManager.authenticate(
                    kind: kind, baseURL: baseURL, username: username, password: password
                )
                target.accessToken = session.accessToken
                target.userID = session.userID
            } catch {
                errorMessage = Self.describe(error, baseURL: baseURL)
                print("[ServerForm] 登录失败 url=\(baseURL.absoluteString) error=\(error)")
                return
            }
        }

        if editing == nil { modelContext.insert(target) }
        // 清掉缓存的连接与浏览数据，下次用新信息重连。
        serverManager.forget(target)
        serverManager.invalidateBrowse(target.id)
        do {
            try modelContext.save()
            print("[ServerForm] 保存成功 (\(editing == nil ? "新增" : "编辑"))")
        } catch {
            print("[ServerForm] 保存失败：\(error)")
            errorMessage = "保存失败：\(error.localizedDescription)"
            return
        }
        dismiss()
    }

    private static func describe(_ error: Error, baseURL: URL) -> String {
        if let e = error as? ServerError {
            switch e {
            case .authenticationFailed, .unauthorized: return "账号或密码错误（已连上服务器）"
            case .notFound: return "地址不对：服务器没有该接口（检查路径/端口）"
            case .invalidResponse: return "服务器返回异常（可能不是 \(baseURL.host ?? "") 上的 Emby/Jellyfin）"
            case .decoding(let m): return "解析失败：\(m)"
            case .network(let m): return "网络错误：\(m)"
            case .notImplemented: return "暂不支持"
            }
        }
        return "失败：\(error.localizedDescription)"
    }
}
