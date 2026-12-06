import SwiftUI
import TallyKit

/// LIVE DESIGN VALUES FROM THE LAPTOP, in a DEBUG build only.
///
/// Polls `tokens.json` on the laptop twice a second and, when it changes, hands
/// it to `Tokens` and bumps `version`. The root view is keyed on `version`, so
/// the whole screen redraws with the new values. Nothing is built or installed:
/// edit the file, look at the mirrored phone.
///
/// ALLOWED TO FAIL, ALWAYS, like sync. Off the LAN, or with the laptop's server
/// down, every request fails quietly and the compiled defaults stand. A release
/// build does not contain this at all.
///
/// A raw IP rather than `the desktop.local`: App Transport Security does not apply to
/// numeric addresses, which is also how sync reaches the server over plain http, so no
/// Info.plist exception is needed. `tools/tokens.sh` serves it.
@MainActor
final class TokenWatch: ObservableObject {
    @Published private(set) var version = 0

    static let url = URL(string: "http://192.0.2.5:8765/tokens.json")!

    private var last: Data?
    private var task: Task<Void, Never>?

    func start() {
        #if DEBUG
        guard !Flavor.release, task == nil else { return }
        task = Task { [weak self] in
            let session = URLSession(configuration: .ephemeral)
            while !Task.isCancelled {
                var request = URLRequest(url: TokenWatch.url, timeoutInterval: 2)
                request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                if let (data, response) = try? await session.data(for: request),
                   (response as? HTTPURLResponse)?.statusCode == 200 {
                    self?.take(data)
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        #endif
    }

    private func take(_ data: Data) {
        guard data != last,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        last = data
        Tokens.shared.replace(with: json)
        version += 1
    }
}
