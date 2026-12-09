import Foundation
import Network

/// 极简本地 HTTP 服务：把 App 包里的 Game/ 目录挂到固定源
/// http://127.0.0.1:47821/。
///
/// 为什么不在壳里直接 loadFileURL：
/// 游戏用 localStorage 存档（pb.save.slot.*、pb.hud.layout 等二十来处），
/// file:// 在 WKWebView 里属于不透明源，localStorage 可能整块不可用 ——
/// 玩家会「打完一场回菜单，存档没了」。走固定端口的 127.0.0.1 http 源之后，
/// localStorage / service worker / fetch 全部按正常网页跑，和 PWA 版一致；
/// 固定端口保证每次启动都是同一个 origin，存档才能被下次启动读到。
///
/// 只做 GET/HEAD，只读包内文件；单机、只绑 127.0.0.1，不监听外网。
final class LocalHTTPServer {

    /// 固定端口，不能改成随机端口。
    ///
    /// localStorage 是按 origin 隔离的：`http://127.0.0.1:47821` 和
    /// `http://127.0.0.1:51234` 是两个不同的源，存档互不可见。
    /// 旧版用 `NWListener(using:)` 让系统随机分配端口，所以每次启动都换一个源，
    /// 玩家一退出再进就看不到上次的存档——不是存档没写进去，是读到了另一个源。
    /// 这个端口一旦发布就不能再改；改了等于把老玩家的存档留在旧源里。
    static let fixedPort: UInt16 = 47821

    private let root: URL
    private let queue = DispatchQueue(label: "pw.localhttp")
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    init(root: URL) {
        self.root = root
    }

    /// 起服务并返回固定端口；失败抛错，由调用方提示玩家，不再降级到 file://。
    func start() throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // 只在回环上监听
        params.requiredInterfaceType = .loopback
        guard let fixed = NWEndpoint.Port(rawValue: Self.fixedPort) else {
            throw NSError(domain: "PWLocalHTTPServer", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "固定端口 \(Self.fixedPort) 不合法",
            ])
        }
        let listener = try NWListener(using: params, on: fixed)
        listener.newConnectionHandler = { [weak self] conn in
            self?.accept(conn)
        }
        var resolved: UInt16 = 0
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if let p = listener.port { resolved = p.rawValue }
                ready.signal()
            case .failed, .cancelled:
                ready.signal()
            default:
                break
            }
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
        guard resolved != 0 else {
            throw NSError(domain: "PWLocalHTTPServer", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "本地服务没能起来（端口没拿到）",
            ])
        }
        self.listener = listener
        self.port = resolved
        return resolved
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - 连接

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        read(conn, buffer: Data())
    }

    private func read(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
            guard let self = self else { conn.cancel(); return }
            var buf = buffer
            if let data = data { buf.append(data) }
            if let headEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[buf.startIndex..<headEnd.lowerBound], as: UTF8.self)
                self.respond(head: head, on: conn)
                return
            }
            if error != nil || done || buf.count > 256 * 1024 {
                conn.cancel()
                return
            }
            self.read(conn, buffer: buf)
        }
    }

    private func respond(head: String, on conn: NWConnection) {
        let firstLine = head.split(separator: "\r\n", maxSplits: 1, omittingEmptySubsequences: true)
            .first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            send(code: 400, body: Data("bad request".utf8), type: "text/plain; charset=utf-8", on: conn)
            return
        }
        let method = String(parts[0]).uppercased()
        var path = String(parts[1])
        if let q = path.firstIndex(of: "?") { path = String(path[path.startIndex..<q]) }
        path = path.removingPercentEncoding ?? path
        if path.isEmpty || path == "/" { path = "/index.html" }

        // 只认包内相对路径：逐段丢掉 . 与 ..，挡掉目录穿越
        let safe = path.split(separator: "/")
            .filter { $0 != "." && $0 != ".." }
            .joined(separator: "/")
        let file = root.appendingPathComponent(safe)

        guard FileManager.default.fileExists(atPath: file.path),
              let body = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            send(code: 404, body: Data("not found".utf8), type: "text/plain; charset=utf-8", on: conn)
            return
        }
        if method == "HEAD" {
            send(code: 200, body: Data(), type: mimeType(file.pathExtension), on: conn, declaredLength: body.count)
        } else {
            send(code: 200, body: body, type: mimeType(file.pathExtension), on: conn)
        }
    }

    private func send(code: Int, body: Data, type: String, on conn: NWConnection, declaredLength: Int? = nil) {
        var head = "HTTP/1.1 \(code) \(reason(code))\r\n"
        head += "Content-Type: \(type)\r\n"
        head += "Content-Length: \(declaredLength ?? body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func reason(_ code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 404: return "Not Found"
        default: return "OK"
        }
    }

    private func mimeType(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "webmanifest": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "woff2": return "font/woff2"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "ogg": return "audio/ogg"
        case "mp4": return "video/mp4"
        default: return "application/octet-stream"
        }
    }
}
