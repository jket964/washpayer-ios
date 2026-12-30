import Foundation

let APP_NAME = "ZeroBalanceLoop"
let APP_VER = "1.2"
let BASE_URL = "https://www.washpayer.com"
let UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) MicroMessenger/7.0.20.1781(0x6700143B) WindowsWechat(0x63090a13)"
let APPID = "wxc069c6c6b47ed680"

struct DeviceInfo {
    let name: String
    let shortName: String
    let logical: String
    let devNo: String
    let ports: Int
    let port: String
    let pkg: String
}

let DEVICES: [DeviceInfo] = [
    DeviceInfo(name: "G415095｜世纪新城（旧·24口）", shortName: "G415095 旧·24口",
               logical: "G415095", devNo: "863488051401746", ports: 24, port: "19", pkg: "2"),
    DeviceInfo(name: "G620339｜世纪新城（新·10口）", shortName: "G620339 新·10口",
               logical: "G620339", devNo: "863569066034356", ports: 10, port: "2", pkg: "2"),
]

enum Fmt {
    static func hms() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    static func full() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }

    static func ts() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f.string(from: Date())
    }

    static func opt(_ v: Double?) -> String {
        guard let v = v else { return "nil" }
        return String(format: "%.2f", v)
    }

    static func orNull(_ v: Double?) -> Any {
        if let v = v { return v }
        return NSNull()
    }

    static func orNull(_ s: String?) -> Any {
        if let s = s { return s }
        return NSNull()
    }

    static func round2(_ v: Double) -> Double {
        return (v * 100).rounded() / 100
    }

    static func round4(_ v: Double) -> Double {
        return (v * 10000).rounded() / 10000
    }
}
