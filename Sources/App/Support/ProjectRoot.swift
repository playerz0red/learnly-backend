import Foundation

enum ProjectRoot {
    static func adoptIfNeeded() {
        let fileManager = FileManager.default
        let marker = "Public/openapi.yaml"
        if fileManager.fileExists(atPath: fileManager.currentDirectoryPath + "/" + marker) {
            return
        }
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if fileManager.fileExists(atPath: root.appendingPathComponent(marker).path) {
            fileManager.changeCurrentDirectoryPath(root.path)
        }
    }
}
