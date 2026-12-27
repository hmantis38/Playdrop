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

// Jobs saved on 1.3 must remain queued on upgrade.
let prior = Data(#"{"id":"C7F20021-A0A6-4F16-902C-B7D345598AF2","videoID":"12345678901","quality":720,"longQuality":360,"title":"Existing"}"#.utf8)
var queued = try JSONDecoder().decode(Download.self, from: prior)
precondition(queued.transfer == nil && queued.attempts == nil)
let streamURL = URL(string: "https://rr1.googlevideo.com/videoplayback?secret=private")!
let visual = ResolvedVideo.Track(url: streamURL, headers: ["User-Agent":"YT", "Cookie":"secret"], bytes: 900, format: "137")
let sound = ResolvedVideo.Track(url: streamURL, headers: [:], bytes: 100, format: "140")
let request = try visual.request()
precondition(!request.allowsCellularAccess && !request.allowsExpensiveNetworkAccess && !request.httpShouldHandleCookies)
precondition(request.value(forHTTPHeaderField: "User-Agent") == "YT" && request.value(forHTTPHeaderField: "Cookie") == nil)
for bad in ["http://rr1.googlevideo.com/video","https://fakegooglevideo.com/","https://rr1.googlevideo.com.evil.test/"] {
    let track = ResolvedVideo.Track(url: URL(string: bad)!, headers: [:], bytes: 0, format: "")
    precondition((try? track.request()) == nil)
}
let video = ResolvedVideo(title: "Sample", channel: "Channel", tracks: [visual, sound])
let transfer = try Transfer(video)
queued.transfer = transfer
let pending = try JSONEncoder().encode(queued)
precondition(!String(decoding: pending, as: UTF8.self).contains("private"))
let afterLaunch = try JSONDecoder().decode(Download.self, from: pending)
precondition(afterLaunch.transfer?.index(for: transfer.key(1)) == 1)
let replacement = try Transfer(video)
precondition(replacement.index(for: transfer.key(1)) == nil)
precondition(transfer.accepts(0, status: 200, count: 900))
precondition(!transfer.accepts(0, status: 403, count: 900))
precondition(!transfer.accepts(1, status: 206, count: 70))
precondition(!transfer.accepts(1, status: 200, count: 0))
precondition(transfer.fraction([transfer.key(0): 0.5, transfer.key(1): 1]) == 0.55)
print("Wi-Fi requests, queue migration, per-track progress, incomplete responses and retry isolation passed")
let rerun = try Transfer(video, previous: transfer)
precondition(rerun.folderID == transfer.folderID && rerun.key(0) != transfer.key(0))
let alternate = ResolvedVideo.Track(url: streamURL, headers: [:], bytes: 100, format: "other")
let changed = try Transfer(ResolvedVideo(title: "Sample", channel: "Channel", tracks: [visual, alternate]), previous: transfer)
precondition(changed.folderID != transfer.folderID)
let fresh = Download(id: UUID(), videoID: "01234567890", quality: 360, longQuality: -1, folder: nil, title: "Next")
let waiting = DownloadQueue([fresh], missing: [], running: []) { _ in false }
precondition(waiting.candidate(onWifi: false) == nil && waiting.candidate(onWifi: true)?.id == fresh.id)
let recovery = DownloadQueue([queued, fresh], missing: [transfer.token], running: []) { _ in false }
precondition(recovery.candidate(onWifi: false) == nil && recovery.candidate(onWifi: true)?.id == queued.id)
let inflight = DownloadQueue([queued, fresh], missing: [transfer.token], running: [transfer.key(1)]) { _ in false }
precondition(inflight.candidate(onWifi: true)?.id == fresh.id)
let full = DownloadQueue(Array(repeating: queued, count: 4) + [fresh], missing: [], running: []) { _ in false }
precondition(full.candidate(onWifi: true) == nil)
let offlineMerge = DownloadQueue([fresh, queued], missing: [], running: []) { $0.id == queued.id }
precondition(offlineMerge.candidate(onWifi: false)?.id == queued.id)
print("Offline assembly, Wi-Fi waiting, recovery order, transfer limit and track reuse passed")
