// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
// 阿里云盘分享解析：get_share_by_anonymous 取标题 → get_share_token 换分享令牌（带提取码）→ adrive/v3/file/list 列目录（免登录）；
// 下载必须登录：refresh_token 换 access_token 后调 get_share_link_download_url。
// 协议细节参考 OpenList（AGPL-3.0）的 aliyundrive_share 驱动。
import Foundation

public final class AliyunResolver: ShareResolver, @unchecked Sendable {
    public var platform: SharePlatform { .aliyun }
    public var supportsGuestDownload: Bool { false }

    static let api = "https://api.alipan.com"
    static let authAPI = "https://auth.alipan.com/v2/account/token"
    static let webSite = "https://www.alipan.com"
    public static let loginURL = "https://www.alipan.com/sign/in"
    static let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    /// 分享接口要求的客户端标识（不带会被限流）
    static let canary = "client=web,app=share,version=v2.3.1"
    /// 网页版把登录态 JSON 存在 localStorage 的 token 里
    public static let readScript = "(function(){try{return localStorage.getItem('token')||''}catch(e){return ''}})()"

    let credentials: CredentialStore
    let client: HTTPClient
    let tokens = TokenCache()
    /// 个人盘账号信息按访问令牌缓存（令牌换了就重新取，也就自然跟着切换账号）
    let driveCache = DriveCache()

    public init(credentials: CredentialStore = NoCredentials(), client: HTTPClient = .shared) {
        self.credentials = credentials
        self.client = client
    }

    // MARK: ShareResolver

    public func openSession(_ share: ParsedShare, pwd: String?) async throws -> ShareSession {
        let code = pwd?.nilIfBlank ?? share.pwd ?? ""
        let info = try? await call("/adrive/v3/share_link/get_share_by_anonymous?share_id=\(share.shareId)",
                                   ["share_id": share.shareId], fallback: coreText("分享信息获取失败"))
        if let info, info["has_pwd"].bool, code.isEmpty {
            throw CloudnError(coreMessage("此阿里云盘分享需要提取码，请填写后重新解析"))
        }
        let token = try await shareToken(share.shareId, pwd: code)
        await tokens.setPwd(share.shareId, code)
        let title = info?.string("share_name", "share_title", "display_name").nilIfBlank ?? "阿里云盘分享"
        let root = Self.folderId(in: share.url) ?? "root"
        return ShareSession(platform: .aliyun, shareId: share.shareId, stoken: token, title: title, rootId: root)
    }

    public func list(_ session: ShareSession, dirId: String) async throws -> [ShareFile] {
        var all: [ShareFile] = []
        var marker = ""
        for _ in 0..<200 {
            let body: [String: Any] = ["share_id": session.shareId, "parent_file_id": dirId.nilIfBlank ?? "root", "limit": 100,
                                       "order_by": "name", "order_direction": "ASC", "marker": marker]
            let json = try await shareCall("/adrive/v3/file/list", body, session: session, fallback: coreText("获取分享文件列表失败"))
            all += json["items"].array.map { Self.parseFile($0, parent: dirId) }
            marker = json["next_marker"].string
            if marker.isEmpty { break }
        }
        return all
    }

    public func downloadLink(_ session: ShareSession, file: ShareFile) async throws -> DownloadLink {
        guard let access = try await accessToken() else {
            throw CloudnError(coreMessage("阿里云盘分享需要登录后才能下载，请先到「我的」页登录阿里云盘"))
        }
        let body: [String: Any] = ["drive_id": file.token, "file_id": file.fid, "expire_sec": 600, "share_id": session.shareId]
        let json: JSON
        do {
            json = try await shareCall("/v2/file/get_share_link_download_url", body, session: session, fallback: coreText("获取下载地址失败"), access: access)
        } catch let e as CloudnError where e.code == Self.accessExpired {
            // 访问令牌提前失效（如在别处退出登录）：续期一次再试
            guard let fresh = try await accessToken(rejecting: access) else { throw e }
            json = try await shareCall("/v2/file/get_share_link_download_url", body, session: session, fallback: coreText("获取下载地址失败"), access: fresh)
        }
        let url = json.string("download_url", "url")
        guard !url.isEmpty else { throw CloudnError(coreMessage("阿里云盘未返回下载地址")) }
        return DownloadLink(fileName: file.name, url: url, size: file.size, headers: ["User-Agent": Self.ua, "Referer": Self.webSite + "/"])
    }

