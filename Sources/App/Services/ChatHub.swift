import Vapor

actor ChatHub {
    private var rooms: [UUID: [UUID: WebSocket]] = [:]

    func join(lessonID: UUID, socket: WebSocket) -> UUID {
        let connectionID = UUID()
        rooms[lessonID, default: [:]][connectionID] = socket
        return connectionID
    }

    func leave(lessonID: UUID, connectionID: UUID) {
        rooms[lessonID]?[connectionID] = nil
        if rooms[lessonID]?.isEmpty == true {
            rooms[lessonID] = nil
        }
    }

    func subscribersCount(lessonID: UUID) -> Int {
        rooms[lessonID]?.count ?? 0
    }

    func broadcast(lessonID: UUID, text: String) async {
        guard let sockets = rooms[lessonID]?.values else { return }
        for socket in sockets where !socket.isClosed {
            try? await socket.send(text)
        }
    }
}

extension Application {
    private struct ChatHubKey: StorageKey { typealias Value = ChatHub }

    var chatHub: ChatHub {
        get { storage[ChatHubKey.self]! }
        set { storage[ChatHubKey.self] = newValue }
    }
}
