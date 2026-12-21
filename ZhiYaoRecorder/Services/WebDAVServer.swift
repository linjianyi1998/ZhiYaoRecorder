import Foundation
import Network

/// 零依赖轻量级本地 HTTP / 基础 WebDAV 服务器（用于局域网浏览器访问与下载录音）
final class WebDAVServer: ObservableObject {
    static let shared = WebDAVServer()

    @Published var isRunning: Bool = false
    @Published var serverURL: String = ""
    @Published var statusText: String = "未启动"

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.zhiyao.recorder.webdav")
    private var rootDirectory: URL { RecordingStore.recordingsDirectory() }

    private init() {}

    func start(port: Int = 8080) {
        stop()
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(max(1024, min(65535, port)))) else {
            statusText = "端口无效"
            return
        }
        do {
            let listener = try NWListener(using: .tcp, on: nwPort)
            listener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        let ip = Self.localIPAddress() ?? "127.0.0.1"
                        self.serverURL = "http://\(ip):\(port)/"
                        self.statusText = "运行中"
                    case .failed(let err):
                        self.isRunning = false
                        self.statusText = "启动失败: \(err.localizedDescription)"
                    case .cancelled:
                        self.isRunning = false
                        self.statusText = "已停止"
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection: connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            DispatchQueue.main.async {
                self.isRunning = false
                self.statusText = "启动异常: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        DispatchQueue.main.async {
            self.isRunning = false
            self.serverURL = ""
            self.statusText = "未启动"
        }
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self = self, let data = data, let raw = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let firstLine = raw.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                connection.cancel()
                return
            }
            let method = String(parts[0]).uppercased()
            let rawPath = String(parts[1]).removingPercentEncoding ?? String(parts[1])
            let cleanPath = rawPath.split(separator: "?").first.map(String.init) ?? "/"

            if method == "OPTIONS" {
                let headers = "HTTP/1.1 200 OK\r\nDAV: 1,2\r\nAllow: OPTIONS, GET, HEAD, PROPFIND\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                self.send(headers.data(using: .utf8)!, over: connection)
                return
            }

            if cleanPath == "/" || cleanPath == "/index.html" {
                if method == "PROPFIND" {
                    let xml = self.buildPropfindXML()
                    let body = xml.data(using: .utf8) ?? Data()
                    let headers = "HTTP/1.1 207 Multi-Status\r\nContent-Type: application/xml; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    var response = headers.data(using: .utf8)!
                    response.append(body)
                    self.send(response, over: connection)
                } else {
                    let html = self.buildIndexHTML()
                    let body = html.data(using: .utf8) ?? Data()
                    let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    var response = headers.data(using: .utf8)!
                    response.append(body)
                    self.send(response, over: connection)
                }
                return
            }

            let fileName = (cleanPath as NSString).lastPathComponent
            let fileURL = self.rootDirectory.appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path),
                  let fileData = try? Data(contentsOf: fileURL) else {
                let body = "404 Not Found".data(using: .utf8)!
                let headers = "HTTP/1.1 404 Not Found\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                var response = headers.data(using: .utf8)!
                response.append(body)
                self.send(response, over: connection)
                return
            }

            let mime = self.mimeType(for: fileURL.pathExtension.lowercased())
            let headers = "HTTP/1.1 200 OK\r\nContent-Type: \(mime)\r\nContent-Disposition: attachment; filename=\"\(fileName)\"\r\nContent-Length: \(fileData.count)\r\nConnection: close\r\n\r\n"
            var response = headers.data(using: .utf8)!
            if method != "HEAD" {
                response.append(fileData)
            }
            self.send(response, over: connection)
        }
    }

    private func send(_ data: Data, over connection: NWConnection) {
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func buildIndexHTML() -> String {
        let files = (try? FileManager.default.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: [.fileSizeKey, .creationDateKey], options: .skipsHiddenFiles)) ?? []
        let audioFiles = files.filter { ["m4a", "wav", "caf", "mp3"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }

        var rows = ""
        for f in audioFiles {
            let attrs = try? f.resourceValues(forKeys: [.fileSizeKey])
            let sizeKB = (attrs?.fileSize ?? 0) / 1024
            let name = f.lastPathComponent
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
            rows += "<li><a href=\"/\(encoded)\">\(name)</a> <span>\(sizeKB) KB</span></li>"
        }
        if rows.isEmpty {
            rows = "<li class=\"empty\">暂无可导出的录音文件</li>"
        }

        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>知遥录音 · 局域网导出</title>
        <style>
        body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#f4f7fb;color:#1b2430;margin:0;padding:24px;}
        .card{max-width:680px;margin:0 auto;background:#fff;border-radius:16px;padding:20px;box-shadow:0 8px 24px rgba(15,40,80,.08);}
        h1{margin:0 0 6px;font-size:22px;}
        p{margin:0 0 18px;color:#64748b;font-size:13px;}
        ul{list-style:none;padding:0;margin:0;}
        li{display:flex;justify-content:space-between;align-items:center;padding:12px 10px;border-bottom:1px solid #eef2f6;}
        li:last-child{border-bottom:none;}
        a{color:#155ea8;text-decoration:none;font-weight:600;word-break:break-all;}
        span{color:#94a3b8;font-size:12px;margin-left:12px;white-space:nowrap;}
        .empty{color:#94a3b8;justify-content:center;}
        footer{text-align:center;margin-top:16px;font-size:12px;color:#94a3b8;}
        </style>
        </head>
        <body>
        <div class="card">
        <h1>知遥录音 · 局域网导出</h1>
        <p>共 \(audioFiles.count) 个音频文件 · 点击即可下载到电脑或浏览器保存</p>
        <ul>\(rows)</ul>
        </div>
        <footer>「知遥」倾情献制 · GitHub: linjianyi1998</footer>
        </body>
        </html>
        """
    }

    private func buildPropfindXML() -> String {
        let files = (try? FileManager.default.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)) ?? []
        var items = ""
        for f in files where ["m4a", "wav", "caf", "mp3"].contains(f.pathExtension.lowercased()) {
            let size = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let name = f.lastPathComponent
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
            items += """
            <D:response>
              <D:href>/\(encoded)</D:href>
              <D:propstat>
                <D:prop>
                  <D:displayname>\(name)</D:displayname>
                  <D:getcontentlength>\(size)</D:getcontentlength>
                </D:prop>
                <D:status>HTTP/1.1 200 OK</D:status>
              </D:propstat>
            </D:response>
            """
        }
        return """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/</D:href>
            <D:propstat>
              <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
          \(items)
        </D:multistatus>
        """
    }

    private func mimeType(for ext: String) -> String {
        switch ext {
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "caf": return "audio/x-caf"
        case "mp3": return "audio/mpeg"
        default: return "application/octet-stream"
        }
    }

    static func localIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0 {
            var ptr = ifaddr
            while ptr != nil {
                defer { ptr = ptr?.pointee.ifa_next }
                guard let interface = ptr?.pointee else { continue }
                let addrFamily = interface.ifa_addr.pointee.sa_family
                if addrFamily == UInt8(AF_INET) {
                    let name = String(cString: interface.ifa_name)
                    if name == "en0" || name == "en2" || name == "pdp_ip0" {
                        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        getnameinfo(
                            interface.ifa_addr,
                            socklen_t(interface.ifa_addr.pointee.sa_len),
                            &hostname,
                            socklen_t(hostname.count),
                            nil,
                            socklen_t(0),
                            NI_NUMERICHOST
                        )
                        address = String(cString: hostname)
                        if name == "en0" { break }
                    }
                }
            }
            freeifaddrs(ifaddr)
        }
        return address
    }
}