    // MARK: 链接

    /// 链接里直接指向分享内某个文件夹：/s/<分享>/folder/<文件夹>
    static func folderId(in url: String) -> String? {
        Rx(#"/s/[A-Za-z0-9]+/folder/([A-Za-z0-9]+)"#).first(in: url)
    }

    static func parseFile(_ j: JSON, parent: String) -> ShareFile {
        ShareFile(fid: j["file_id"].string, name: j["name"].string, size: j["size"].int64, isDirectory: j["type"].string == "folder",
                  parentId: parent, token: j["drive_id"].string, modified: ISO8601DateFormatter.listText(j["updated_at"].string))
    }

    // MARK: 分享令牌

    private func shareToken(_ shareId: String, pwd: String) async throws -> String {
        let json = try await call("/v2/share_link/get_share_token", ["share_id": shareId, "share_pwd": pwd], fallback: coreText("分享令牌获取失败"))
        let token = json["share_token"].string
        guard !token.isEmpty else { throw CloudnError(coreMessage("阿里云盘分享令牌获取失败")) }
        await tokens.setShare(shareId, token)
        return token
    }

    /// 带分享令牌的请求；令牌过期（约 2 小时）时换新的再试一次
    private func shareCall(_ path: String, _ body: [String: Any], session: ShareSession, fallback: String, access: String? = nil) async throws -> JSON {
        let current = await tokens.share(session.shareId) ?? session.stoken
        do {
            return try await call(path, body, fallback: fallback, shareToken: current, access: access)
        } catch let e as CloudnError where e.code == Self.shareTokenExpired {
            let fresh = try await shareToken(session.shareId, pwd: await tokens.pwd(session.shareId) ?? "")
            return try await call(path, body, fallback: fallback, shareToken: fresh, access: access)
        }
    }

    static let shareTokenExpired = 4011
    static let accessExpired = 4012

    private func call(_ path: String, _ body: [String: Any], fallback: String, shareToken: String? = nil, access: String? = nil) async throws -> JSON {
        var headers: [(String, String)] = [("User-Agent", Self.ua), ("X-Canary", Self.canary), ("Origin", Self.webSite),
                                           ("Referer", Self.webSite + "/")]
        if let shareToken { headers.append(("x-share-token", shareToken)) }
        if let access { headers.append(("Authorization", "Bearer " + access)) }
        let r = try await client.send(.postJSON(Self.api + path, body, headers: headers))
        guard let json = r.json else { throw CloudnError(coreMessage("阿里云盘响应解析失败（HTTP %1$@）", "\(r.status)")) }
        if r.isSuccess, json["code"].string.isEmpty { return json }
        throw Self.error(json, status: r.status, fallback: fallback)
    }

    static func error(_ json: JSON, status: Int, fallback: String) -> CloudnError {
        let code = json["code"].string
        let message = json["message"].string
        switch code {
        case "ShareLinkTokenInvalid": return CloudnError(coreMessage("阿里云盘分享令牌已过期"), code: shareTokenExpired)
        case "AccessTokenInvalid", "AccessTokenExpired": return CloudnError(coreMessage("阿里云盘登录已失效，请到「我的」页重新登录"), code: accessExpired)
        case "InvalidResource.SharePwd", "SharePwdIncorrect": return CloudnError(coreMessage("阿里云盘提取码错误"))
        case "ShareLink.Cancelled": return CloudnError(coreMessage("阿里云盘分享已被取消"))
        case "ShareLink.Expired": return CloudnError(coreMessage("阿里云盘分享已过期"))
        case "ShareLink.Forbidden": return CloudnError(coreMessage("阿里云盘分享因违规被禁止访问"))
        case "NotFound.ShareLink": return CloudnError(coreMessage("阿里云盘分享不存在"))
        case "TooManyRequests": return CloudnError(coreMessage("阿里云盘请求过于频繁，请稍后再试"))
        default:
            return CloudnError(coreMessage("阿里云盘：%1$@", "\(message.nilIfBlank ?? "\(fallback)（HTTP \(status)）")"))
        }
    }

    // MARK: 登录

    /// 当前账号的 access_token；未登录返回 nil。快过期（或 rejected 刚被拒绝）时用 refresh_token 续期并回写。
    /// refresh_token 每次续期都会换新、旧的作废：并发续期合并成一次（CredentialRenewal）
    func accessToken(rejecting rejected: String? = nil) async throws -> String? {
        guard var raw = await credentials.cookie(for: .aliyun)?.nilIfBlank, var cred = AliyunCredential.parse(raw) else { return nil }
        // 登录校验时已续期过（保存的 refresh_token 已作废）：换成那次拿到的新凭据
        if let newer = await CredentialRenewal.shared.validatedRenewal(.aliyun, refreshToken: cred.refreshToken),
           let parsed = AliyunCredential.parse(newer) {
            await credentials.updateCookie(newer, replacing: raw, for: .aliyun)
            raw = newer
            cred = parsed
        }
        if !cred.accessToken.isEmpty, cred.accessToken != rejected, cred.expiresAt - 300 > Int64(Date().timeIntervalSince1970) {
            return cred.accessToken
        }
        let (stored, current, http, store) = (raw, cred, client, credentials)
        let renewed = try await CredentialRenewal.shared.renew(.aliyun, raw: stored) {
            let renewed = try await AliyunCredential.refresh(current, client: http)
            await store.updateCookie(renewed.serialized, replacing: stored, for: .aliyun)
            return renewed.serialized
        }
        return AliyunCredential.parse(renewed)?.accessToken
    }

    /// 登录态检测：走续期流程（续期换来的新 refresh_token 会回写），不能用只校验不保存的 AccountValidator
    public func checkLogin() async -> Bool {
        (try? await accessToken()) != nil
    }

    actor DriveCache {
        private var access = ""
        private var account: DriveAccount?
        func get(_ token: String) -> DriveAccount? { token == access ? account : nil }
        func set(_ token: String, _ a: DriveAccount) { access = token; account = a }
        /// 设备签名只跟用户 id 有关，算一次要做两次椭圆曲线标量乘：按用户缓存
        private var signatures: [String: (deviceId: String, signature: String, publicKey: String)] = [:]
        func signature(_ userId: String) -> (deviceId: String, signature: String, publicKey: String)? {
            if let s = signatures[userId] { return s }
            let s = AliyunResolver.deviceSignature(userId: userId)
            signatures[userId] = s
            return s
        }
    }

    actor TokenCache {
        var shares: [String: String] = [:]
        var pwds: [String: String] = [:]
        func share(_ id: String) -> String? { shares[id] }
        func setShare(_ id: String, _ t: String) { shares[id] = t }
        func pwd(_ id: String) -> String? { pwds[id] }
        func setPwd(_ id: String, _ p: String) { pwds[id] = p }
    }
}

/// 阿里云盘登录凭据：网页 localStorage 的 token JSON，或手动粘贴的 refresh_token
public struct AliyunCredential: Equatable, Sendable {
    public var refreshToken: String
    public var accessToken: String
    /// access_token 过期时间（Unix 秒）；0 为未知
    public var expiresAt: Int64
    public var nickname: String

