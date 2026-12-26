// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
// Google 云端硬盘「我的网盘」：Google 账号 OAuth 登录后走 Drive API v3。
// 浏览、下载（Google 文档导出为 Office）、新建、重命名、移动、删除（进回收站）、容量、断点续传式上传；
// 分享可设「知道链接的任何人」查看 / 评论 / 编辑，并能列出 / 移除已有的访问权限；公开分享里的文件可以复制到自己的盘。
import Foundation

extension GoogleDriveResolver {
    static let api = "https://www.googleapis.com/drive/v3"
    static let uploadAPI = "https://www.googleapis.com/upload/drive/v3/files"
    static let folderMime = "application/vnd.google-apps.folder"
    static let fileFields = "id,name,mimeType,size,modifiedTime,parents,webViewLink"
    /// 续传上传的分片：必须是 256 KiB 的整数倍
    static let uploadChunk: Int64 = 256 * 1024 * 40

    // MARK: 登录态

    /// rejected：刚被服务端拒绝（401）的令牌，要求续期
    func driveToken(rejecting rejected: String? = nil) async throws -> String? {
        try await OAuthCredential.accessToken(.gdrive, provider: .google, credentials: credentials, client: client, rejecting: rejected)
    }

    public func checkLogin() async -> Bool {
        (try? await apiRequest("GET", "/about?fields=user(emailAddress)")) != nil
    }

    /// 账号显示名（校验登录时用）
    public static func accountName(_ cred: OAuthCredential, client: HTTPClient = .shared) async -> String? {
        var token = cred.accessToken
        if !cred.isFresh {
            guard let renewed = try? await OAuthProvider.google.refresh(cred, client: client) else { return nil }
            await CredentialRenewal.shared.recordValidated(.gdrive, consumedRefreshToken: cred.refreshToken, renewed: renewed.serialized)
            token = renewed.accessToken
        }
        guard let r = try? await client.send(.get(api + "/about?fields=user(displayName,emailAddress)",
                                                  headers: [("Authorization", "Bearer " + token)])),
              r.isSuccess, let json = r.json else { return nil }
        return json["user"].string("displayName", "emailAddress").nilIfBlank ?? "Google 用户"
    }

    // MARK: 请求

    @discardableResult
    func apiRequest(_ method: String, _ path: String, body: Any? = nil, headers extra: [(String, String)] = []) async throws -> JSON {
        guard var access = try await driveToken() else { throw SharePlatform.gdrive.loginRequired }
        for attempt in 0..<2 {
            var headers: [(String, String)] = [("Authorization", "Bearer " + access), ("Accept", "application/json")] + extra
            var data: Data?
            if let body {
                headers.append(("Content-Type", "application/json"))
                data = JSON.serialize(body)
            }
            let r = try await client.send(HTTPRequest(url: path.hasPrefix("http") ? path : Self.api + path, method: method, headers: headers, body: data))
            if r.status == 401, attempt == 0, let fresh = try await driveToken(rejecting: access) {
                access = fresh
                continue
            }
            if r.isSuccess { return r.body.isEmpty ? JSON([String: Any]()) : (r.json ?? JSON([String: Any]())) }
            throw Self.apiError(r)
        }
        throw SharePlatform.gdrive.loginRequired
    }

