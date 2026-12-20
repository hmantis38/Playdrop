import Foundation

enum CareReminders {
    static func reset(last: Date?) async {}
}

@main
struct CareTests {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "dist/source.json"))
        let latest = try Care.decode(data)[0]
        let build = Int(latest.buildVersion)!
        precondition(!latest.needsIPA(revision: latest.commit, build: build))
        precondition(!latest.needsIPA(revision: latest.commit, build: build - 1))
        precondition(latest.needsIPA(revision: "previous", build: build - 1))
        precondition(!latest.needsIPA(revision: "previous", build: build + 1))
        let altered = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: latest.downloadURL, with: "https://example.org/other.ipa")
        precondition((try? Care.decode(Data(altered.utf8))) == nil)
        let ipa = try Data(contentsOf: URL(fileURLWithPath: "dist/Playdrop.ipa"))
        try Care.verify(ipa, latest.sha256)
        precondition((try? Care.verify(Data("mismatch".utf8), latest.sha256)) == nil)
        print("App vs engine routing, trusted origin, IPA integrity and rollback checks passed")
    }
}