    public static func parse(_ raw: String) -> AliyunCredential? {
        let text = raw.trimmed
        if let json = JSON(text: text), json.isObject {
            let refresh = json.string("refresh_token", "refreshToken")
            guard !refresh.isEmpty else { return nil }
            var expires = json["expires_at"].int64
            if expires == 0, let date = ISO8601DateFormatter.flexible(json["expire_time"].string) {
                expires = Int64(date.timeIntervalSince1970)
            }
            return AliyunCredential(refreshToken: refresh, accessToken: json.string("access_token", "accessToken"), expiresAt: expires,
                                    nickname: json.string("nick_name", "user_name", "nickname"))
        }
        // 裸 refresh_token：32 位十六进制
        guard text.count >= 20, text.count <= 128, text.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return AliyunCredential(refreshToken: text, accessToken: "", expiresAt: 0, nickname: "")
    }

    public var serialized: String {
        String(decoding: JSON.serialize(["refresh_token": refreshToken, "access_token": accessToken, "expires_at": expiresAt,
                                         "nick_name": nickname]), as: UTF8.self)
    }

    /// 用 refresh_token 换新的 access_token（同时返回新的 refresh_token）
    public static func refresh(_ cred: AliyunCredential, client: HTTPClient) async throws -> AliyunCredential {
        let r = try await client.send(.postJSON(AliyunResolver.authAPI, ["refresh_token": cred.refreshToken, "grant_type": "refresh_token"],
                                                headers: [("User-Agent", AliyunResolver.ua)]))
        // 限流 / 服务端故障不是登录失效
        if r.status == 429 || r.status >= 500 { throw CloudnError(coreMessage("阿里云盘登录续期失败（HTTP %1$@），请稍后重试", "\(r.status)")) }
        guard let json = r.json else { throw CloudnError(coreMessage("阿里云盘登录续期失败（HTTP %1$@）", "\(r.status)")) }
        let access = json["access_token"].string
        guard r.isSuccess, !access.isEmpty else {
            throw CloudnError(coreMessage("阿里云盘登录已失效，请到「我的」页重新登录"), code: AliyunResolver.accessExpired)
        }
        let lifetime = json["expires_in"].int64 > 0 ? json["expires_in"].int64 : 7200
        return AliyunCredential(refreshToken: json["refresh_token"].string.nilIfBlank ?? cred.refreshToken, accessToken: access,
                                expiresAt: Int64(Date().timeIntervalSince1970) + lifetime,
                                nickname: json.string("nick_name", "user_name").nilIfBlank ?? cred.nickname)
    }

