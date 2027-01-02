import Foundation

struct Playlist: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    var trackIDs: [UUID]
    var dateCreated: Date
    var soundcloudPlaylistID: Int?
    var secretToken: String?

    init(
        id: UUID = UUID(),
        name: String,
        trackIDs: [UUID] = [],
        dateCreated: Date = Date(),
        soundcloudPlaylistID: Int? = nil,
        secretToken: String? = nil
    ) {
        self.id = id
        self.name = name
        self.trackIDs = trackIDs
        self.dateCreated = dateCreated
        self.soundcloudPlaylistID = soundcloudPlaylistID
        self.secretToken = secretToken
    }
}
