import Foundation

/// HIS BODYWEIGHT, logged with the session the way the gym is (2026-10-07).
///
/// Entered on the idle screen and remembered on the phone; every session that
/// starts after that carries it. Pounds stored, like every other weight; typed
/// with `kg` on the end it is converted, and shown back in whichever unit he
/// last typed.
extension Store {
    nonisolated static let bodyweightKey = "bodyweight.lb"
    nonisolated static let bodyweightKgKey = "bodyweight.kg"

    /// The latest he entered, else the latest any session carries.
    public var bodyweight: Double? {
        let typed = UserDefaults.standard.double(forKey: Store.bodyweightKey)
        if typed > 0 { return typed }
        return liveSessions.sorted { $0.startTs > $1.startTs }.lazy.compactMap(\.bodyweight).first
    }

    /// `174 lb` or `79 kg`, or nil before he has ever entered one.
    public var bodyweightText: String? {
        guard let lb = bodyweight else { return nil }
        if UserDefaults.standard.bool(forKey: Store.bodyweightKgKey) {
            return "\(weightText((lb / Shown.lbPerKg * 10).rounded() / 10)) kg"
        }
        return "\(weightText((lb * 10).rounded() / 10)) lb"
    }

    /// From what he typed: `174`, `174lb`, `79 kg`. False if it is not a
    /// believable bodyweight, so a typo is refused rather than logged.
    @discardableResult
    public func setBodyweight(_ typed: String) -> Bool {
        let text = typed.lowercased().replacingOccurrences(of: " ", with: "")
        let kg = text.hasSuffix("kg")
        let digits = text.replacingOccurrences(of: "kg", with: "").replacingOccurrences(of: "lb", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(digits) else { return false }
        let lb = kg ? value * Shown.lbPerKg : value
        guard (60...700).contains(lb) else { return false }
        UserDefaults.standard.set(lb, forKey: Store.bodyweightKey)
        UserDefaults.standard.set(kg, forKey: Store.bodyweightKgKey)
        // A session already running takes it too: he weighed in late.
        if let index = doc.sessions.indices.last, doc.sessions[index].endTs == nil,
           doc.sessions[index].deletedAt == nil {
            doc.sessions[index].bodyweight = lb
            doc.sessions[index].updatedAt = Date()
            syncSoon()
        }
        objectWillChange.send()
        save()
        return true
    }
}
