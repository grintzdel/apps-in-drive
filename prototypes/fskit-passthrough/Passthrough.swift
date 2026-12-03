import FSKit
import Foundation
import os

let log = Logger(subsystem: "io.apps-in-drive.fskitprobe", category: "passthrough")

@main
struct PassthroughExtension: UnaryFileSystemExtension {
    let fileSystem = PassthroughFileSystem()
}

final class PassthroughFileSystem: FSUnaryFileSystem, FSUnaryFileSystemOperations {
    func probeResource(resource: FSResource, replyHandler: @escaping (FSProbeResult?, Error?) -> Void) {
        guard let path = resource as? FSPathURLResource else {
            return replyHandler(FSProbeResult.notRecognized, nil)
        }
        replyHandler(FSProbeResult.usable(name: path.url.lastPathComponent, containerID: FSContainerIdentifier(uuid: UUID())), nil)
    }

    func loadResource(resource: FSResource, options: FSTaskOptions, replyHandler: @escaping (FSVolume?, Error?) -> Void) {
        guard let path = resource as? FSPathURLResource else {
            return replyHandler(nil, fs_errorForPOSIXError(EINVAL))
        }
        let root = path.url.path
        var st = stat()
        guard stat(root, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
            return replyHandler(nil, fs_errorForPOSIXError(ENOTDIR))
        }
        log.info("load \(root, privacy: .public)")
        containerStatus = .ready
        replyHandler(PassthroughVolume(root: root), nil)
    }

    func unloadResource(resource: FSResource, options: FSTaskOptions, replyHandler: @escaping (Error?) -> Void) {
        replyHandler(nil)
    }
}

final class Node: FSItem {
    let path: String
    let id: FSItem.Identifier
    let parent: FSItem.Identifier
    var fd: Int32 = -1
    let lock = NSLock()

    init(path: String, id: FSItem.Identifier, parent: FSItem.Identifier) {
        self.path = path
        self.id = id
        self.parent = parent
    }

    func descriptor() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        if fd < 0 { fd = open(path, O_RDONLY) }
        return fd
    }

    func closeDescriptor() {
        lock.lock()
        defer { lock.unlock() }
        if fd >= 0 { close(fd) }
        fd = -1
    }
}

func posixError() -> Error { fs_errorForPOSIXError(errno) }

func itemType(_ mode: mode_t) -> FSItem.ItemType {
    switch mode & S_IFMT {
    case S_IFDIR: .directory
    case S_IFLNK: .symlink
    case S_IFREG: .file
    default: .unknown
    }
}

final class PassthroughVolume: FSVolume, FSVolume.Operations, FSVolume.ReadWriteOperations, FSVolume.OpenCloseOperations {
    let root: String
    let rootNode: Node

    init(root: String) {
        self.root = root
        rootNode = Node(path: root, id: .rootDirectory, parent: .parentOfRoot)
        super.init(volumeID: FSVolume.Identifier(uuid: UUID()), volumeName: FSFileName(string: "passthrough"))
    }

    func itemID(_ st: stat, path: String) -> FSItem.Identifier {
        path == root ? .rootDirectory : FSItem.Identifier(rawValue: UInt64(st.st_ino)) ?? .invalid
    }

    func attributes(of node: Node) throws -> FSItem.Attributes {
        var st = stat()
        guard lstat(node.path, &st) == 0 else { throw posixError() }
        let a = FSItem.Attributes()
        a.type = itemType(st.st_mode)
        a.mode = UInt32(st.st_mode & ~S_IFMT & 0o7777) & ~0o222
        a.linkCount = UInt32(st.st_nlink)
        a.uid = st.st_uid
        a.gid = st.st_gid
        a.size = UInt64(st.st_size)
        a.allocSize = UInt64(st.st_blocks) * 512
        a.fileID = node.id
        a.parentID = node.parent
        a.flags = st.st_flags
        a.accessTime = st.st_atimespec
        a.modifyTime = st.st_mtimespec
        a.changeTime = st.st_ctimespec
        a.birthTime = st.st_birthtimespec
        return a
    }

