/// WHICH BUILD THIS IS (GitHub #13).
///
/// Two builds from one tree, decided 2026-10-06: HIS, which syncs to the server and is
/// backed up nightly to the RAID, and the RELEASE build, "PPL Tally", which is
/// local only with CSV export as its backup - nobody else has a the server.
///
/// `tools/release.sh` flips this to true for the length of a release build and
/// puts it back afterwards, even on failure. It is false in every commit; a
/// true here would quietly turn his own sync off.
public enum Flavor {
    public static let release = false
}
