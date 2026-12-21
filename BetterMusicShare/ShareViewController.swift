import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The "BetterMusic" entry in the share sheet.
///
/// With a free Apple ID there are no App Groups, so the extension can't share
/// storage with the app. It finds the TikTok link in what was shared and opens
/// `bettermusic://import?url=…`; the app then does the actual import.
/// If iOS won't let the extension open the app, the link goes on the clipboard
/// and the app offers to import it the next time it opens.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let host = UIHostingController(rootView: ShareCardView(model: model) { [weak self] in
            self?.finish()
        })
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { await handleSharedItems() }
    }

    @MainActor
    private func handleSharedItems() async {
        let texts = await collectSharedText()
        guard let link = ShareLinkFinder.bestLink(in: texts) else {
            model.state = .noLink
            return
        }

        let encoded = link.absoluteString.addingPercentEncoding(withAllowedCharacters: .musicQueryValueAllowed) ?? ""
        guard let appURL = URL(string: "bettermusic://import?url=\(encoded)") else {
            model.state = .noLink
            return
        }

        if openContainingApp(appURL) {
            model.state = .opening
            try? await Task.sleep(for: .milliseconds(400))
            finish()
        } else {
            UIPasteboard.general.string = link.absoluteString
            model.state = .copied
        }
    }

    /// Gathers URLs and text from the shared items. TikTok shares a URL and/or text containing one.
    private func collectSharedText() async -> [String] {
        var results: [String] = []
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        for item in items {
            if let text = item.attributedContentText?.string, !text.isEmpty {
                results.append(text)
            }
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) {
                    if let url = value as? URL { results.append(url.absoluteString) }
                    else if let string = value as? String { results.append(string) }
                    else if let data = value as? Data, let string = String(data: data, encoding: .utf8) { results.append(string) }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
                    if let string = value as? String { results.append(string) }
                    else if let url = value as? URL { results.append(url.absoluteString) }
                }
            }
        }
        return results
    }

    /// Walks the responder chain to the host UIApplication and calls
    /// `open(_:options:completionHandler:)` on it. That method is marked unavailable
    /// in extensions, so it's looked up at runtime: Xcode requires extensions to be
    /// built with APPLICATION_EXTENSION_API_ONLY = YES.
    @discardableResult
    private func openContainingApp(_ url: URL) -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, Any?) -> Void
        var responder: UIResponder? = self
        while let current = responder {
            if current is UIApplication, current.responds(to: selector) {
                let open = unsafeBitCast(current.method(for: selector), to: OpenURL.self)
                open(current, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = current.next
        }
        return false
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}

// MARK: - Link finding

enum ShareLinkFinder {
    /// Prefers a TikTok link; otherwise returns any web link, and the app explains if it isn't supported.
    static func bestLink(in texts: [String]) -> URL? {
        var fallback: URL?
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, options: [], range: range) {
                guard let url = match.url, let host = url.host?.lowercased() else { continue }
                if host == "tiktok.com" || host.hasSuffix(".tiktok.com") { return url }
                if fallback == nil, url.scheme?.hasPrefix("http") == true { fallback = url }
            }
        }
        return fallback
    }
}

extension CharacterSet {
    static let musicQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()
}

// MARK: - UI

@MainActor
final class ShareModel: ObservableObject {
    enum State {
        case working, opening, copied, noLink
    }
    @Published var state: State = .working
}

private struct ShareCardView: View {
    @ObservedObject var model: ShareModel
    let onDone: () -> Void

    private let accent = Color(red: 1, green: 0.58, blue: 0.36)

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
                .onTapGesture { if model.state != .working && model.state != .opening { onDone() } }

            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(accent.opacity(0.2)).frame(width: 64, height: 64)
                    Image(systemName: symbol)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(accent)
                }
                Text(title)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if model.state == .working || model.state == .opening {
                    ProgressView().tint(accent)
                } else {
                    Button(action: onDone) {
                        Text("Done")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Capsule().fill(accent))
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 340)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(red: 0.137, green: 0.122, blue: 0.114))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.08))
            )
            .padding(24)
        }
        .preferredColorScheme(.dark)
    }

    private var symbol: String {
        switch model.state {
        case .working, .opening: return "waveform"
        case .copied: return "doc.on.clipboard.fill"
        case .noLink: return "link.badge.plus"
        }
    }

    private var title: String {
        switch model.state {
        case .working: return "Finding the link…"
        case .opening: return "Opening BetterMusic…"
        case .copied: return "Link copied"
        case .noLink: return "No link found"
        }
    }

    private var message: String {
        switch model.state {
        case .working, .opening:
            return "BetterMusic will try to fetch the audio."
        case .copied:
            return "Open BetterMusic and tap Paste on the banner to import it. If the link can't be fetched, save the video in TikTok and import it from Photos."
        case .noLink:
            return "Share a TikTok using Share → BetterMusic, or save the video in TikTok and import it from Photos inside BetterMusic."
        }
    }
}
