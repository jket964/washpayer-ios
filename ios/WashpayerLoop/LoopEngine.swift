import Foundation

/// 循环引擎（1:1 移植自 PC 版 tools/zero_loop_gui.py 的 LoopEngine）
///  - POST /user/startAction，attachParas.isTempPackage=false → 后付费 consume 单（余额 0 可起）
///  - 每单运行到墙钟 run 秒前主动 POST /user/stopCountDown，保持设备时长 <5 分钟 → 结算 0.00
///  - 立刻重起；金额 >0 或余额 <0 → 立即中止
final class LoopEngine {
    struct Config {
        var token: String
        var logical: String
        var devNo: String
        var port: Int
        var packageId: String
        var duration: Int
        var run: Int
        var poll: Int
        var retryGap: Int
        var maxFail: Int
        var maxOrders: Int

        init(token: String, logical: String, devNo: String, port: Int, packageId: String,
             duration: Int, run: Int, poll: Int, retryGap: Int = 4, maxFail: Int = 8,
             maxOrders: Int = 100000) {
            self.token = token
            self.logical = logical
            self.devNo = devNo
            self.port = port
            self.packageId = packageId
            self.duration = duration
            self.run = run
            self.poll = poll
            self.retryGap = retryGap
            self.maxFail = maxFail
            self.maxOrders = maxOrders
        }
    }

    private enum Rec {
        case auth
        case data([String: Any])
    }

    let cfg: Config
    let evDir: URL
    let logPath: URL
    let jsonlPath: URL
    let summaryPath: URL

    private let logCb: (String) -> Void
    private let startedAt = Date()
    private(set) var orders: [[String: Any]] = []
    private(set) var fails = 0
    private(set) var abortReason: String? = nil

    private let lock = NSLock()
    private var _stop = false
    private var _balance: Double? = nil
    private var _ordersSeen = 0
    private var _current: String? = nil

    init(cfg: Config, logCb: @escaping (String) -> Void) {
        self.cfg = cfg
        self.logCb = logCb
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let ev = docs.appendingPathComponent("evidence", isDirectory: true)
        try? fm.createDirectory(at: ev, withIntermediateDirectories: true)
        let ts = Fmt.ts()
        let lp = ev.appendingPathComponent("zero_loop_ios_\(ts).log")
        let jp = ev.appendingPathComponent("zero_loop_ios_\(ts).jsonl")
        let sp = ev.appendingPathComponent("zero_loop_ios_summary_\(ts).json")
        fm.createFile(atPath: lp.path, contents: nil, attributes: nil)
        fm.createFile(atPath: jp.path, contents: nil, attributes: nil)
        self.evDir = ev
        self.logPath = lp
        self.jsonlPath = jp
        self.summaryPath = sp
    }

    // MARK: - 线程安全状态

    func requestStop() {
        lock.lock()
        _stop = true
        lock.unlock()
    }

