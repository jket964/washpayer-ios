import UIKit

final class MainViewController: UIViewController, UITextFieldDelegate {

    // MARK: - 状态

    private let devices = DEVICES
    private var selectedDevice = 0
    private var engine: LoopEngine?
    private var running = false
    private let defaults = UserDefaults.standard

    // MARK: - 控件

    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let deviceControl = UISegmentedControl(items: DEVICES.map { $0.shortName })
    private let devInfoLabel = UILabel()
    private let tokenField = UITextField()
    private let portField = UITextField()
    private let pkgField = UITextField()
    private let minField = UITextField()
    private let runField = UITextField()
    private let pollField = UITextField()
    private let refreshBtn = UIButton(type: .system)
    private let startBtn = UIButton(type: .system)
    private let stopBtn = UIButton(type: .system)
    private let stateLabel = UILabel()
    private let statusLabel = UILabel()
    private let logView = UITextView()
    private let footerLabel = UILabel()

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        buildUI()
        applyDevice(0)
        let tap = UITapGestureRecognizer(target: self, action: #selector(endEditing))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .default }

    // MARK: - 构建界面

    private func makeLabel(_ text: String, size: CGFloat, color: UIColor = .label, bold: Bool = false) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
        l.textColor = color
        l.numberOfLines = 0
        return l
    }

    private func makeField(_ text: String, numeric: Bool = true, fontSize: CGFloat = 14) -> UITextField {
        let f = UITextField()
        f.text = text
        f.font = UIFont.systemFont(ofSize: fontSize)
        f.borderStyle = .roundedRect
        f.keyboardType = numeric ? .numbersAndPunctuation : .default
        f.autocapitalizationType = .none
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.returnKeyType = .done
        f.delegate = self
        f.heightAnchor.constraint(equalToConstant: 36).isActive = true
        return f
    }

    private func styleFilled(_ b: UIButton, title: String, color: UIColor) {
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        b.backgroundColor = color
        b.layer.cornerRadius = 8
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
    }

    private func paramCell(_ title: String, _ field: UITextField) -> UIView {
        let l = makeLabel(title, size: 12, color: .secondaryLabel)
        let s = UIStackView(arrangedSubviews: [l, field])
        s.axis = .vertical
        s.spacing = 2
        return s
    }

