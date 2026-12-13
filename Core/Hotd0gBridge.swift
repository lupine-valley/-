import Foundation
import os.log

/// Thin Swift face over the vendored hotd0g shim.
///
/// hotd0g grants the process a real sandbox extension for a path owned by `mobile`
/// (Containers, Media, Library) by having `siriactionsd` resolve a forged bookmark.
/// Once the extension is consumed, ordinary `FileManager` calls work for the rest of the
/// process lifetime — so this type only has to acquire access, not perform I/O.
enum Hotd0gBridge {

    private static let log = Logger(subsystem: "dev.carrierselector.ios", category: "hotd0g")

    struct Grant: Sendable {
        let ok: Bool
        let stage: String
        let tokenClass: String
        let writable: Bool
        let detail: String
        let before: [String: Any]
        let after: [String: Any]
    }

    struct Identity: Sendable {
        let machine: String
        let systemVersion: String
        let build: String
        let bundleID: String
    }

    static var isLinked: Bool { true }

    /// Opens the XPC connection to `siriactionsd` and verifies it answers.
    /// A failure here means the app cannot reach the daemon at all — usually because the
    /// binary lacks the platform entitlement (plain sideload signature, no TrollStore).
    static func connect() -> (ok: Bool, detail: String) {
        let reply = dictionary(hd_connect())
        let ok = (reply?["ok"] as? Bool) ?? false
        let control = (reply?["control"] as? String) ?? "no reply"
        let error = (reply?["error"] as? String) ?? ""
        log.info("connect ok=\(ok, privacy: .public) control=\(control, privacy: .public)")
        return (ok, ok ? control : (error.isEmpty ? control : error))
    }

    static func identity() -> Identity? {
        guard let reply = dictionary(hd_identity()) else { return nil }
        return Identity(
            machine: reply["machine"] as? String ?? "?",
            systemVersion: reply["os"] as? String ?? "?",
            build: reply["build"] as? String ?? "?",
            bundleID: reply["bundleID"] as? String ?? "?"
        )
    }

    /// Path bookmark route. Requires the target to be `lstat`-able, i.e. its parent is
    /// already reachable. This is the first thing to try.
    static func grant(path: String) -> Grant {
        interpret(dictionary(hd_grant(path)), path: path)
    }

    /// LocalStorage `fid=<inode>` route. Works for paths whose parent directory cannot be
    /// stat'ed at all, which is exactly the case for `Carrier Bundles/Overlay` on a clean
    /// device. Slower (builds an inode map once), but it is the route that actually lands.
    static func grantByInode(path: String) -> Grant {
        interpret(dictionary(hd_fid_grant(path)), path: path)
    }

    static func status(path: String) -> [String: Any] {
        dictionary(hd_status(path)) ?? [:]
    }

    static func list(path: String) -> [[String: Any]] {
        (dictionary(hd_list(path))?["entries"] as? [[String: Any]]) ?? []
    }

    static func read(path: String, offset: UInt64 = 0, maxBytes: UInt64 = 4 << 20) -> Data? {
        guard let reply = dictionary(hd_read(path, offset, maxBytes)),
              (reply["ok"] as? Bool) == true else { return nil }
        return reply["data"] as? Data
    }

    /// ObjC `NSDictionary *` arrives as `[AnyHashable: Any]`; normalise to String keys.
    private static func dictionary(_ value: [AnyHashable: Any]?) -> [String: Any]? {
        guard let value else { return nil }
        var out: [String: Any] = [:]
        for (key, item) in value {
            if let key = key as? String { out[key] = item }
        }
        return out
    }

    private static func interpret(_ reply: [String: Any]?, path: String) -> Grant {
        guard let reply else {
            return Grant(ok: false, stage: "no-reply", tokenClass: "none", writable: false,
                         detail: "shim returned nothing", before: [:], after: [:])
        }
        let ok = (reply["ok"] as? Bool) ?? false
        let before = (reply["before"] as? [String: Any]) ?? [:]
        let after = (reply["after"] as? [String: Any]) ?? [:]
        let detail = (reply["error"] as? String)
            ?? (reply["detail"] as? String)
            ?? (reply["stage"] as? String)
            ?? ""
        let grant = Grant(
            ok: ok,
            stage: (reply["stage"] as? String) ?? (ok ? "done" : "unknown"),
            tokenClass: (reply["tokenClass"] as? String) ?? "none",
            writable: (after["writable"] as? Bool) ?? (reply["writable"] as? Bool) ?? false,
            detail: detail,
            before: before,
            after: after
        )
        log.info("grant \(path, privacy: .public) ok=\(ok, privacy: .public) stage=\(grant.stage, privacy: .public) writable=\(grant.writable, privacy: .public)")
        return grant
    }
}
