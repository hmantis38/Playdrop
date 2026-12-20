import Foundation
let id = "aB1-d3_gHi4"
for link in ["https://www.youtube.com/watch?v=\(id)&list=123", "https://youtu.be/\(id)?si=test",
             "https://m.youtube.com/shorts/\(id)", "https://youtube.com/live/\(id)"] {
    precondition(YouTube.id(URL(string: link)) == id)
}
for link in ["https://notyoutube.com/watch?v=\(id)", "https://youtube.com/watch?v=short",
             "https://www.youtube.com.evil.com/watch?v=\(id)", "file:///watch?v=\(id)"] {
    precondition(YouTube.id(URL(string: link)) == nil)
}
precondition(YouTube.links("https://youtu.be/\(id)\nhttps://youtube.com/watch?v=\(id)\nhttps://youtu.be/12345678901").count == 2)
precondition(clockTime(3601.9) == "1:00:01")
precondition(clockTime(.nan) == "0:00")
let data = LibraryData(folders: [Folder(id: UUID(), name: "Offline")])
let encoded = try JSONEncoder().encode(data)
let restored = try JSONDecoder().decode(LibraryData.self, from: encoded)
precondition(restored.folders.first?.name == "Offline")
print("Link, time and library model tests passed")
var tilt = Tilt()
tilt.sample(x: -0.92, y: 0.01)
precondition(tilt.turns == 0)
tilt.sample(x: -0.93, y: -0.02)
precondition(tilt.turns == 1)
for _ in 0..<3 { tilt.sample(x: 0.01, y: -0.01) }
precondition(tilt.turns == 1)
for _ in 0..<2 { tilt.sample(x: 0.92, y: -0.01) }
precondition(tilt.turns == -1)
for _ in 0..<2 { tilt.sample(x: 0.04, y: -0.98) }
precondition(tilt.turns == 0)
for (fraction, expected) in [(0.0, 75.0), (0.5, 170.0), (1.0, 265.0)] {
    precondition(previewCenter(width: 340, imageWidth: 150, fraction: fraction) == expected)
}
print("Tilt stability, landscape directions and thumbnail bounds passed")
let oldIndex = Data(#"{"movies":[],"folders":[],"jobs":[]}"#.utf8)
var collection = try JSONDecoder().decode(LibraryData.self, from: oldIndex)
precondition(collection.playlists.isEmpty)
func sampleMovie(_ name: String) -> Movie {
    Movie(id: UUID(), title: name, channel: "Test", videoID: nil, file: name, duration: 42,
          height: 720, bytes: 42, folder: nil)
}
let one = sampleMovie("One"), two = sampleMovie("Two"), three = sampleMovie("Three")
collection.movies = [one, two, three]
let destination = UUID()
collection.move([one.id, three.id], to: destination)
precondition(collection.movies.map(\.folder) == [destination, nil, destination])
var mix = Playlist(id: UUID(), name: "Favorites")
mix.append([two.id, one.id, two.id])
mix.append([one.id, three.id])
precondition(collection.orderedMovies(mix).map(\.title) == ["Two","One","Three"])
collection.playlists = [mix, Playlist(id: UUID(), name: "Again", ids: [one.id, two.id])]
let snapshot = try JSONEncoder().encode(collection)
var reopened = try JSONDecoder().decode(LibraryData.self, from: snapshot)
precondition(reopened.playlists[0].ids == mix.ids)
reopened.playlists.removeAll()
precondition(reopened.movies.count == 3)
collection.forget([one.id, three.id])
precondition(collection.playlists.allSatisfy { $0.ids == [two.id] })
precondition(collection.movies.map(\.id) == [two.id])
print("Legacy library, bulk moves, playlist order, persistence, duplicates and deletion passed")
