// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
import ActivityKit
import CloudnKit
import Foundation
import UIKit

/// 下载进度实时活动：有任务开始时创建，进度变化节流更新，全部结束后显示「下载完成」并稍后消失
@MainActor
final class DownloadActivity {
    private var activity: Activity<DownloadActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var lastState: DownloadActivityAttributes.ContentState?
    private var pendingUpdate: Task<Void, Never>?
    /// 本轮开始时已完成的任务，用来统计「本轮已完成」
    private var baselineCompleted = Set<UUID>()

    /// 上次创建失败的时间（在后台时创建必然失败，不要每次进度刷新都重试）
    private var lastStartFailure = Date.distantPast
    /// 这一轮的实时活动被用户划掉（或被系统结束）：不再重建，等任务全部结束后的下一轮再显示
    private var suppressed = false
    /// 缓存主题色（避免每次刷新活动都做两次 trait color 解析）
    private var cachedAccentHex: String?
    private var cachedAccentPair: String?

    /// 设置页开关（默认开启）
    private var enabled: Bool { UserDefaults.standard.object(forKey: "liveActivity") as? Bool ?? true }

    init() {
        // 上一个进程留下的实时活动（进程被杀时没来得及结束）：接管第一个，多余的结束掉
        // 已结束、已划掉的不能再更新，接管了也只会让这一轮不显示
        let existing = Activity<DownloadActivityAttributes>.activities
        let alive = existing.first { $0.activityState == .active || $0.activityState == .stale }
        activity = alive
        for extra in existing where extra.id != alive?.id {
            Task { await extra.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func enterForeground(_ items: [DownloadItem]) {
        // 已回到前台，不能被上一轮（或权限切换前）的失败冷却挡住。
        lastStartFailure = .distantPast
        update(with: items, force: true)
    }

    func update(with items: [DownloadItem], force: Bool = false) {
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            end(final: nil)
            return
        }
        let active = items.filter { $0.status.isActive }
        if let current = activity, current.activityState == .dismissed || current.activityState == .ended {
            activity = nil
            lastState = nil
            suppressed = !active.isEmpty
        }
        if activity == nil {
            if active.isEmpty { suppressed = false }
            guard !active.isEmpty, !suppressed, UIApplication.shared.applicationState == .active,
                  Date().timeIntervalSince(lastStartFailure) > 30 else { return }
            baselineCompleted = Set(items.filter { $0.status == .completed }.map(\.id))
            start(state(items, active: active))
            return
        }
        if active.isEmpty {
            end(final: state(items, active: active))
            return
        }
        let finished = finishedCount(items)
        // 实时活动更新有频率预算：先做廉价的节流判断，跳过多余的汇总和颜色解析
        let countsChanged = active.count != lastState?.active || finished != lastState?.finished
        guard force || countsChanged || Date().timeIntervalSince(lastUpdate) >= 5 else { return }
        let inBackground = UIApplication.shared.applicationState == .background
        let next = inBackground ? backgroundState(items, active: active) : state(items, active: active, finished: finished)
        guard let activity, next != lastState || activity.activityState == .stale else { return }
        publish(next, to: activity, staleSeconds: inBackground ? 60 : 120)
    }

    private func finishedCount(_ items: [DownloadItem]) -> Int {
        var count = 0
        for item in items where item.status == .completed && !baselineCompleted.contains(item.id) {
            count += 1
        }
        return count
    }

    private func state(_ items: [DownloadItem], active: [DownloadItem], finished: Int? = nil) -> DownloadActivityAttributes.ContentState {
        // 按 Double 累加：服务端报的大小不可信，几个离谱的大数相加会让 Int64 溢出崩溃
        let total = active.reduce(0.0) { $0 + Double(max(0, $1.totalBytes)) }
        let received = active.reduce(0.0) { $0 + Double(max(0, $1.receivedBytes)) }
        let unknown = active.contains { $0.totalBytes <= 0 }
        let finished = finished ?? finishedCount(items)
        let main = active.first { $0.status == .running } ?? active.first
        var note = ""
        var failedCount: Int? = nil
        if let main, case .torrent = main.request.kind, main.totalBytes <= 0 {
            note = "正在获取种子信息"
        } else if active.isEmpty {
            // 没有进行中的任务时分清：真的全部完成，还是被暂停 / 失败
            let paused = items.filter { $0.status == .paused }.count
            let failed = items.filter { $0.status == .failed }.count
            if paused > 0 {
                note = "\(paused) 个已暂停，回到应用继续"
            } else if failed > 0 {
                note = "\(failed) 个下载失败"
                failedCount = failed
            }
        }
        return .init(active: active.count, finished: finished,
                     fraction: unknown || total <= 0 ? -1 : min(1, received / total),
                     speed: Int64(saturating: active.reduce(0.0) { $0 + max(0, $1.speed) }), title: main?.displayName ?? "", note: note,
                     failed: failedCount,
                     remaining: unknown || total <= 0 ? nil : Int64(saturating: max(0, total - received)),
                     accent: accentPair())
    }

    private func accentPair() -> String? {
        let hex = UserDefaults.standard.string(forKey: "accentHex") ?? ""
        if hex != cachedAccentHex {
            cachedAccentHex = hex
            cachedAccentPair = Self.computeAccentPair(hex: hex)
        }
        return cachedAccentPair
    }

    /// 当前主题色的浅色 / 深色两份（与应用里实际生效的一致）；用默认陶土色时为 nil
    private static func computeAccentPair(hex: String) -> String? {
        guard let color = AppSettings.accentUIColor(hex: hex) else { return nil }
        func hexString(_ style: UIUserInterfaceStyle) -> String {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
            func byte(_ c: CGFloat) -> Int { Int((min(1, max(0, c)) * 255).rounded()) }
            return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
        }
        return hexString(.light) + "," + hexString(.dark)
    }

    /// 系统后台下载仍可能在 App 被挂起后继续；只展示最近一次收到的进度。
    func enterBackground(_ items: [DownloadItem]) {
        guard let activity else { return }
        let active = items.filter { $0.status.isActive }
        guard !active.isEmpty else { return }
        publish(backgroundState(items, active: active), to: activity, staleSeconds: 60)
    }

    private func backgroundState(_ items: [DownloadItem], active: [DownloadItem]) -> DownloadActivityAttributes.ContentState {
        var next = state(items, active: active)
        let foregroundOnly = active.contains { !$0.backgrounded && $0.request.kind != .file }
        next.note = foregroundOnly ? "部分任务回到应用后继续" : "后台下载中"
        next.speed = 0
        return next
    }

    private func publish(_ next: DownloadActivityAttributes.ContentState,
                         to activity: Activity<DownloadActivityAttributes>, staleSeconds: TimeInterval) {
        lastState = next
        lastUpdate = Date()
        let content = ActivityContent(state: next, staleDate: Date().addingTimeInterval(staleSeconds))
        serialize { await activity.update(content) }
    }

    private func serialize(_ action: @escaping @MainActor () async -> Void) {
        let previous = pendingUpdate
        pendingUpdate = Task {
            await previous?.value
            await action()
        }
    }

    func flush() async { await pendingUpdate?.value }

    private func start(_ state: DownloadActivityAttributes.ContentState) {
        do {
            activity = try Activity.request(attributes: DownloadActivityAttributes(),
                                            content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(120)))
            lastState = state
            lastUpdate = Date()
        } catch {
            activity = nil
            lastStartFailure = Date()
            Log.error("无法启动下载实时活动：\(error.localizedDescription)")
        }
    }

    private func end(final: DownloadActivityAttributes.ContentState?) {
        guard let current = activity else { return }
        activity = nil
        lastState = nil
        let content = final.map { ActivityContent(state: $0, staleDate: nil) }
        serialize { await current.end(content, dismissalPolicy: .after(Date().addingTimeInterval(8))) }
    }
}
