import Foundation

/// Two way sync with `server/tally-sync.py`, over the LAN or the VPN.
///
/// ONE REQUEST, AND IT MERGES. The whole document goes up, the merged document
/// comes back, and both sides end up holding the same thing. There is no
/// version, no conflict resolution and nothing to reconcile, because the merge
/// is a union by record id and the app only ever appends sets.
///
/// THIS IS ALLOWED TO FAIL, ALWAYS. The server is LAN and VPN only, so a gym
/// session simply will not reach it - and that is the design, not a fault. The
/// app is local-first: a failed sync costs nothing, leaves the document exactly
/// as it was, and the next successful one carries everything. Nothing in the
/// machine waits on it and nothing in the UI blocks on it.
public enum Sync {
    /// the server on the LAN. WireGuard clients route here too, so this one address
    /// works from home and from the tunnel.
    ///
    /// Hardcoded rather than a settings field, unlike teca's server address:
    /// that app might be handed to someone else running their own homeui, and
    /// this one will only ever talk to one machine.
    public static let url = URL(string: "http://192.0.2.5:8123/sync")!

    public enum Outcome: Equatable, Sendable {
        case merged(sessions: Int, sets: Int)
        case unreachable
        case refused(String)
    }

    private struct Envelope: Codable { var doc: Document }
    private struct Reply: Codable { var doc: Document }

    /// Send everything, take back what comes.
    ///
    /// Returns the merged document for the caller to adopt, or nil when nothing
    /// usable came back - in which case the caller keeps what it had.
    public static func run(_ doc: Document, token: String? = nil) async -> (Document?, Outcome) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        // Short. On a phone that is off the LAN this fails, and it should fail
        // quickly and quietly rather than hanging a screen for a minute.
        request.timeoutInterval = 6

        guard let body = try? JSONEncoder().encode(Envelope(doc: doc)) else {
            return (nil, .refused("could not encode"))
        }
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return (nil, .unreachable)
            }
            guard http.statusCode == 200 else {
                return (nil, .refused("HTTP \(http.statusCode)"))
            }
            guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
                return (nil, .refused("bad reply"))
            }
            return (reply.doc, .merged(sessions: reply.doc.sessions.count,
                                       sets: reply.doc.sets.count))
        } catch {
            return (nil, .unreachable)
        }
    }
}
