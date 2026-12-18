import Foundation

public struct ReachableFolder: Sendable, Equatable {
    public let name: String
    public let path: String
    public let isProtectedByPrivacy: Bool
}

public enum Folders {
    public static func reachable(home: String = UserHome.path) -> [ReachableFolder] {
        [
            ReachableFolder(name: "Desktop", path: home + "/Desktop", isProtectedByPrivacy: true),
            ReachableFolder(name: "Documents", path: home + "/Documents", isProtectedByPrivacy: true),
            ReachableFolder(name: "Code", path: home + "/Code", isProtectedByPrivacy: false),
            ReachableFolder(name: "Downloads", path: home + "/Downloads", isProtectedByPrivacy: true),
            ReachableFolder(name: "Music", path: home + "/Music", isProtectedByPrivacy: false),
        ]
    }

    static func containing(_ path: String, in folders: [ReachableFolder]) -> ReachableFolder? {
        folders.first { path == $0.path || path.hasPrefix($0.path + "/") }
    }

    static func shortName(_ folder: ReachableFolder) -> String { "~/" + folder.name }

    static func summary(_ folders: [ReachableFolder]) -> String {
        let names = folders.map(shortName)
        let list = names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        return "read audio and video files in \(list), and write only the custom language models it builds, inside its own container"
    }
}