    static func apiError(_ r: HTTPResponse) -> CloudnError {
        let error = r.json?["error"] ?? JSON(nil)
        let reason = error["errors"][0]["reason"].string
        let message = error["message"].string
        switch (r.status, reason) {
        case (401, _): return CloudnError(coreMessage("Google 云端硬盘登录已失效，请到「我的」页重新登录"), code: 401)
        case (_, "storageQuotaExceeded"), (_, "quotaExceeded"): return CloudnError(coreMessage("Google 云端硬盘空间不足"))
        case (404, _): return CloudnError(coreMessage("文件不存在或没有权限访问"))
        case (_, "exportSizeLimitExceeded"): return CloudnError(coreMessage("Google 文档超过 10MB，无法导出，请到网页版下载"))
        case (_, "downloadQuotaExceeded"): return CloudnError(coreMessage("这个文件下载次数过多，Google 暂时限制了下载，请稍后再试"))
        case (_, "cannotCopyFile"): return CloudnError(coreMessage("文件所有者禁止了复制"))
        case (_, "fileNotDownloadable"): return CloudnError(coreMessage("这种 Google 文件不能直接下载"))
        case (_, "rateLimitExceeded"), (_, "userRateLimitExceeded"), (429, _): return CloudnError(coreMessage("Google 请求太频繁，请稍后再试"))
        case (403, "insufficientFilePermissions"), (403, "insufficientPermissions"), (403, "forbidden"):
            if message.lowercased().contains("inherited") { return inheritedShareError }
            return CloudnError(coreMessage("没有权限进行这个操作"))
        default:
            if message.lowercased().contains("inherited") { return inheritedShareError }
            if r.status >= 500 { return CloudnError(coreMessage("Google 云端硬盘暂时不可用（HTTP %1$@），请稍后重试", "\(r.status)")) }
            return CloudnError(coreMessage("Google 云端硬盘：%1$@", "\(message.nilIfBlank ?? coreText("请求失败（HTTP %1$@）", "\(r.status)"))"))
        }
    }

    static let inheritedShareError = CloudnError(coreMessage("这个分享继承自上级文件夹，请到上级文件夹里取消"))

    static func folderRef(_ id: String) -> String { id.isEmpty ? "root" : id }

    /// 文件 → ShareFile：token 存 mimeType（文件夹 / Google 文档要区别处理）
    static func parseAPIFile(_ j: JSON, parent: String) -> ShareFile {
        let mime = j["mimeType"].string
        var name = j["name"].string
        if let kind = docKind(mime: mime) { name = exportName(name, kind: kind) }
        return ShareFile(fid: j["id"].string, name: name, size: j["size"].int64, isDirectory: mime == folderMime, parentId: parent,
                         token: mime, modified: ISO8601DateFormatter.listText(j["modifiedTime"].string))
    }

    /// Google 原生文档的 mimeType → 导出用的种类
    static func docKind(mime: String) -> String? {
        switch mime {
        case "application/vnd.google-apps.document": return "document"
        case "application/vnd.google-apps.spreadsheet": return "spreadsheets"
        case "application/vnd.google-apps.presentation": return "presentation"
        case "application/vnd.google-apps.drawing": return "drawings"
        default: return nil
        }
    }

    /// 导出成的 Office / 图片格式
    static func exportMime(_ kind: String) -> String? {
        switch kind {
        case "document": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "spreadsheets": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "presentation": return "application/vnd.openxmlformats-officedocument.presentationml.presentation"
        case "drawings": return "image/png"
        default: return nil
        }
    }

    static func listQuery(_ folderId: String) -> String {
        "'\(folderRef(folderId))' in parents and trashed = false"
    }
}

// MARK: - 我的网盘

extension GoogleDriveResolver: DriveManager {
    public var driveRootId: String { "" }
    public var driveCapabilities: DriveCapabilities { .all }

    public func listDrive(_ folderId: String) async throws -> [ShareFile] {
        try await listFiles(folderId, query: Self.listQuery(folderId), orderBy: "folder,name")
    }

    /// files.list 翻页取完（nextPageToken）；同一个 pageToken 再次出现时停下，不会死循环
    private func listFiles(_ folderId: String, query: String, orderBy: String) async throws -> [ShareFile] {
        var all: [ShareFile] = []
        var pageToken = ""
        var seen = Set<String>()
        for _ in 0..<200 {
            let json = try await apiRequest("GET", Self.listURL(query: query, orderBy: orderBy, pageToken: pageToken))
            all += json["files"].array.map { Self.parseAPIFile($0, parent: folderId) }
            pageToken = json["nextPageToken"].string
            if pageToken.isEmpty || !seen.insert(pageToken).inserted { break }
        }
        return all
    }