    private func buildUI() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)

        content.translatesAutoresizingMaskIntoConstraints = false
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = 8
        content.isLayoutMarginsRelativeArrangement = true
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 24, trailing: 14)
        scroll.addSubview(content)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])

        content.addArrangedSubview(makeLabel("零余额循环充电 v\(APP_VER)", size: 21, bold: true))
        content.addArrangedSubview(makeLabel("washpayer · 后付费 consume + 单笔 <5 分钟主动停 → 0.00 结算", size: 12, color: .secondaryLabel))

        deviceControl.selectedSegmentIndex = 0
        deviceControl.addTarget(self, action: #selector(onDeviceChange), for: .valueChanged)
        content.addArrangedSubview(deviceControl)

        devInfoLabel.font = UIFont.systemFont(ofSize: 12)
        devInfoLabel.textColor = .secondaryLabel
        devInfoLabel.numberOfLines = 0
        content.addArrangedSubview(devInfoLabel)

        refreshBtn.setTitle("刷新端口状态", for: .normal)
        refreshBtn.setTitleColor(.systemBlue, for: .normal)
        refreshBtn.titleLabel?.font = UIFont.systemFont(ofSize: 14)
        refreshBtn.backgroundColor = .secondarySystemBackground
        refreshBtn.layer.cornerRadius = 8
        refreshBtn.heightAnchor.constraint(equalToConstant: 36).isActive = true
        refreshBtn.addTarget(self, action: #selector(refreshPorts), for: .touchUpInside)
        content.addArrangedSubview(refreshBtn)

        content.addArrangedSubview(makeLabel("Token（已内置当前 token；返回 401 时粘贴新的，自动保存）", size: 12, color: .secondaryLabel))
        let saved = defaults.string(forKey: "washpayer_token")
        let initialToken: String
        if let s = saved, !s.isEmpty { initialToken = s } else { initialToken = DefaultToken.value }
        tokenField.text = initialToken
        tokenField.font = UIFont.systemFont(ofSize: 11)
        tokenField.borderStyle = .roundedRect
        tokenField.keyboardType = .default
        tokenField.autocapitalizationType = .none
        tokenField.autocorrectionType = .no
        tokenField.spellCheckingType = .no
        tokenField.returnKeyType = .done
        tokenField.delegate = self
        tokenField.heightAnchor.constraint(equalToConstant: 40).isActive = true
        content.addArrangedSubview(tokenField)

        portField.text = devices[0].port
        pkgField.text = devices[0].pkg
        minField.text = "30"
        runField.text = "210"
        pollField.text = "8"
        portField.font = UIFont.systemFont(ofSize: 14)
        pkgField.font = UIFont.systemFont(ofSize: 14)
        minField.font = UIFont.systemFont(ofSize: 14)
        runField.font = UIFont.systemFont(ofSize: 14)
        pollField.font = UIFont.systemFont(ofSize: 14)
        for f in [portField, pkgField, minField, runField, pollField] {
            f.borderStyle = .roundedRect
            f.keyboardType = .numbersAndPunctuation
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
            f.returnKeyType = .done
            f.delegate = self
            f.heightAnchor.constraint(equalToConstant: 36).isActive = true
        }

        let row1 = UIStackView(arrangedSubviews: [
            paramCell("端口", portField),
            paramCell("套餐ID", pkgField),
            paramCell("轮询(秒)", pollField)
        ])
        row1.axis = .horizontal
        row1.spacing = 8
        row1.distribution = .fillEqually
        content.addArrangedSubview(row1)

        let row2 = UIStackView(arrangedSubviews: [
            paramCell("总时长(分钟)", minField),
            paramCell("单笔墙钟(秒)", runField)
        ])
        row2.axis = .horizontal
        row2.spacing = 8
        row2.distribution = .fillEqually
        content.addArrangedSubview(row2)

        content.addArrangedSubview(makeLabel("安全约束：单笔墙钟必须在 60–270 秒之间（默认 210 → 设备时长约 4.0 分钟 → 结算 0.00）；订单被计费或余额变负立即中止。", size: 12, color: .systemOrange))

        styleFilled(startBtn, title: "开始循环", color: UIColor(red: 0.12, green: 0.48, blue: 0.30, alpha: 1.0))
        styleFilled(stopBtn, title: "停止", color: UIColor(red: 0.70, green: 0.23, blue: 0.23, alpha: 1.0))
        stopBtn.isEnabled = false
        startBtn.addTarget(self, action: #selector(onStart), for: .touchUpInside)
        stopBtn.addTarget(self, action: #selector(onStop), for: .touchUpInside)
        let btnRow = UIStackView(arrangedSubviews: [startBtn, stopBtn])
        btnRow.axis = .horizontal
        btnRow.spacing = 10
        btnRow.distribution = .fillEqually
        content.addArrangedSubview(btnRow)

        stateLabel.text = "空闲"
        stateLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        stateLabel.textColor = UIColor(red: 0.12, green: 0.35, blue: 0.54, alpha: 1.0)
        content.addArrangedSubview(stateLabel)

        statusLabel.text = "余额: -   已跑订单: 0   当前订单: -"
        statusLabel.font = UIFont.systemFont(ofSize: 13)
        statusLabel.numberOfLines = 0
        content.addArrangedSubview(statusLabel)

        logView.isEditable = false
        logView.font = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.backgroundColor = .secondarySystemBackground
        logView.layer.cornerRadius = 6
        logView.textContainerInset = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)
        logView.heightAnchor.constraint(equalToConstant: 340).isActive = true
        content.addArrangedSubview(logView)

        footerLabel.text = "证据目录: Documents/evidence（可在系统「文件」App 里查看）"
        footerLabel.font = UIFont.systemFont(ofSize: 11)
        footerLabel.textColor = .secondaryLabel
        footerLabel.numberOfLines = 0
        content.addArrangedSubview(footerLabel)
    }

    // MARK: - 设备

    private func applyDevice(_ index: Int) {
        var idx = index
        if idx < 0 { idx = 0 }
        if idx >= devices.count { idx = devices.count - 1 }
        selectedDevice = idx
        let d = devices[idx]
        portField.text = d.port
        pkgField.text = d.pkg
        devInfoLabel.text = "logicalCode=\(d.logical)  devNo=\(d.devNo)  端口 1-\(d.ports)"
    }

    @objc private func onDeviceChange() {
        applyDevice(deviceControl.selectedSegmentIndex)
        let d = devices[selectedDevice]
        appendLog("[\(Fmt.hms())] 切换设备: \(d.name) (logicalCode=\(d.logical) devNo=\(d.devNo) 端口=\(d.port) 套餐=\(d.pkg))")
    }

    // MARK: - 刷新端口

    @objc private func refreshPorts() {
        let d = devices[selectedDevice]
        let tok = (tokenField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if tok.isEmpty {
            showAlert("提示", "Token 为空")
            return
        }
        appendLog("[\(Fmt.hms())] 查询端口状态 \(d.logical) ...")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let (c, j) = Api.getJson("/user/device/refreshPortStatus", token: tok,
                                     params: ["logicalCode": d.logical], timeout: 20)
            let payload = j["payload"] as? [String: Any]
            let devType = payload?["devType"] as? [String: Any]
            let ci = devType?["chargeIndex"] as? [String: Any]
            DispatchQueue.main.async {
                guard let ci = ci else {
                    self?.showAlert("刷新端口失败", "(http=\(c)) \(String(describing: j).prefix(200))")
                    return
                }
                var idle: [String] = []
                var busy: [String] = []
                var other: [String] = []
                let keys = ci.keys.sorted { a, b in
                    let ai = Int(a) ?? 999
                    let bi = Int(b) ?? 999
                    if ai != bi { return ai < bi }
                    return a < b
                }
                for k in keys {
                    let v = ci[k]
                    var st: Any? = v
                    if let dv = v as? [String: Any] { st = dv["status"] }
                    let stStr: String
                    if let s = st as? String { stStr = s } else { stStr = "\(String(describing: st))" }
                    if stStr == "idle" {
                        idle.append(k)
                    } else if stStr == "busy" {
                        busy.append(k)
                    } else {
                        other.append("\(k)=\(stStr)")
                    }
                }
                let idleStr = idle.isEmpty ? "-" : idle.joined(separator: ", ")
                let busyStr = busy.isEmpty ? "-" : busy.joined(separator: ", ")
                var msg = "设备 \(d.logical) 端口状态\n空闲: \(idleStr)\n占用: \(busyStr)"
                if !other.isEmpty { msg += "\n其他: " + other.joined(separator: ", ") }
                self?.devInfoLabel.text = "空闲口: \(idle.isEmpty ? "-" : idle.joined(separator: ",")) / 共 \(ci.count) 口"
                self?.appendLog("[\(Fmt.hms())] " + msg.replacingOccurrences(of: "\n", with: " | "))
                self?.showAlert("端口状态", msg + "\n\n（把车插到空闲口后，在「端口」里填对应编号）")
            }
        }
    }

    // MARK: - 开始 / 停止

    @objc private func onStart() {
        if running { return }
        endEditing()
        let d = devices[selectedDevice]
        guard let port = Int((portField.text ?? "").trimmingCharacters(in: .whitespaces)) else {
            showAlert("参数错误", "端口必须是数字")
            return
        }
        if port < 1 || port > d.ports {
            showAlert("参数错误", "端口范围 1-\(d.ports)（设备 \(d.logical)）")
            return
        }
        let pkgRaw = (pkgField.text ?? "").trimmingCharacters(in: .whitespaces)
        let pkg = pkgRaw.isEmpty ? "2" : pkgRaw
        guard let minutes = Double((minField.text ?? "").trimmingCharacters(in: .whitespaces)) else {
            showAlert("参数错误", "总时长必须是数字")
            return
        }
        if minutes < 0 || minutes > 1440 {
            showAlert("参数错误", "总时长范围 0-1440 分钟")
            return
        }
        guard let run = Int((runField.text ?? "").trimmingCharacters(in: .whitespaces)) else {
            showAlert("参数错误", "单笔墙钟必须是整数")
            return
        }
        if run < 60 || run > 270 {
            showAlert("参数错误", "单笔墙钟需在 60-270 秒之间（必须 <300 秒，防止跨 5 分钟计费）")
            return
        }
        guard let poll = Int((pollField.text ?? "").trimmingCharacters(in: .whitespaces)) else {
            showAlert("参数错误", "轮询必须是整数")
            return
        }
        if poll < 2 || poll > 60 {
            showAlert("参数错误", "轮询 2-60 秒")
            return
        }
        let token = (tokenField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty {
            showAlert("参数错误", "Token 为空")
            return
        }

        if run > 240 {
            let a = UIAlertController(title: "确认", message: "单笔墙钟 \(run) 秒接近 5 分钟边界（含设备上报误差），可能产生 0.03 元计费并导致负余额，仍要继续吗？", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
            a.addAction(UIAlertAction(title: "继续", style: .destructive, handler: { [weak self] _ in
                self?.beginLoop(token: token, device: d, port: port, pkg: pkg, minutes: minutes, run: run, poll: poll)
            }))
            present(a, animated: true)
            return
        }
        beginLoop(token: token, device: d, port: port, pkg: pkg, minutes: minutes, run: run, poll: poll)
    }

    private func beginLoop(token: String, device d: DeviceInfo, port: Int, pkg: String,
                           minutes: Double, run: Int, poll: Int) {
        defaults.set(token, forKey: "washpayer_token")
        let cfg = LoopEngine.Config(token: token, logical: d.logical, devNo: d.devNo, port: port,
                                    packageId: pkg, duration: Int(minutes * 60), run: run, poll: poll)
        running = true
        appendLog("")
        stateLabel.text = "运行中"
        startBtn.isEnabled = false
        stopBtn.isEnabled = true
        statusLabel.text = "余额: -   已跑订单: 0   当前订单: -"

        let eng = LoopEngine(cfg: cfg) { [weak self] line in
            DispatchQueue.main.async {
                self?.onEngineLog(line)
            }
        }
        engine = eng
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let summary = eng.cycle()
            DispatchQueue.main.async {
                self?.onFinished(summary)
            }
        }
    }

    @objc private func onStop() {
        guard let eng = engine, running else { return }
        eng.requestStop()
        stateLabel.text = "正在停止…"
        stopBtn.isEnabled = false
        appendLog("[\(Fmt.hms())] [按钮] 请求停止：将立即停止当前订单并按 <5 分钟结算")
    }

    private func onEngineLog(_ line: String) {
        appendLog(line)
        if let eng = engine {
            let p = eng.progressSnapshot()
            let balStr = p.balance == nil ? "-" : String(format: "%.2f", p.balance!)
            let cur = p.current == nil ? "-" : "…" + p.current!
            statusLabel.text = "余额: \(balStr)   已跑订单: \(p.orders)   当前订单: \(cur)"
        }
    }

    private func onFinished(_ s: [String: Any]) {
        running = false
        stateLabel.text = "已完成"
        startBtn.isEnabled = true
        stopBtn.isEnabled = false
        let oc = s["orderCount"] as? Int ?? 0
        let fbStr = valueOrDash(s["finalBalance"])
        statusLabel.text = "余额: \(fbStr)   已跑订单: \(oc)   当前订单: -"
        let msg = "循环结束\n订单数: \(oc)\n合计时长: \(valueOrDash(s["totalChargeMinutes"])) 分钟\n估算电量: \(valueOrDash(s["totalEstKwh"])) kWh\n金额合计: \(valueOrDash(s["totalOrderAmount"])) 元\n中止原因: \(valueOrDash(s["abortReason"]))\n最终余额: \(fbStr)\n\n汇总: \(valueOrDash(s["summaryPath"]))"
        showAlert("循环结束", msg)
        appendLog("[\(Fmt.hms())] 循环结束 订单数=\(oc) 余额=\(fbStr)")
    }

    private func valueOrDash(_ v: Any?) -> String {
        guard let v = v, !(v is NSNull) else { return "-" }
        if let s = v as? String { return s.isEmpty ? "-" : s }
        if let n = v as? NSNumber { return n.stringValue }
        return "\(v)"
    }

    // MARK: - 日志 / 提示

    private func appendLog(_ line: String) {
        if line.isEmpty {
            logView.text += "\n"
            return
        }
        logView.text += line + "\n"
        let end = NSRange(location: (logView.text as NSString).length, length: 0)
        logView.scrollRangeToVisible(end)
    }

    private func showAlert(_ title: String, _ message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default, handler: nil))
        if presentedViewController != nil {
            dismiss(animated: false, completion: { [weak self] in
                self?.present(a, animated: true)
            })
        } else {
            present(a, animated: true)
        }
    }

    // MARK: - 键盘

    @objc private func endEditing() {
        view.endEditing(true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
