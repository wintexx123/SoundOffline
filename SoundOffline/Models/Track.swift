import Foundation

struct Track: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var artist: String
    var fileName: String?
    var artworkFileName: String?
    var artworkURL: String?
    var soundcloudID: Int?
    var transcodingURL: String?
    var trackAuthorization: String?
    var isDRMLocked: Bool?
    var duration: TimeInterval
    var dateAdded: Date
    var waveformSamples: [Float]?

    var isDownloadedOffline: Bool {
        guard let fileName, !fileName.isEmpty else { return false }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tracks", isDirectory: true)
            .appendingPathComponent(fileName)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            return false
        }
        return size.intValue >= 24_000
    }

    init(
        id: UUID = UUID(),
        title: String,
        artist: String = "Неизвестный исполнитель",
        fileName: String? = nil,
        artworkFileName: String? = nil,
        artworkURL: String? = nil,
        soundcloudID: Int? = nil,
        transcodingURL: String? = nil,
        trackAuthorization: String? = nil,
        isDRMLocked: Bool? = nil,
        duration: TimeInterval = 0,
        dateAdded: Date = Date(),
        waveformSamples: [Float]? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.fileName = fileName
        self.artworkFileName = artworkFileName
        self.artworkURL = artworkURL
        self.soundcloudID = soundcloudID
        self.transcodingURL = transcodingURL
        self.trackAuthorization = trackAuthorization
        self.isDRMLocked = isDRMLocked
        self.duration = duration
        self.dateAdded = dateAdded
        self.waveformSamples = waveformSamples
    }
}