    /// 校验：access_token 还有效就查用户信息（不消耗 refresh_token），否则续期一次
    public static func nickname(_ cred: AliyunCredential, client: HTTPClient) async -> String? {
        if !cred.accessToken.isEmpty, cred.expiresAt == 0 || cred.expiresAt > Int64(Date().timeIntervalSince1970) {
            if let r = try? await client.send(.postJSON("https://api.alipan.com/v2/user/get", [String: Any](),
                                                        headers: [("Authorization", "Bearer " + cred.accessToken), ("User-Agent", AliyunResolver.ua)])),
               r.isSuccess, let json = r.json, !json["user_id"].string.isEmpty {
                return json.string("nick_name", "user_name").nilIfBlank ?? cred.nickname.nilIfBlank ?? "阿里云盘用户"
            }
        }
        guard let renewed = try? await refresh(cred, client: client) else { return nil }
        // 旧 refresh_token 已被这次续期用掉，应用随后保存的却是旧凭据：记下新凭据，解析器第一次读到旧凭据时换上
        await CredentialRenewal.shared.recordValidated(.aliyun, consumedRefreshToken: cred.refreshToken, renewed: renewed.serialized)
        return renewed.nickname.nilIfBlank ?? "阿里云盘用户"
    }
}

private final class AliyunDateFormatters: @unchecked Sendable {
    static let shared = AliyunDateFormatters()
    private let lock = NSLock()
    private let list: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func listText(_ iso: String) -> String {
        guard let date = flexible(iso) else { return iso }
        lock.lock(); defer { lock.unlock() }
        return list.string(from: date)
    }

    func flexible(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        lock.lock(); defer { lock.unlock() }
        return isoFractional.date(from: s) ?? isoPlain.date(from: s)
    }
}

extension ISO8601DateFormatter {
    /// 列表里显示的修改时间：ISO 8601 转成本地「yyyy-MM-dd HH:mm」，认不出原样返回
    static func listText(_ iso: String) -> String {
        AliyunDateFormatters.shared.listText(iso)
    }

    /// 带或不带毫秒的 ISO 8601 时间
    static func flexible(_ s: String) -> Date? {
        AliyunDateFormatters.shared.flexible(s)
    }
}