    private var stopRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _stop
    }

    func progressSnapshot() -> (balance: Double?, orders: Int, current: String?) {
        lock.lock()
        defer { lock.unlock() }
        return (_balance, _ordersSeen, _current)
    }

    private func updateProgress(balance: Double? = nil, hasBalance: Bool = false,
                                ordersSeen: Int? = nil, current: String? = nil) {
        lock.lock()
        if hasBalance { _balance = balance }
        if let ordersSeen = ordersSeen { _ordersSeen = ordersSeen }
        if let current = current { _current = current }
        lock.unlock()
    }

    // MARK: - 文件与日志

    private func appendFile(_ url: URL, _ text: String) {
        guard let data = text.data(using: .utf8) else { return }
        if let fh = try? FileHandle(forWritingTo: url) {
            defer { try? fh.close() }
            _ = try? fh.seekToEnd()
            try? fh.write(contentsOf: data)
        }
    }

    private func log(_ msg: String) {
        let line = "[\(Fmt.hms())] \(msg)"
        appendFile(logPath, line + "\n")
        logCb(line)
    }

    private func ev(_ obj: [String: Any]) {
        var o = obj
        o["t"] = Fmt.full()
        if let data = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8) {
            appendFile(jsonlPath, s + "\n")
        }
    }

    private func waitInterruptible(_ sec: Double) -> Bool {
        if sec <= 0 { return stopRequested }
        let end = Date().timeIntervalSince1970 + sec
        while Date().timeIntervalSince1970 < end {
            if stopRequested { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return stopRequested
    }

    // MARK: - 接口

    func fetchBalance() -> Double? {
        let (_, j) = Api.getJson("/user/assetSummary", token: cfg.token,
                                 params: ["logicalCode": cfg.logical], timeout: 20)
        guard let payload = j["payload"] as? [String: Any],
              let arr = payload["balanceSummary"] as? [[String: Any]],
              let first = arr.first,
              let v = first["value"] else {
            return nil
        }
        let val = Api.fnum(v, 0)
        updateProgress(balance: val, hasBalance: true)
        return val
    }

    private func fetchRecord(_ oid: String, _ ono: String) -> Rec {
        let (c, b) = Api.call(method: "GET", path: "/user/getConsumeRecord", token: cfg.token,
                              params: ["id": oid, "orderNo": ono], body: nil, timeout: 20)
        if c == 401 { return .auth }
        guard let d = b.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d),
              let dict = obj as? [String: Any] else {
            return .data([:])
        }
        let p = dict["payload"] as? [String: Any] ?? [:]
        return .data(p)
    }

    private func isEnd(_ rec: [String: Any]) -> Bool {
        guard let st = rec["orderStatus"] as? String else { return false }
        return st == "finished" || st == "cancelled" || st == "closed"
    }

    private func startOrder() -> (Any, [String: Any]?) {
        let now = Date().timeIntervalSince1970
        let t = Int(now)
        let ms = Int(now * 1000) % 1000
        let ap: [String: Any] = [
            "logicalCode": cfg.logical,
            "chargeIndex": String(cfg.port),
            "portName": String(cfg.port),
            "webType": "wechat_mini",
            "startKey": "loop-\(t)-\(ms)",
            "isTempPackage": false
        ]
        let body: [String: Any] = ["devNo": cfg.devNo, "packageId": cfg.packageId, "attachParas": ap]
        let (c, b) = Api.call(method: "POST", path: "/user/startAction", token: cfg.token,
                              params: nil, body: body, timeout: 60)
        if c == 401 { return ("AUTH", nil) }
        guard let d = b.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d),
              let j = obj as? [String: Any] else {
            return ("BAD", ["raw": String(b.prefix(300)), "http": c])
        }
        let p = j["payload"] as? [String: Any] ?? [:]
        var info: [String: Any] = ["http": c]
        if let v = j["description"] { info["desc"] = v } else { info["desc"] = NSNull() }
        if let v = p["orderId"] { info["orderId"] = v }
        if let v = p["outTradeNo"] { info["outTradeNo"] = v }
        if let v = p["orderType"] { info["orderType"] = v }
        if let v = j["result"] { return (v, info) }
        return (NSNull(), info)
    }

    private func stopOrder(_ ono: String) -> (Int, String) {
        let body: [String: Any] = [
            "logicalCode": cfg.logical,
            "chargeIndex": String(cfg.port),
            "orderNo": ono
        ]
        let (c, b) = Api.call(method: "POST", path: "/user/stopCountDown", token: cfg.token,
                              params: nil, body: body, timeout: 60)
        return (c, String(b.prefix(200)))
    }

    private func isResultOne(_ r: Any) -> Bool {
        if let n = r as? NSNumber { return n.intValue == 1 }
        if let s = r as? String { return s == "1" }
        return false
    }

    private func jsonText(_ obj: [String: Any]) -> String {
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return String(describing: obj)
    }

    private func stringOf(_ v: Any?) -> String {
        guard let v = v, !(v is NSNull) else { return "-" }
        if let s = v as? String { return s.isEmpty ? "-" : s }
        if let n = v as? NSNumber { return n.stringValue }
        return "\(v)"
    }

    // MARK: - 主循环

    func cycle() -> [String: Any] {
        let cfg = self.cfg
        let deadline = Date().timeIntervalSince1970 + Double(cfg.duration)
        log("启动: 设备=\(cfg.logical) 端口=\(cfg.port) 套餐=\(cfg.packageId) token=内置Token 时长=\(cfg.duration)s 单笔墙钟=\(cfg.run)s 轮询=\(cfg.poll)s 证据=\(evDir.path)")
        if cfg.duration <= 0 {
            log("duration<=0：不发起任何订单，仅自检后退出")
        }

        while Date().timeIntervalSince1970 < deadline && orders.count < cfg.maxOrders {
            if stopRequested {
                abortReason = "用户停止"
                break
            }
            let bal = fetchBalance()
            if bal == nil || bal! < 0 {
                abortReason = "余额为负或查询失败: \(bal == nil ? "nil" : String(format: "%.2f", bal!))"
                log("ABORT: " + abortReason!)
                break
            }

            let (res, maybeInfo) = startOrder()
            let info: [String: Any] = maybeInfo ?? [:]
            if let rs = res as? String, rs == "AUTH" {
                abortReason = "token 401（请更新 token）"
                log("ABORT: " + abortReason!)
                break
            }
            let ono = info["outTradeNo"] as? String ?? ""
            if !isResultOne(res) || ono.isEmpty {
                fails += 1
                log("起单失败 (\(fails)/\(cfg.maxFail)): result=\(res) \(String(jsonText(info).prefix(200)))")
                ev(["type": "start_fail", "result": res, "info": info])
                if fails >= cfg.maxFail {
                    abortReason = "连续起单失败 \(fails) 次"
                    log("ABORT: " + abortReason!)
                    break
                }
                if waitInterruptible(Double(cfg.retryGap)) {
                    abortReason = "用户停止"
                    break
                }
                continue
            }
            fails = 0
            let oid = info["orderId"] as? String ?? ""
            let t0 = Date().timeIntervalSince1970
            let bal0 = fetchBalance()
            updateProgress(ordersSeen: orders.count + 1, current: String(ono.suffix(3)))
            log("START #\(orders.count + 1) \(String(ono.suffix(3))) id=\(oid) 余额=\(Fmt.opt(bal0))")
            ev(["type": "start", "idx": orders.count + 1, "orderId": oid, "orderNo": ono, "bal": Fmt.orNull(bal0)])

            var endedEarly = false
            while true {
                let now = Date().timeIntervalSince1970
                if now - t0 >= Double(cfg.run) { break }
                if stopRequested {
                    abortReason = "用户停止"
                    break
                }
                let wait = min(Double(cfg.poll), max(0.5, t0 + Double(cfg.run) - now))
                if waitInterruptible(wait) {
                    abortReason = "用户停止"
                    break
                }
                let recRes = fetchRecord(oid, ono)
                if case .auth = recRes {
                    abortReason = "token 401（轮询）"
                    log("ABORT: " + abortReason!)
                    break
                }
                if case .data(let rec) = recRes, isEnd(rec) {
                    endedEarly = true
                    break
                }
            }
            if let ar = abortReason {
                if ar == "用户停止" {
                    log("收到停止指令：立即停止当前订单并结算")
                }
                break
            }

            if !endedEarly {
                let (c, b) = stopOrder(ono)
                let wall = Date().timeIntervalSince1970 - t0
                log(String(format: "  主动停止 (墙钟 %.0fs) -> http=%d %@", wall, c, String(b.prefix(120))))
                ev(["type": "self_stop", "orderNo": ono, "wall": Fmt.round2(wall), "resp": String(b.prefix(200))])
                let tWait = Date().timeIntervalSince1970
                while Date().timeIntervalSince1970 - tWait < 75 {
                    if waitInterruptible(3) { break }
                    let recRes = fetchRecord(oid, ono)
                    if case .auth = recRes {
                        abortReason = "token 401（等待结算）"
                        log("ABORT: " + abortReason!)
                        break
                    }
                    if case .data(let rec) = recRes, isEnd(rec) { break }
                }
                if abortReason != nil { break }
            }

            let finalRes = fetchRecord(oid, ono)
            if case .auth = finalRes {
                abortReason = "token 401（最终结算）"
                log("ABORT: " + abortReason!)
                break
            }
            var rec: [String: Any] = [:]
            if case .data(let d) = finalRes { rec = d }
            let dur = Api.fnum(rec["duration"], 0)
            let pwr = Api.fnum(rec["maxOrderPower"], 0)
            var amt = Api.fnum(rec["amount"], 0)
            if let v = rec["order_amount"], !(v is NSNull) {
                amt = Api.fnum(v, 0)
            }
            let reason = rec["reason"] as? String ?? ""
            let bal1 = fetchBalance()
            let t1 = Date().timeIntervalSince1970
            let estKwh = Fmt.round4(pwr / 1000.0 * dur / 60.0)
            let order: [String: Any] = [
                "idx": orders.count + 1,
                "orderId": oid,
                "orderNo": ono,
                "startEpoch": Int(t0),
                "endEpoch": Int(t1),
                "wallSec": Fmt.round2(t1 - t0),
                "durationMin": dur,
                "maxPowerW": pwr,
                "orderAmount": amt,
                "reason": reason,
                "endedEarly": endedEarly,
                "balBefore": Fmt.orNull(bal0),
                "balAfter": Fmt.orNull(bal1),
                "estKwh": estKwh
            ]
            orders.append(order)
            log(String(format: "END   #%d %@ 时长=%@min 功率=%@W 金额=%.2f 原因=%@ 墙钟=%.0fs 余额 %@->%@ 估算=%.4fkWh",
                       orders.count, String(ono.suffix(3)), String(dur), String(pwr), amt,
                       reason.isEmpty ? "-" : reason, t1 - t0, Fmt.opt(bal0), Fmt.opt(bal1), estKwh))
            var evObj = order
            evObj["type"] = "end"
            ev(evObj)

            if amt > 0 || (bal1 != nil && bal1! < 0) {
                abortReason = String(format: "订单被计费 amount=%.2f 余额=%@", amt, Fmt.opt(bal1))
                log("ABORT: " + abortReason!)
                break
            }
            if Date().timeIntervalSince1970 >= deadline { break }
        }

        // 收尾：停止仍在运行的订单（用户停止 / 异常中断时）
        if !orders.isEmpty, let lastIdx = orders.indices.last {
            var last = orders[lastIdx]
            let lastOid = last["orderId"] as? String ?? ""
            let lastOno = last["orderNo"] as? String ?? ""
            let recRes = fetchRecord(lastOid, lastOno)
            if case .data(let rec) = recRes {
                if !rec.isEmpty && !isEnd(rec) {
                    log("收尾：停止活跃订单 \(lastOno)")
                    let (sc, sb) = stopOrder(lastOno)
                    log("  STOP -> \(sc) \(sb)")
                    Thread.sleep(forTimeInterval: 12)
                    let rec2Res = fetchRecord(lastOid, lastOno)
                    var rec2: [String: Any] = [:]
                    if case .data(let d2) = rec2Res { rec2 = d2 }
                    if let r = rec2["reason"] as? String, !r.isEmpty { last["reason"] = r }
                    if let v = rec2["order_amount"], !(v is NSNull) {
                        last["orderAmount"] = Api.fnum(v, 0)
                    } else if let v = rec2["amount"], !(v is NSNull) {
                        last["orderAmount"] = Api.fnum(v, 0)
                    }
                    if let v = rec2["duration"], !(v is NSNull) {
                        last["durationMin"] = Api.fnum(v, 0)
                    }
                    if let v = rec2["maxOrderPower"], !(v is NSNull) {
                        last["maxPowerW"] = Api.fnum(v, 0)
                    }
                    last["balAfter"] = Fmt.orNull(fetchBalance())
                    orders[lastIdx] = last
                    var evObj = last
                    evObj["type"] = "end_cleanup"
                    ev(evObj)
                }
            }
        }

        var totMin = 0.0
        var totKwh = 0.0
        var totAmt = 0.0
        var billed = 0
        for o in orders {
            totMin += Api.fnum(o["durationMin"], 0)
            totKwh += Api.fnum(o["estKwh"], 0)
            let a = Api.fnum(o["orderAmount"], 0)
            totAmt += a
            if a > 0 { billed += 1 }
        }
        let finalBal = fetchBalance()
        let elapsed = Int(Date().timeIntervalSince(startedAt))
        let summary: [String: Any] = [
            "generatedAt": Fmt.full(),
            "app": APP_NAME,
            "ver": APP_VER,
            "platform": "ios",
            "logicalCode": cfg.logical,
            "devNo": cfg.devNo,
            "token": "builtin",
            "port": cfg.port,
            "packageId": cfg.packageId,
            "runSec": cfg.run,
            "pollSec": cfg.poll,
            "elapsedSec": elapsed,
            "orderCount": orders.count,
            "totalChargeMinutes": Fmt.round2(totMin),
            "totalEstKwh": Fmt.round4(totKwh),
            "totalOrderAmount": Fmt.round2(totAmt),
            "billedOrders": billed,
            "abortReason": Fmt.orNull(abortReason),
            "finalBalance": Fmt.orNull(finalBal),
            "logFile": logPath.path,
            "jsonlFile": jsonlPath.path,
            "summaryPath": summaryPath.path,
            "orders": orders
        ]
        if let data = try? JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: summaryPath, options: .atomic)
        }
        log(String(format: "SUMMARY 订单数=%d 合计时长=%.1fmin 估算=%.4fkWh 金额合计=%.2f 中止=%@ 最终余额=%@",
                   orders.count, totMin, totKwh, totAmt, abortReason ?? "无", Fmt.opt(finalBal)))
        log("汇总文件: \(summaryPath.path)")
        updateProgress(ordersSeen: orders.count, current: nil)
        return summary
    }
}