    /// q 里有引号、空格等，交给 URLComponents 编码（「+」另外编码，否则会被服务端当成空格）
    static func listURL(query: String, orderBy: String, pageToken: String) -> String {
        var components = URLComponents(string: api + "/files")!
        components.queryItems = [URLQueryItem(name: "q", value: query),
                                 URLQueryItem(name: "fields", value: "nextPageToken,files(\(fileFields))"),
                                 URLQueryItem(name: "pageSize", value: "1000"), URLQueryItem(name: "orderBy", value: orderBy),
                                 URLQueryItem(name: "pageToken", value: pageToken.nilIfBlank)].filter { $0.value != nil }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url?.absoluteString ?? api + "/files"
    }

    /// 带 Authorization 头下载（访问令牌约 1 小时有效，超长下载中断后重试会重新取链）
    public func driveDownloadLink(_ file: ShareFile) async throws -> DownloadLink {
        guard !file.isDirectory else { throw CloudnError(coreMessage("文件夹无法直接下载")) }
        guard let token = try await driveToken() else { throw SharePlatform.gdrive.loginRequired }
        let headers = ["Authorization": "Bearer " + token, "User-Agent": Self.ua]
        if let kind = Self.docKind(mime: file.token) {
            guard let mime = Self.exportMime(kind)?.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
                throw CloudnError(coreMessage("这种 Google 文档不能导出"))
            }
            return DownloadLink(fileName: file.name, url: Self.api + "/files/\(file.fid)/export?mimeType=\(mime)", size: 0, headers: headers)
        }
        if file.token.hasPrefix("application/vnd.google-apps.") { throw CloudnError(coreMessage("这种 Google 文件（表单、站点等）不能下载")) }
        return DownloadLink(fileName: file.name, url: Self.api + "/files/\(file.fid)?alt=media&acknowledgeAbuse=true", size: file.size, headers: headers)
    }

    public func createFolder(_ name: String, in parentId: String) async throws {
        try await apiRequest("POST", "/files?fields=id", body: ["name": name, "mimeType": Self.folderMime, "parents": [Self.folderRef(parentId)]])
    }

    public func rename(_ file: ShareFile, to name: String) async throws {
        try await apiRequest("PATCH", "/files/\(file.fid)?fields=id", body: ["name": name])
    }

    public func move(_ files: [ShareFile], to folderId: String) async throws {
        for file in files {
            let current = try await apiRequest("GET", "/files/\(file.fid)?fields=parents")
            let old = current["parents"].array.map(\.string).joined(separator: ",")
            var path = "/files/\(file.fid)?fields=id&addParents=\(Self.folderRef(folderId))"
            if !old.isEmpty { path += "&removeParents=\(old)" }
            try await apiRequest("PATCH", path, body: [String: Any]())
        }
    }

    /// 移到 Google 云端硬盘回收站
    public func delete(_ files: [ShareFile]) async throws {
        for file in files { try await apiRequest("PATCH", "/files/\(file.fid)?fields=id", body: ["trashed": true]) }
    }

    public func quota() async -> DriveQuota? {
        guard let json = try? await apiRequest("GET", "/about?fields=storageQuota") else { return nil }
        let q = json["storageQuota"]
        let total = q["limit"].int64
        guard total > 0 else { return nil }   // 没有上限（企业无限空间）时不显示
        return DriveQuota(used: q["usage"].int64, total: total)
    }

    // MARK: 分享

    public var shareExpiryOptions: [ShareExpiry] { [.forever] }
    public var shareAudienceOptions: [ShareAudience] { [.anyone] }
    public var shareRoleOptions: [ShareRole] { ShareRole.allCases }
    public var shareOptionsNote: String {
        coreText("Google 的「知道链接的任何人」不能设密码和有效期。不想公开时，在下面的「已有的分享」里移除「知道链接的任何人」即可恢复为仅自己和被添加的人可见。")
    }
    public var supportsShareManagement: Bool { true }

    public func createShare(_ files: [ShareFile], expiry: ShareExpiry) async throws -> DriveShareLink {
        try await createShare(files, options: ShareOptions(expiry: expiry))
    }

    /// 给每个文件加「知道链接的任何人」权限，返回各自的网页链接（多个时一行一个）
    public func createShare(_ files: [ShareFile], options: ShareOptions) async throws -> DriveShareLink {
        guard !files.isEmpty else { throw CloudnError(coreMessage("请选择要分享的文件")) }
        var urls: [String] = []
        for file in files {
            try await apiRequest("POST", "/files/\(file.fid)/permissions?fields=id",
                                 body: ["type": "anyone", "role": options.role == .edit ? "writer" : "reader", "allowFileDiscovery": false])
            let info = try await apiRequest("GET", "/files/\(file.fid)?fields=webViewLink")
            urls.append(info["webViewLink"].string.nilIfBlank ?? "https://drive.google.com/open?id=\(file.fid)")
        }
        return DriveShareLink(url: urls.joined(separator: "\n"))
    }

    public func existingShares(_ file: ShareFile) async throws -> [DriveShareInfo] {
        let perms = try await apiRequest("GET", "/files/\(file.fid)/permissions?fields=permissions(\(Self.permissionFields))")
        let info = try await apiRequest("GET", "/files/\(file.fid)?fields=webViewLink")
        let url = info["webViewLink"].string
        var folderNames: [String: String] = [:]
        var result: [DriveShareInfo] = []
        for p in perms["permissions"].array {
            guard var share = Self.parseShareInfo(p, url: url) else { continue }
            if let folder = Self.inheritedSource(p) {
                if folderNames[folder] == nil {
                    folderNames[folder] = (try? await apiRequest("GET", "/files/\(folder)?fields=name"))?["name"].string.nilIfBlank ?? coreText("上级文件夹")
                }
                share = DriveShareInfo(id: Self.inheritedPrefix + folder + "|" + share.id, url: share.url, audience: share.audience,
                                       role: share.role, expires: share.expires, hasPassword: false, inheritedFrom: folderNames[folder])
            }
            result.append(share)
        }
        return result
    }

    static let permissionFields = "id,type,role,emailAddress,domain,displayName,expirationTime,permissionDetails(inherited,inheritedFrom)"
    static let inheritedPrefix = "inherited|"

    /// 权限全部来自上级文件夹时，返回来源文件夹 id（文件本身也有同样的权限时返回 nil，可直接删）
    static func inheritedSource(_ p: JSON) -> String? {
        let details = p["permissionDetails"].array
        guard !details.isEmpty, details.allSatisfy({ $0["inherited"].bool }) else { return nil }
        return details.lazy.map { $0["inheritedFrom"].string }.first { !$0.isEmpty }
    }

    /// 文件所有者那一条不列出（不能移除）
    static func parseShareInfo(_ p: JSON, url: String) -> DriveShareInfo? {
        let role = p["role"].string
        guard role != "owner", !p["id"].string.isEmpty else { return nil }
        let audience: String
        switch p["type"].string {
        case "anyone": audience = ShareAudience.anyone.label
        case "domain": audience = coreText("%1$@ 内的人", "\(p["domain"].string)")
        default: audience = p["emailAddress"].string.nilIfBlank ?? p["displayName"].string.nilIfBlank ?? coreText("指定的人")
        }
        let roleText: String
        switch role {
        case "writer", "fileOrganizer", "organizer": roleText = ShareRole.edit.label
        case "commenter": roleText = coreText("可评论")
        default: roleText = ShareRole.view.label
        }
        let expires = p["expirationTime"].string.isEmpty ? "" : ISO8601DateFormatter.listText(p["expirationTime"].string)
        return DriveShareInfo(id: p["id"].string, url: url, audience: audience, role: roleText, expires: expires, hasPassword: false)
    }

    /// 继承来的分享只能在来源文件夹上取消（Google 不允许单个文件去掉继承的权限）
    public func revokeShare(_ file: ShareFile, id: String) async throws {
        if id.hasPrefix(Self.inheritedPrefix) {
            let parts = id.dropFirst(Self.inheritedPrefix.count).split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { throw CloudnError(coreMessage("分享信息有误，请刷新后再试")) }
            try await apiRequest("DELETE", "/files/\(parts[0])/permissions/\(parts[1])")
            return
        }
        // 不能单独取消的继承权限由 apiError 换成「请到上级文件夹里取消」
        try await apiRequest("DELETE", "/files/\(file.fid)/permissions/\(id)")
    }
}

