import SwiftUI
import WebKit

@MainActor
final class WebSession: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    @Published var current: URL?
    @Published var title = ""
    @Published var back = false
    @Published var forward = false
    @Published var progress = 0.0
    @Published var error: String?
    private var observations = [NSKeyValueObservation]()

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        observations = [watch(\.url), watch(\.title), watch(\.canGoBack), watch(\.canGoForward), watch(\.estimatedProgress)]
    }

    private func watch<T>(_ key: KeyPath<WKWebView, T>) -> NSKeyValueObservation {
        web.observe(key, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.current = self.web.url
                self.title = (self.web.title ?? "").replacingOccurrences(of: " - YouTube", with: "")
                self.back = self.web.canGoBack
                self.forward = self.web.canGoForward
                self.progress = self.web.estimatedProgress
            }
        }
    }

    func load(_ url: URL = URL(string: "https://m.youtube.com/")!) {
        error = nil
        web.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url, url.scheme == "https" { load(url) }
        return nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError problem: Error) {
        if (problem as NSError).code != NSURLErrorCancelled { error = problem.localizedDescription }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { error = nil }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
}

private struct WebSurface: UIViewRepresentable {
    let session: WebSession
    func makeUIView(context: Context) -> WKWebView { session.web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct Browser: View {
    let active: Bool
    let select: (Batch) -> Void
    @StateObject private var session = WebSession()
    @State private var input = ""
    @State private var playlistError = false
    @FocusState private var focused: Bool

    private var playlist: Bool {
        guard let url = session.current, let host = url.host?.lowercased() else { return false }
        return ["youtube.com", "m.youtube.com", "www.youtube.com"].contains(host) && url.path == "/playlist"
    }

    private func reviewPlaylist() {
        // Read video links from playlist rows only, excluding suggestions and navigation.
        let script = """
        Array.from(document.querySelectorAll('ytm-playlist-video-renderer a[href], ytd-playlist-video-renderer a[href], ytm-playlist-video-list-renderer a[href], ytd-playlist-video-list-renderer a[href]'),
            a => a.href)
        """
        session.web.evaluateJavaScript(script) { result, _ in
            let urls = result as? [String] ?? []
            var seen = Set<String>()
            let links = urls.compactMap { YouTube.id(URL(string: $0)) }
                .filter { seen.insert($0).inserted }
                .map { "https://youtu.be/" + $0 }
            guard !links.isEmpty else { playlistError = true; return }
            select(Batch(playlistLinks: links.joined(separator: "\n")))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { session.web.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!session.back).accessibilityLabel("Back")
                Button { session.web.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!session.forward).accessibilityLabel("Forward")
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search YouTube or paste link", text: $input)
                        .font(.subheadline).focused($focused).submitLabel(.search)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .onSubmit {
                            if !input.isEmpty { session.load(YouTube.page(input)) }
                            focused = false
                            input = ""
                        }
                    if !input.isEmpty {
                        Button { input = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel("Clear")
                    }
                }.padding(10).background(Color(uiColor: .secondarySystemFill), in: Capsule())
                Button { session.load() } label: { Image(systemName: "house") }.accessibilityLabel("YouTube home")
            }.padding(.horizontal, 14).padding(.vertical, 9).tint(.primary)
            ZStack(alignment: .top) {
                WebSurface(session: session)
                if session.progress > 0, session.progress < 1 { ProgressView(value: session.progress) }
                if let error = session.error {
                    ContentUnavailableView {
                        Label("Couldn’t load YouTube", systemImage: "wifi.slash")
                    } description: { Text(error) } actions: {
                        Button("Reload") { session.load(session.current ?? YouTube.page("youtube.com")) }
                    }.background(.background)
                }
            }
            if let video = YouTube.id(session.current) {
                HStack {
                    Text(session.title.isEmpty ? "Current video" : session.title)
                        .lineLimit(2).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        session.web.pauseAllMediaPlayback(completionHandler: nil)
                        select(Batch(video: video, title: session.title))
                    } label: { Label("Download", systemImage: "arrow.down") }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).font(.subheadline.bold())
                }.padding(.horizontal, 14).padding(.vertical, 10).background(.bar)
            } else if playlist {
                HStack {
                    Text("Scroll to load more playlist videos.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Review links", action: reviewPlaylist).buttonStyle(.borderedProminent)
                }.padding(.horizontal, 14).padding(.vertical, 10).background(.bar)
            } else if !focused {
                Label("Open a video to download it", systemImage: "arrow.down.circle")
                    .font(.footnote).foregroundStyle(.secondary).padding(.vertical, 10)
            }
        }
        .alert("No playlist links found", isPresented: $playlistError) {
            Button("OK") {}
        } message: { Text("Wait for the playlist to load or use Downloads → + → Paste links.") }
        .onAppear { if active && session.web.url == nil { session.load() } }
        .onDisappear { session.web.pauseAllMediaPlayback(completionHandler: nil) }
        .onChange(of: active) { _, visible in
            if visible && session.web.url == nil { session.load() }
            if !visible { session.web.pauseAllMediaPlayback(completionHandler: nil) }
        }
    }
}
