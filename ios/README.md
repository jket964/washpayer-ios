# 零元循环充电 · iOS 移植版（WashpayerLoop v1.2）

PC 版 `dist/ZeroBalanceLoop_v1.2.exe`（源码 `tools/zero_loop_gui.py`）的 1:1 iOS 移植。
纯 Swift + UIKit 程序化界面，无第三方依赖，支持 iOS 14.0+（arm64 iPhone）。

## 功能（与 PC v1.2 完全一致）
- 设备切换：`G415095 旧·24口`（默认端口 19） / `G620339 新·10口`（默认端口 2）
- 刷新端口状态：`GET /user/device/refreshPortStatus`，弹窗显示空闲 / 占用 / 其他
- 参数：端口 / 套餐ID / 总时长(分钟) / 单笔墙钟(秒) / 轮询(秒)
- Token：内置当前 token（DefaultToken.swift），401 时在顶部粘贴新的，自动存 UserDefaults
- 引擎（LoopEngine.swift 1:1 移植）：
  1. `GET /user/assetSummary` 查余额（余额为负或失败立即中止）
  2. `POST /user/startAction`，`attachParas.isTempPackage=false` → 后付费 consume 单，余额 0 可起
  3. 轮询 `GET /user/getConsumeRecord`；墙钟到 `run` 秒前主动 `POST /user/stopCountDown`
  4. 等结算（≤75s），读 `duration/maxOrderPower/order_amount/reason`，金额 0.00 → 立刻重起
  5. 订单被计费 >0 或余额 <0 → 立即中止；连续起单失败 8 次 / token 401 → 中止
  6. 停止按钮：立即停止当前订单并按 <5 分钟结算；收尾时对仍活跃订单补一次 stop
- 安全闸：单笔墙钟仅允许 60–270 秒，>240 秒二次确认；`connectionProxyDictionary = [:]` 强制直连，忽略系统代理
- 证据：`Documents/evidence/zero_loop_ios_*.log / .jsonl / _summary_*.json`（Info.plist 开了 UIFileSharingEnabled，可在系统「文件」App 的「我的 iPhone → 零元循环充电」里查看/导出）

## 文件
```
ios/
  build_ipa.sh                 macOS 一键构建 IPA（xcrun swiftc arm64 → 组装 .app → ad-hoc 签名 → zip）
  gen_icons.py                 纯标准库生成 AppIcon PNG（60/120/180/1024）
  project.yml                  可选：XcodeGen 工程描述（想在 Xcode 里签名真机调试时用）
  WashpayerLoop/
    main.swift                 UIApplicationMain 入口
    AppDelegate.swift          Window + MainViewController
    Constants.swift            APP 常量 / 设备列表 / 时间与数字格式化
    DefaultToken.swift         内置 token（与 token_zero.txt 一致）
    Api.swift                  URLSession 同步请求、JSON、fnum
    LoopEngine.swift           循环引擎（对应 Python LoopEngine）
    MainViewController.swift   全部界面与交互
    Info.plist                 Bundle 配置（com.zdnb.washpayerloop，iOS 14.0+）
    Icons/                     gen_icons.py 生成
```

## 构建与安装（三选一）

> iPhone 不允许安装「未签名」App：任何 IPA 最终都要用 Apple ID（免费 7 天 / 开发者 1 年）或 TrollStore 重签。

### 方案 A：Mac 上一键出包
```bash
bash ios/build_ipa.sh ios/out/WashpayerLoop-v1.2-unsigned.ipa
```
产物是 ad-hoc 签名 IPA，用 **Sideloadly / 爱思助手 / TrollStore** 签名安装。

### 方案 B：Xcode 直装（免费 Apple ID）
```bash
brew install xcodegen
cd ios && xcodegen generate && open WashpayerLoop.xcodeproj
```
Xcode → Target → Signing & Capabilities → 选自己的 Team（Apple ID）→ 连 iPhone 运行。
（也可以直接 `xcodebuild -project WashpayerLoop.xcodeproj -scheme WashpayerLoop -destination 'generic/platform=iOS' archive` 后 Export。）

### 方案 C：GitHub Actions 云构建（无需 Mac）
仓库已内置 `.github/workflows/ios-ipa.yml`：push 到 `main` 或手动 `Run workflow`，
macos-14 runner 自动跑 `ios/build_ipa.sh`，把 IPA 发到 **Release**（同时上传 artifact）。
构建失败会自动建 Issue 贴日志。

### 安装到手机
1. 电脑装 [Sideloadly](https://sideloadly.io/) 或爱思助手 → 连 iPhone → 拖入 IPA → 输入 Apple ID 签名安装（免费账号 7 天需重签）。
2. 越狱 / TrollStore 设备：直接把 IPA 发到手机用 TrollStore 安装（永久）。
3. 首次打开若提示「未受信任的开发者」：设置 → 通用 → VPN与设备管理 → 信任对应证书。

## 使用
1. 选择设备（旧 24 口 / 新 10 口）→ 点「刷新端口状态」确认空闲口，把车插到空闲口。
2. 「端口」填车辆所在口（旧设备默认 19，新设备默认 2），单笔墙钟保持 210。
3. 点「开始循环」。首单前会先查余额，余额 0.00 才起单；每单 4 分钟左右主动停并结算 0.00 后立刻重起。
4. 「停止」= 立即停止当前订单并按 <5 分钟结算，不会再起新单。
