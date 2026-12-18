import Foundation
import Rime

/// Configuration for `RimeInputEngine`.
public struct RimeEngineConfiguration: Equatable, Sendable {
    public var sharedDataDir: URL
    public var userDataDir: URL
    public var schemaId: String
    public var isEphemeral: Bool

    public init(
        sharedDataDir: URL,
        userDataDir: URL,
        schemaId: String = "freekey_pinyin",
        isEphemeral: Bool = false
    ) {
        self.sharedDataDir = sharedDataDir
        self.userDataDir = userDataDir
        self.schemaId = schemaId
        self.isEphemeral = isEphemeral
    }
}

public enum RimeEngineError: Error, Equatable, Sendable {
    case apiUnavailable
    case missingSharedDataDir(String)
    case sessionCreationFailed
}

/// Process-global coordinator isolating every `librime` C API call on one serial queue.
private final class RimeRuntime: @unchecked Sendable {
    static let shared = RimeRuntime()
    private static let queueKey = DispatchSpecificKey<Bool>()

    let queue = DispatchQueue(label: "com.freekey.rime.serial", qos: .userInitiated)

    private var setupCompleted = false
    private var isInitialized = false
    private var refCount = 0
    private var ownedCStrings: [UnsafeMutablePointer<CChar>] = []
    private var activeApi: UnsafeMutablePointer<RimeApi>?
    private(set) var mountedUserDataDir: URL?
    private var mountedUserDataDirIsOwned = false

    private init() {
        queue.setSpecific(key: Self.queueKey, value: true)
    }

    func performSync<T>(_ body: () -> T) -> T {
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil {
            return body()
        }
        return queue.sync(execute: body)
    }

    func acquire(
        sharedDataDir: URL,
        userDataDir: URL,
        userDataDirIsOwned: Bool
    ) throws -> (api: UnsafeMutablePointer<RimeApi>, mountedUserDataDir: URL) {
        guard let api = rime_get_api() else {
            throw RimeEngineError.apiUnavailable
        }

        if isInitialized, let mounted = mountedUserDataDir {
            // shortcut: librime has a single process-global user_data_dir; concurrent
            // engines share the first initialized directory until all instances release.
            refCount += 1
            return (api, mounted)
        }

        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: sharedDataDir.path, isDirectory: &isDir), isDir.boolValue else {
            throw RimeEngineError.missingSharedDataDir(sharedDataDir.path)
        }

        let nestedBuild = sharedDataDir.appendingPathComponent("build", isDirectory: true)
        let prebuiltDir: URL
        if fm.fileExists(atPath: nestedBuild.appendingPathComponent("default.yaml").path) {
            prebuiltDir = nestedBuild
        } else {
            prebuiltDir = sharedDataDir
        }

        // Release any previous C strings after the prior lifecycle was finalized.
        releaseCStrings()

        let sharedCStr = duplicate(sharedDataDir.path)
        let userCStr = duplicate(userDataDir.path)
        let prebuiltCStr = duplicate(prebuiltDir.path)
        let stagingCStr = duplicate(userDataDir.appendingPathComponent("build", isDirectory: true).path)
        let distNameCStr = duplicate("FreeKey")
        let distCodeCStr = duplicate("freekey")
        let distVerCStr = duplicate("1.0")
        let appNameCStr = duplicate("rime.freekey")
        let emptyLogCStr = duplicate("")

        var traits = RimeTraits()
        traits.data_size = Int32(MemoryLayout<RimeTraits>.size - MemoryLayout<Int32>.size)
        traits.shared_data_dir = UnsafePointer(sharedCStr)
        traits.user_data_dir = UnsafePointer(userCStr)
        traits.prebuilt_data_dir = UnsafePointer(prebuiltCStr)
        traits.staging_dir = UnsafePointer(stagingCStr)
        traits.distribution_name = UnsafePointer(distNameCStr)
        traits.distribution_code_name = UnsafePointer(distCodeCStr)
        traits.distribution_version = UnsafePointer(distVerCStr)
        traits.app_name = UnsafePointer(appNameCStr)
        traits.min_log_level = 2
        traits.log_dir = UnsafePointer(emptyLogCStr)

        if !setupCompleted {
            api.pointee.setup(&traits)
            setupCompleted = true
        }
        api.pointee.initialize(&traits)
        activeApi = api
        mountedUserDataDir = userDataDir
        mountedUserDataDirIsOwned = userDataDirIsOwned
        isInitialized = true
        refCount = 1
        return (api, userDataDir)
    }

    func release(sessionId: RimeSessionId, ownsRuntimeRef: Bool) {
        if let api = activeApi, sessionId != 0 {
            _ = api.pointee.destroy_session(sessionId)
        }
        guard ownsRuntimeRef else { return }
        refCount = max(0, refCount - 1)
        if refCount == 0, isInitialized, let api = activeApi {
            api.pointee.cleanup_all_sessions()
            api.pointee.finalize()
            let dirToRemove = mountedUserDataDirIsOwned ? mountedUserDataDir : nil
            isInitialized = false
            activeApi = nil
            mountedUserDataDir = nil
            mountedUserDataDirIsOwned = false
            releaseCStrings()
            if let dirToRemove {
                try? FileManager.default.removeItem(at: dirToRemove)
            }
        }
    }

    private func duplicate(_ string: String) -> UnsafeMutablePointer<CChar> {
        let ptr = strdup(string)!
        ownedCStrings.append(ptr)
        return ptr
    }

    private func releaseCStrings() {
        for ptr in ownedCStrings {
            free(ptr)
        }
        ownedCStrings.removeAll(keepingCapacity: false)
    }
}

