import Foundation
import Rime

private enum CompilerError: Error, CustomStringConvertible {
    case invalidArguments
    case missingSourceDirectory(String)
    case apiUnavailable
    case deployFailed
    case missingArtifact(String)
    case totalSizeExceeded(bytes: Int64, limit: Int64)

    var description: String {
        switch self {
        case .invalidArguments:
            return "Usage: RimeDictCompiler --src <source-dir> --out <output-dir>"
        case .missingSourceDirectory(let path):
            return "Source directory does not exist: \(path)"
        case .apiUnavailable:
            return "Failed to acquire Rime API pointer."
        case .deployFailed:
            return "Rime deployment failed."
        case .missingArtifact(let name):
            return "Expected compiled artifact missing: \(name)"
        case .totalSizeExceeded(let bytes, let limit):
            return "Compiled RimeData size \(bytes) bytes exceeds limit \(limit) bytes."
        }
    }
}

private func parseArguments() throws -> (src: URL, out: URL) {
    var srcPath: String?
    var outPath: String?
    var idx = 1
    let args = CommandLine.arguments
    while idx < args.count {
        let arg = args[idx]
        if arg == "--src", idx + 1 < args.count {
            srcPath = args[idx + 1]
            idx += 2
        } else if arg == "--out", idx + 1 < args.count {
            outPath = args[idx + 1]
            idx += 2
        } else {
            throw CompilerError.invalidArguments
        }
    }
    guard let srcPath, let outPath else {
        throw CompilerError.invalidArguments
    }
    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    let srcURL = URL(fileURLWithPath: srcPath, isDirectory: true, relativeTo: cwd).standardizedFileURL
    let outURL = URL(fileURLWithPath: outPath, isDirectory: true, relativeTo: cwd).standardizedFileURL
    return (srcURL, outURL)
}

private func compile() throws {
    let (srcURL, outURL) = try parseArguments()
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: srcURL.path, isDirectory: &isDir), isDir.boolValue else {
        throw CompilerError.missingSourceDirectory(srcURL.path)
    }

    let workDir = fm.temporaryDirectory.appendingPathComponent("freekey-rime-build-\(UUID().uuidString)", isDirectory: true)
    let stagingDir = workDir.appendingPathComponent("build", isDirectory: true)
    defer { try? fm.removeItem(at: workDir) }
    try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

    guard let api = rime_get_api() else {
        throw CompilerError.apiUnavailable
    }

    let appName = strdup("rime.freekey_compiler")
    let distName = strdup("FreeKey")
    let distCode = strdup("freekey")
    let distVer = strdup("1.0")
    let sharedCStr = strdup(srcURL.path)
    let userCStr = strdup(workDir.path)
    let stagingCStr = strdup(stagingDir.path)
    let prebuiltCStr = strdup(stagingDir.path)
    let emptyLog = strdup("")
    defer {
        free(appName)
        free(distName)
        free(distCode)
        free(distVer)
        free(sharedCStr)
        free(userCStr)
        free(stagingCStr)
        free(prebuiltCStr)
        free(emptyLog)
    }

    var traits = RimeTraits()
    traits.data_size = Int32(MemoryLayout<RimeTraits>.size - MemoryLayout<Int32>.size)
    traits.shared_data_dir = UnsafePointer(sharedCStr)
    traits.user_data_dir = UnsafePointer(userCStr)
    traits.distribution_name = UnsafePointer(distName)
    traits.distribution_code_name = UnsafePointer(distCode)
    traits.distribution_version = UnsafePointer(distVer)
    traits.app_name = UnsafePointer(appName)
    traits.min_log_level = 2
    traits.log_dir = UnsafePointer(emptyLog)
    traits.prebuilt_data_dir = UnsafePointer(prebuiltCStr)
    traits.staging_dir = UnsafePointer(stagingCStr)

    api.pointee.setup(&traits)
    api.pointee.initialize(&traits)
    let started = api.pointee.start_maintenance(true)
    api.pointee.join_maintenance_thread()
    api.pointee.finalize()

    if !started {
        throw CompilerError.deployFailed
    }

    let requiredArtifacts = [
        "default.yaml",
        "freekey_pinyin.schema.yaml",
        "freekey_pinyin.table.bin",
        "freekey_pinyin.prism.bin",
        "freekey_xiaohe.schema.yaml",
        "freekey_xiaohe.prism.bin",
        "freekey_ziranma.schema.yaml",
        "freekey_ziranma.prism.bin",
        "freekey_t9.schema.yaml",
        "freekey_t9.prism.bin",
    ]

    // Verify all artifacts and total disk budget before touching --out.
    var verifiedArtifacts: [(name: String, source: URL, size: Int64)] = []
    var totalBytes: Int64 = 0
    for name in requiredArtifacts {
        let builtFile = stagingDir.appendingPathComponent(name)
        guard fm.fileExists(atPath: builtFile.path) else {
            throw CompilerError.missingArtifact(name)
        }
        let attrs = try fm.attributesOfItem(atPath: builtFile.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        totalBytes += size
        verifiedArtifacts.append((name: name, source: builtFile, size: size))
    }

    let sizeLimit: Int64 = 8 * 1024 * 1024
    guard totalBytes <= sizeLimit else {
        throw CompilerError.totalSizeExceeded(bytes: totalBytes, limit: sizeLimit)
    }

    // Stage into a sibling directory on the same volume, then replace --out atomically.
    let parentDir = outURL.deletingLastPathComponent()
    try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
    let stagedOutURL = parentDir.appendingPathComponent(".rimedata-stage-\(UUID().uuidString)", isDirectory: true)
    defer {
        if fm.fileExists(atPath: stagedOutURL.path) {
            try? fm.removeItem(at: stagedOutURL)
        }
    }
    try fm.createDirectory(at: stagedOutURL, withIntermediateDirectories: true)

    for artifact in verifiedArtifacts {
        let destFile = stagedOutURL.appendingPathComponent(artifact.name)
        try fm.copyItem(at: artifact.source, to: destFile)
        print("  copied \(artifact.name) (\(artifact.size) bytes)")
    }

    if fm.fileExists(atPath: outURL.path) {
        _ = try fm.replaceItemAt(outURL, withItemAt: stagedOutURL)
    } else {
        try fm.moveItem(at: stagedOutURL, to: outURL)
    }
    print("Compiled RimeData successfully: \(totalBytes) bytes (\(String(format: "%.2f", Double(totalBytes) / 1_048_576.0)) MB <= 8.00 MB)")
}

do {
    try compile()
} catch {
    fputs("error: \(error)\n", stderr)
    exit(1)
}
