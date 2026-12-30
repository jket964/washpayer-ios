import Foundation

/// 构建时由 GitHub Actions Secret (WP_TOKEN) 注入；本地/公开仓库中为空占位
final class DefaultToken {
    static let value = ""
}