/// `librime`-backed `InputMethodEngine` with serial queue isolation.
///
/// Extension instances persist user frequency in `configuration.userDataDir`
/// (typically `Library/Application Support/rime_user/`). Ephemeral instances
/// always write into a unique temp directory removed on teardown.
public final class RimeInputEngine: InputMethodEngine, @unchecked Sendable {
    public let modeId: String = "zh_pinyin_26"
    public let configuration: RimeEngineConfiguration

    private let runtime = RimeRuntime.shared
    private let defaultPageSize = 9

    private var sessionId: RimeSessionId = 0
    private var api: UnsafeMutablePointer<RimeApi>?
    private var ownsRuntimeRef = false
    private var _activeUserDataDir: URL?
    private var _isChineseActive = true
    private var cachedCandidates: [CandidateItem] = []

    /// Actual writable `user_data_dir` mounted by this engine after preparation.
    public var activeUserDataDir: URL? {
        runtime.performSync { _activeUserDataDir }
    }

    public var isChineseActive: Bool {
        get { runtime.performSync { _isChineseActive } }
        set {
            runtime.performSync {
                _isChineseActive = newValue
                if let api, sessionId != 0 {
                    api.pointee.set_option(sessionId, "ascii_mode", !newValue)
                }
            }
        }
    }

    public init(configuration: RimeEngineConfiguration) {
        self.configuration = configuration
    }

    deinit {
        let sid = sessionId
        let shouldReleaseRef = ownsRuntimeRef
        runtime.performSync {
            runtime.release(sessionId: sid, ownsRuntimeRef: shouldReleaseRef)
        }
    }

    public func prepareIfNeeded() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            runtime.queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                do {
                    try self.prepareLocked()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func processKey(_ key: EngineKeyInput) -> EngineOutput {
        runtime.performSync {
            guard let api, sessionId != 0 else {
                return EngineOutput()
            }
            let keycode = Self.rimeKeycode(for: key)
            guard keycode != 0 else {
                return buildOutputLocked(api: api, sessionId: sessionId)
            }
            _ = api.pointee.process_key(sessionId, keycode, 0)
            return buildOutputLocked(api: api, sessionId: sessionId)
        }
    }

    public func selectCandidate(at index: Int) -> EngineOutput {
        runtime.performSync {
            guard let api, sessionId != 0, index >= 0 else {
                return EngineOutput()
            }
            _ = api.pointee.select_candidate(sessionId, index)
            return buildOutputLocked(api: api, sessionId: sessionId)
        }
    }

    public func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem] {
        fetchCandidatesPage(page: page, pageSize: pageSize).items
    }

    public func fetchCandidatesPage(page: Int, pageSize: Int) -> (items: [CandidateItem], hasMore: Bool) {
        runtime.performSync {
            guard let api, sessionId != 0, page >= 0, pageSize > 0 else {
                return ([], false)
            }
            let (start, overflow) = page.multipliedReportingOverflow(by: pageSize)
            guard !overflow, start <= Int(Int32.max) else {
                return ([], false)
            }
            let fetched = fetchCandidatesLocked(api: api, sessionId: sessionId, startIndex: start, limit: pageSize)
            cachedCandidates = fetched.items
            return fetched
        }
    }

    public func clearComposition() {
        runtime.performSync {
            guard let api, sessionId != 0 else { return }
            api.pointee.clear_composition(sessionId)
            cachedCandidates.removeAll(keepingCapacity: false)
        }
    }

    public func releaseTransientMemory() {
        runtime.performSync {
            cachedCandidates.removeAll(keepingCapacity: false)
            api?.pointee.cleanup_stale_sessions()
        }
    }

    // MARK: - Serial-queue helpers

