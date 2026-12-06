import Foundation

/// WHICH GYM. Added 2026-10-07, his ask: "add simple way to add and select gyms".
///
/// Before this there was no choice at all: the gym was whatever the last
/// session said, and "Main Gym" when there was none - his gym, hardcoded,
/// which is also a release blocker for anyone who is not him.
///
/// THE LIST IS THE LOG. Every gym a live session happened at, most recent
/// first, so there is nothing to keep in step with the data. A gym he has just
/// ADDED has no session yet, so it is kept on the phone until he trains there;
/// after that the log carries it and the local copy is redundant. Nothing new
/// goes in the document, because the sync merge returns only the lists it
/// knows (see `alternates`).
///
/// THE CHOICE IS STICKY and local: picked once, it stays until he picks
/// another. Exercise identity is `(machine, gym)` and numbers never compare
/// across gyms, so the choice decides which history every default comes from.
extension Store {
    nonisolated static let chosenGymKey = "gym.chosen"
    nonisolated static let addedGymsKey = "gym.added"
    /// The name a gym gets before he has named one. Generic on purpose: the
    /// release build is somebody else's phone.
    nonisolated static let defaultGym = "Gym"

    /// The gym he picked, if he has picked one.
    nonisolated static var chosenGym: String? {
        UserDefaults.standard.string(forKey: chosenGymKey)
    }

    /// Where the next session will be: his pick, else where the last one was.
    static func currentGym(in doc: Document) -> String {
        chosenGym ?? doc.sessions.filter({ $0.deletedAt == nil }).last?.gym ?? defaultGym
    }

    /// Every gym, most recently used first, then ones added but not yet used.
    public var gyms: [String] {
        var out: [String] = []
        for session in liveSessions.sorted(by: { $0.startTs > $1.startTs })
        where !out.contains(session.gym) {
            out.append(session.gym)
        }
        // Added on this phone before gyms had ids, then the synced list.
        let added = UserDefaults.standard.stringArray(forKey: Store.addedGymsKey) ?? []
        let listed = (doc.gyms ?? []).filter { $0.deletedAt == nil }.map(\.id)
        let gone = Set((doc.gyms ?? []).filter { $0.deletedAt != nil }.map(\.id))
        for gym in added + listed + [lastGym] where !out.contains(gym) && !gone.contains(gym) {
            out.append(gym)
        }
        return out
    }

    /// THE USUAL GYM: where most of his days were. A day there needs no label;
    /// a day anywhere else says where, because its numbers stand alone.
    public var usualGym: String {
        let counts = Dictionary(liveSessions.map { ($0.gym, 1) }, uniquingKeysWith: +)
        return counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
            ?? lastGym
    }

    /// Pick a gym. Only at IDLE: a session in progress happened where it is.
    /// The proposal is rebuilt for it, so weights come from THAT gym's log.
    public func selectGym(_ gym: String) {
        let name = gym.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, case .idle(let split, _) = state else { return }
        UserDefaults.standard.set(name, forKey: Store.chosenGymKey)
        state = .idle(split, plan: Store.proposal(for: split, gym: name, from: doc))
        adoptDefaultPreset()
        save()
    }

    /// Add a gym and go there. A NAME he already has just selects that gym.
    /// A new one gets a generated id and an entry in `doc.gyms`, so it syncs
    /// and can be renamed later without touching a record. Returns its id.
    @discardableResult
    public func addGym(_ typed: String) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let known = gyms.first(where: { gymName($0).lowercased() == name.lowercased() }) {
            selectGym(known)
            return known
        }
        let id = "g-" + UUID().uuidString.prefix(8).lowercased()
        doc.gyms = (doc.gyms ?? []) + [Gym(id: id, name: name)]
        selectGym(id)
        save()
        syncSoon()   // a gym edit is worth sending: nothing else would, till launch
        return id
    }
}

// MARK: - Ids and names (2026-10-11)

public extension Store {
    /// The name he sees for a gym id: its entry in `doc.gyms`, else the id
    /// itself - which, for every gym from before ids, IS its name.
    func gymName(_ id: String) -> String {
        doc.gyms?.first { $0.id == id && $0.deletedAt == nil }?.name ?? id
    }

    /// Whether any live session happened at this gym. A gym with history can be
    /// renamed but not removed: removing it would orphan its sets.
    func hasHistory(_ gym: String) -> Bool {
        liveSessions.contains { $0.gym == gym }
    }

    /// RENAME: one edit to the gym's entry, nothing else (his ask: "renaming is
    /// trivial after that"). Every record joins on the id, which does not
    /// change. Refused for an empty name or one another gym already shows.
    @discardableResult
    func renameGym(_ id: String, to typed: String) -> Bool {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              !gyms.contains(where: { $0 != id && gymName($0).lowercased() == name.lowercased() })
        else { return false }
        var list = doc.gyms ?? []
        if let index = list.firstIndex(where: { $0.id == id }) {
            list[index].name = name
            list[index].updatedAt = Date()
            list[index].deletedAt = nil
        } else {
            list.append(Gym(id: id, name: name))
        }
        doc.gyms = list
        save()
        syncSoon()
        return true
    }

    /// REMOVE A GYM FROM THE LIST: only one with no history, so nothing is
    /// orphaned. A tombstone, so the removal travels. If it was the chosen gym,
    /// the usual one takes over.
    @discardableResult
    func removeGym(_ id: String) -> Bool {
        guard !hasHistory(id), gyms.count > 1 else { return false }
        var list = doc.gyms ?? []
        if let index = list.firstIndex(where: { $0.id == id }) {
            list[index].deletedAt = Date()
            list[index].updatedAt = Date()
        } else {
            list.append(Gym(id: id, name: id, deletedAt: Date()))
        }
        doc.gyms = list
        var added = UserDefaults.standard.stringArray(forKey: Store.addedGymsKey) ?? []
        added.removeAll { $0 == id }
        UserDefaults.standard.set(added, forKey: Store.addedGymsKey)
        if Store.chosenGym == id {
            UserDefaults.standard.removeObject(forKey: Store.chosenGymKey)
            if case .idle = state { selectGym(usualGym) }
        }
        save()
        syncSoon()
        return true
    }
}