// MARK: - 转存公开分享里的文件

extension GoogleDriveResolver: ShareSaver {
    public var rootFolderId: String { "" }

    public func listFolders(_ parentId: String) async throws -> [ShareFile] {
        try await listFiles(parentId, query: Self.listQuery(parentId) + " and mimeType = '\(Self.folderMime)'", orderBy: "name")
    }

    /// Drive API 不能复制文件夹：只复制选中的文件（文件夹请进去后选择文件）
    public func save(_ session: ShareSession, files: [ShareFile], to folderId: String) async throws {
        let targets = files.filter { !$0.isDirectory }
        guard !targets.isEmpty else { throw CloudnError(coreMessage("Google 云端硬盘不能复制文件夹，请进入文件夹后选择文件转存")) }
        var headers: [(String, String)] = []
        for file in targets {
            if !session.stoken.isEmpty { headers = [("X-Goog-Drive-Resource-Keys", "\(file.fid)/\(session.stoken)")] }
            try await apiRequest("POST", "/files/\(file.fid)/copy?fields=id",
                                 body: ["parents": [Self.folderRef(folderId)], "name": file.name], headers: headers)
        }
    }
}

// MARK: - 上传

extension GoogleDriveResolver: DriveUploader {
    /// 续传上传：先建会话拿上传地址，再按 10MB 分片 PUT（中间片返回 308）
    public func upload(_ file: URL, name: String, to folderId: String, progress: UploadProgress) async throws {
        let size = FileChunks.size(of: file)
        guard let token = try await driveToken() else { throw SharePlatform.gdrive.loginRequired }
        let start = try await client.send(.postJSON(Self.uploadAPI + "?uploadType=resumable&fields=id",
                                                    ["name": name, "parents": [Self.folderRef(folderId)]],
                                                    headers: [("Authorization", "Bearer " + token), ("X-Upload-Content-Length", "\(size)")]))
        guard start.isSuccess, let session = start.header("Location"), !session.isEmpty else { throw Self.apiError(start) }
        var offset: Int64 = 0
        var stalls = 0
        while true {
            let length = min(Self.uploadChunk, size - offset)
            let range = length > 0 ? "bytes \(offset)-\(offset + length - 1)/\(size)" : "bytes */\(size)"
            let r = try await client.upload(HTTPRequest(url: session, method: "PUT", headers: [("Content-Range", range)]),
                                            body: .file(file, offset: offset, length: length)) { [offset] done in
                progress(.uploading, size > 0 ? Double(offset + done) / Double(size) : 1)
            }
            if r.isSuccess { break }
            guard r.status == 308 else { throw Self.apiError(r) }
            // 308 的 Range 是服务端实际收到的部分：没收全时从那里接着传，而不是假定整片都到了
            let next = Self.resumeOffset(r.header("Range"))
            stalls = next > offset ? 0 : stalls + 1
            guard stalls < 3, next < size || size == 0 else { throw CloudnError(coreMessage("Google 云端硬盘上传中断，请重试")) }
            offset = next
        }
        progress(.finishing, 1)
    }

    /// 续传上传 308 响应的 Range（bytes=0-N）→ 下一个要传的偏移；没有 Range 表示一个字节也没收到
    static func resumeOffset(_ range: String?) -> Int64 {
        guard let range, let last = range.split(separator: "-").last, let end = Int64(last.trimmingCharacters(in: .whitespaces)) else { return 0 }
        return end + 1
    }
}