    private func prepareLocked() throws {
        if sessionId != 0, api != nil {
            return
        }

        let resolved = resolveUserDataDirLocked()
        let acquired: (api: UnsafeMutablePointer<RimeApi>, mountedUserDataDir: URL)
        do {
            acquired = try runtime.acquire(
                sharedDataDir: configuration.sharedDataDir,
                userDataDir: resolved.url,
                userDataDirIsOwned: resolved.owned
            )
        } catch {
            if resolved.owned {
                try? FileManager.default.removeItem(at: resolved.url)
            }
            throw error
        }
        let acquiredApi = acquired.api
        let mountedDir = acquired.mountedUserDataDir
        // Clean up the unused temp directory if another engine already owned the global runtime.
        if resolved.owned && (mountedDir.standardizedFileURL != resolved.url.standardizedFileURL) {
            try? FileManager.default.removeItem(at: resolved.url)
        }
        ownsRuntimeRef = true

        let sid = acquiredApi.pointee.create_session()
        guard sid != 0 else {
            runtime.release(sessionId: 0, ownsRuntimeRef: true)
            ownsRuntimeRef = false
            throw RimeEngineError.sessionCreationFailed
        }

        _ = acquiredApi.pointee.select_schema(sid, configuration.schemaId)
        acquiredApi.pointee.set_option(sid, "ascii_mode", !_isChineseActive)
        acquiredApi.pointee.set_option(sid, "ascii_punct", false)

        self.api = acquiredApi
        self.sessionId = sid
        self._activeUserDataDir = mountedDir
    }

    private func resolveUserDataDirLocked() -> (url: URL, owned: Bool) {
        let fm = FileManager.default
        if configuration.isEphemeral {
            let temp = fm.temporaryDirectory
                .appendingPathComponent("freekey-rime-ephemeral-\(UUID().uuidString)", isDirectory: true)
            try? fm.createDirectory(at: temp, withIntermediateDirectories: true)
            return (temp, true)
        }

        let requested = configuration.userDataDir
        let sharedStd = configuration.sharedDataDir.standardizedFileURL.path
        let reqStd = requested.standardizedFileURL.path
        let isInsideShared = reqStd == sharedStd || reqStd.hasPrefix(sharedStd + "/")

        if !isInsideShared && Self.ensureWritableDirectory(requested, fileManager: fm) {
            return (requested, false)
        }

        // Fall back to a private temporary directory so read-only environments never crash.
        let fallback = fm.temporaryDirectory
            .appendingPathComponent("freekey-rime-fallback-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: fallback, withIntermediateDirectories: true)
        return (fallback, true)
    }

    private static func ensureWritableDirectory(_ dir: URL, fileManager fm: FileManager) -> Bool {
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let probe = dir.appendingPathComponent(".write-probe-\(UUID().uuidString)")
            try Data().write(to: probe, options: .atomic)
            try? fm.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }

    private func buildOutputLocked(
        api: UnsafeMutablePointer<RimeApi>,
        sessionId: RimeSessionId
    ) -> EngineOutput {
        var commit = RimeCommit()
        commit.data_size = Int32(MemoryLayout<RimeCommit>.size - MemoryLayout<Int32>.size)
        var committedText: String?
        if api.pointee.get_commit(sessionId, &commit) {
            if let cText = commit.text {
                committedText = String(cString: cText)
            }
            _ = api.pointee.free_commit(&commit)
        }

        var context = RimeContext()
        context.data_size = Int32(MemoryLayout<RimeContext>.size - MemoryLayout<Int32>.size)
        var preedit = ""
        if api.pointee.get_context(sessionId, &context) {
            if let cPreedit = context.composition.preedit {
                preedit = String(cString: cPreedit)
            }
            _ = api.pointee.free_context(&context)
        }

        if preedit.isEmpty {
            cachedCandidates.removeAll(keepingCapacity: false)
            return EngineOutput(
                committedText: committedText,
                preedit: "",
                candidates: [],
                hasMoreCandidates: false
            )
        }

        let fetched = fetchCandidatesLocked(api: api, sessionId: sessionId, startIndex: 0, limit: defaultPageSize)
        cachedCandidates = fetched.items
        return EngineOutput(
            committedText: committedText,
            preedit: preedit,
            candidates: fetched.items,
            hasMoreCandidates: fetched.hasMore
        )
    }

    private func fetchCandidatesLocked(
        api: UnsafeMutablePointer<RimeApi>,
        sessionId: RimeSessionId,
        startIndex: Int,
        limit: Int
    ) -> (items: [CandidateItem], hasMore: Bool) {
        var iterator = RimeCandidateListIterator()
        guard api.pointee.candidate_list_from_index(sessionId, &iterator, Int32(startIndex)) else {
            return ([], false)
        }
        defer { api.pointee.candidate_list_end(&iterator) }

        var items: [CandidateItem] = []
        items.reserveCapacity(limit)
        var hasMore = false

        while api.pointee.candidate_list_next(&iterator) {
            if items.count >= limit {
                hasMore = true
                break
            }
            let text = iterator.candidate.text.map { String(cString: $0) } ?? ""
            let comment = iterator.candidate.comment.map { String(cString: $0) }
            items.append(CandidateItem(index: Int(iterator.index), text: text, comment: comment))
        }
        return (items, hasMore)
    }

    private static func rimeKeycode(for key: EngineKeyInput) -> Int32 {
        switch key {
        case .ascii(let character):
            guard let byte = character.asciiValue else { return 0 }
            return Int32(byte)
        case .backspace:
            return 0xFF08
        case .space:
            return 0x20
        case .enter:
            return 0xFF0D
        case .escape:
            return 0xFF1B
        }
    }
}