    // MARK: volume

    var supportedVolumeCapabilities: FSVolume.SupportedCapabilities {
        let c = FSVolume.SupportedCapabilities()
        c.supportsHardLinks = false
        c.supportsSymbolicLinks = true
        c.supportsPersistentObjectIDs = true
        c.caseFormat = .insensitiveCasePreserving
        c.supports64BitObjectIDs = true
        return c
    }

    var volumeStatistics: FSStatFSResult {
        let r = FSStatFSResult(fileSystemTypeName: "passthrough")
        var s = statfs()
        if statfs(root, &s) == 0 {
            r.blockSize = Int(s.f_bsize)
            r.ioSize = 1 << 20
            r.totalBlocks = s.f_blocks
            r.availableBlocks = s.f_bavail
            r.freeBlocks = s.f_bfree
            r.totalFiles = s.f_files
            r.freeFiles = s.f_ffree
        }
        return r
    }

    var maximumLinkCount: Int { 1 }
    var maximumNameLength: Int { 255 }
    var restrictsOwnershipChanges: Bool { true }
    var truncatesLongNames: Bool { false }
    var maximumFileSize: UInt64 { UInt64(Int64.max) }

    func activate(options: FSTaskOptions, replyHandler: @escaping (FSItem?, Error?) -> Void) {
        replyHandler(rootNode, nil)
    }

    func deactivate(options: FSDeactivateOptions = [], replyHandler: @escaping (Error?) -> Void) {
        replyHandler(nil)
    }

    func mount(options: FSTaskOptions, replyHandler: @escaping (Error?) -> Void) { replyHandler(nil) }
    func unmount(replyHandler: @escaping () -> Void) { replyHandler() }
    func synchronize(flags: FSSyncFlags, replyHandler: @escaping (Error?) -> Void) { replyHandler(nil) }

    func reclaimItem(_ item: FSItem, replyHandler: @escaping (Error?) -> Void) {
        (item as? Node)?.closeDescriptor()
        replyHandler(nil)
    }

    // MARK: lookup and attributes

    func lookupItem(named name: FSFileName, inDirectory directory: FSItem, replyHandler: @escaping (FSItem?, FSFileName?, Error?) -> Void) {
        guard let dir = directory as? Node, let n = name.string else {
            return replyHandler(nil, nil, fs_errorForPOSIXError(EINVAL))
        }
        let path = dir.path + "/" + n
        var st = stat()
        guard lstat(path, &st) == 0 else { return replyHandler(nil, nil, posixError()) }
        replyHandler(Node(path: path, id: itemID(st, path: path), parent: dir.id), name, nil)
    }

    func getAttributes(_ desiredAttributes: FSItem.GetAttributesRequest, of item: FSItem, replyHandler: @escaping (FSItem.Attributes?, Error?) -> Void) {
        guard let node = item as? Node else { return replyHandler(nil, fs_errorForPOSIXError(EINVAL)) }
        do { replyHandler(try attributes(of: node), nil) } catch { replyHandler(nil, error) }
    }

    func setAttributes(_ newAttributes: FSItem.SetAttributesRequest, on item: FSItem, replyHandler: @escaping (FSItem.Attributes?, Error?) -> Void) {
        replyHandler(nil, fs_errorForPOSIXError(EROFS))
    }

