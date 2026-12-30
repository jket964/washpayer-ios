import Foundation

/// 同步 HTTP 封装（1:1 对齐 PC 版 tools/zero_loop_gui.py）：
///  - URLSession ephemeral，connectionProxyDictionary = [:] 强制直连，忽略系统/WiFi 代理
///  - 返回 (HTTP 状态码, 响应文本)；网络错误返回 (-1, 错误描述)
final class ApiResultBox {
    var status = -1
    var text = ""
    var err: String? = nil
}

enum Api {
    static func call(method: String, path: String, token: String?, params: [String: String]? = nil,
                     body: [String: Any]? = nil, timeout: TimeInterval = 30) -> (Int, String) {
        var urlString = BASE_URL + path
        if let params = params, !params.isEmpty {
            var comps = URLComponents(string: urlString)
            comps?.queryItems = params.keys.sorted().map { URLQueryItem(name: $0, value: params[$0]) }
            if let u = comps?.url { urlString = u.absoluteString }
        }
        guard let url = URL(string: urlString) else { return (-1, "bad url") }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("wechat_mini", forHTTPHeaderField: "platform")
        req.setValue(UA, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            if let data = try? JSONSerialization.data(withJSONObject: body, options: []) {
                req.httpBody = data
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }
        if let token = token, !token.isEmpty {
            req.setValue("miniw", forHTTPHeaderField: "jwt-auth-domain")
            req.setValue(token, forHTTPHeaderField: "jwt-token")
            req.setValue("https://servicewechat.com/\(APPID)/42/page-frame.html", forHTTPHeaderField: "Referer")
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.connectionProxyDictionary = [:]
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 5
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        let sem = DispatchSemaphore(value: 0)
        let box = ApiResultBox()
        session.dataTask(with: req) { data, resp, err in
            if let err = err { box.err = err.localizedDescription }
            if let http = resp as? HTTPURLResponse { box.status = http.statusCode }
            if let data = data { box.text = String(data: data, encoding: .utf8) ?? "" }
            sem.signal()
        }.resume()

        let waited = sem.wait(timeout: .now() + timeout + 10)
        if waited == .timedOut { return (-1, "timeout") }
        if box.status == -1, let e = box.err { return (-1, e) }
        if box.status == -1 { return (-1, "no response") }
        return (box.status, box.text)
    }

    static func json(_ s: String) -> [String: Any] {
        guard let d = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d, options: []),
              let dict = obj as? [String: Any] else {
            return ["raw": String(s.prefix(400))]
        }
        return dict
    }

    static func getJson(_ path: String, token: String?, params: [String: String]? = nil,
                        timeout: TimeInterval = 20) -> (Int, [String: Any]) {
        let (c, b) = call(method: "GET", path: path, token: token, params: params, body: nil, timeout: timeout)
        return (c, json(b))
    }

    static func fnum(_ v: Any?, _ def: Double = 0) -> Double {
        if v == nil || v is NSNull { return def }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String {
            let t = s.replacingOccurrences(of: "元", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(t) ?? def
        }
        return def
    }
}
