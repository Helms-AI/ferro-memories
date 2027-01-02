import Foundation

/// Where this build keeps its memories, settings and models. A preview has its own folder, so it never touches the normal app's.
public enum AppFolders {
    public static func data(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isPreview: Bool = BuildIdentity.isPreview,
        dataFolder: String = BuildIdentity.dataFolder
    ) -> URL {
        isPreview
            ? home.appendingPathComponent("Library/Application Support/\(dataFolder)", isDirectory: true)
            : home.appendingPathComponent(".ferro-memories", isDirectory: true)
    }

    public static var cloudSync: URL { data().appendingPathComponent("cloud-sync", isDirectory: true) }
}
