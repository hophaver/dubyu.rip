import AppKit
import Foundation

struct RemovableDriveInfo: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let name: String
    let url: URL
}

@MainActor
final class RemovableDriveMonitor: ObservableObject {
    @Published var availableDrives: [RemovableDriveInfo] = []
    
    private var observerTokens: [Any] = []
    
    var onDriveMounted: ((RemovableDriveInfo) -> Void)?
    
    init() {
        startMonitoring()
        scanMountedVolumes()
    }
    
    func scanMountedVolumes() {
        let keys: [URLResourceKey] = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeLocalizedNameKey, .volumeIsRootFileSystemKey]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) else {
            return
        }
        
        var drives: [RemovableDriveInfo] = []
        for url in urls {
            if isRemovable(url: url) {
                let name = volumeName(for: url)
                drives.append(RemovableDriveInfo(name: name, url: url))
            }
        }
        self.availableDrives = drives
    }
    
    private func startMonitoring() {
        let center = NSWorkspace.shared.notificationCenter
        
        let mountToken = center.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self else { return }
            if let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
                if self.isRemovable(url: url) {
                    let drive = RemovableDriveInfo(name: self.volumeName(for: url), url: url)
                    if !self.availableDrives.contains(where: { $0.url == url }) {
                        self.availableDrives.append(drive)
                    }
                    self.onDriveMounted?(drive)
                }
            }
        }
        
        let unmountToken = center.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self else { return }
            if let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
                self.availableDrives.removeAll { $0.url == url }
            }
        }
        
        observerTokens = [mountToken, unmountToken]
    }
    
    private func isRemovable(url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsRootFileSystemKey]) else {
            return false
        }
        if values.volumeIsRootFileSystem == true {
            return false
        }
        return values.volumeIsRemovable == true || values.volumeIsEjectable == true
    }
    
    private func volumeName(for url: URL) -> String {
        if let name = (try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName, !name.isEmpty {
            return name
        }
        return url.lastPathComponent
    }
}