    func enumerateDirectory(_ directory: FSItem, startingAt cookie: FSDirectoryCookie, verifier: FSDirectoryVerifier, attributes: FSItem.GetAttributesRequest?, packer: FSDirectoryEntryPacker, replyHandler: @escaping (FSDirectoryVerifier, Error?) -> Void) {
        guard let dir = directory as? Node else { return replyHandler(verifier, fs_errorForPOSIXError(EINVAL)) }
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() } catch {
            return replyHandler(verifier, posixError())
        }
        var index = Int(cookie.rawValue)
        while index < names.count + 2 {
            let next = FSDirectoryCookie(rawValue: UInt64(index + 1))
            let name: String
            let node: Node
            switch index {
            case 0:
                name = "."
                node = dir
            case 1:
                name = ".."
                node = Node(path: (dir.path as NSString).deletingLastPathComponent, id: dir.parent, parent: dir.parent)
            default:
                name = names[index - 2]
                let path = dir.path + "/" + name
                var st = stat()
                guard lstat(path, &st) == 0 else { index += 1; continue }
                node = Node(path: path, id: itemID(st, path: path), parent: dir.id)
            }
            var st = stat()
            let type: FSItem.ItemType = lstat(node.path, &st) == 0 ? itemType(st.st_mode) : .directory
            let attrs = attributes == nil ? nil : try? self.attributes(of: node)
            if !packer.packEntry(name: FSFileName(string: name), itemType: type, itemID: node.id, nextCookie: next, attributes: attrs) {
                break
            }
            index += 1
        }
        replyHandler(FSDirectoryVerifier(rawValue: 1), nil)
    }

    func readSymbolicLink(_ item: FSItem, replyHandler: @escaping (FSFileName?, Error?) -> Void) {
        guard let node = item as? Node else { return replyHandler(nil, fs_errorForPOSIXError(EINVAL)) }
        do { replyHandler(FSFileName(string: try FileManager.default.destinationOfSymbolicLink(atPath: node.path)), nil) }
        catch { replyHandler(nil, posixError()) }
    }

    // MARK: read only

    func createItem(named name: FSFileName, type: FSItem.ItemType, inDirectory directory: FSItem, attributes newAttributes: FSItem.SetAttributesRequest, replyHandler: @escaping (FSItem?, FSFileName?, Error?) -> Void) {
        replyHandler(nil, nil, fs_errorForPOSIXError(EROFS))
    }

    func createSymbolicLink(named name: FSFileName, inDirectory directory: FSItem, attributes newAttributes: FSItem.SetAttributesRequest, linkContents contents: FSFileName, replyHandler: @escaping (FSItem?, FSFileName?, Error?) -> Void) {
        replyHandler(nil, nil, fs_errorForPOSIXError(EROFS))
    }

    func createLink(to item: FSItem, named name: FSFileName, inDirectory directory: FSItem, replyHandler: @escaping (FSFileName?, Error?) -> Void) {
        replyHandler(nil, fs_errorForPOSIXError(EROFS))
    }

    func removeItem(_ item: FSItem, named name: FSFileName, fromDirectory directory: FSItem, replyHandler: @escaping (Error?) -> Void) {
        replyHandler(fs_errorForPOSIXError(EROFS))
    }

    func renameItem(_ item: FSItem, inDirectory sourceDirectory: FSItem, named sourceName: FSFileName, to destinationName: FSFileName, inDirectory destinationDirectory: FSItem, overItem: FSItem?, replyHandler: @escaping (FSFileName?, Error?) -> Void) {
        replyHandler(nil, fs_errorForPOSIXError(EROFS))
    }

    func write(contents: Data, to item: FSItem, at offset: off_t, replyHandler: @escaping (Int, Error?) -> Void) {
        replyHandler(0, fs_errorForPOSIXError(EROFS))
    }

    // MARK: open, close, read

    func openItem(_ item: FSItem, modes: FSVolume.OpenModes, replyHandler: @escaping (Error?) -> Void) {
        if modes.contains(.write) { return replyHandler(fs_errorForPOSIXError(EROFS)) }
        replyHandler(nil)
    }

    func closeItem(_ item: FSItem, modes: FSVolume.OpenModes, replyHandler: @escaping (Error?) -> Void) {
        replyHandler(nil)
    }

    func read(from item: FSItem, at offset: off_t, length: Int, into buffer: FSMutableFileDataBuffer, replyHandler: @escaping (Int, Error?) -> Void) {
        guard let node = item as? Node else { return replyHandler(0, fs_errorForPOSIXError(EINVAL)) }
        let fd = node.descriptor()
        guard fd >= 0 else { return replyHandler(0, posixError()) }
        let n = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, min(length, $0.count), offset) }
        n < 0 ? replyHandler(0, posixError()) : replyHandler(n, nil)
    }
}
