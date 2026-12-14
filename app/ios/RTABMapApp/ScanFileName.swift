import Foundation

/// The names the scanning screen accepts for the files it writes into Documents under a name the user typed.
enum ScanFileName {
    /// The scanner's own working databases in Documents, which it replaces or removes: a scan saved or renamed to one
    /// of them would be lost.
    static let workingDatabases = ["rtabmap.tmp.db", "rtabmap.tmp.recovery.db"]

    /// Whether `fileName`, with its extension ("Kitchen.zip"), may name a file written into Documents: it has no
    /// slash, which would leave Documents or reach a folder that does not exist.
    static func isAllowed(_ fileName: String) -> Bool {
        !fileName.contains("/")
    }

    /// Whether `fileName`, with its extension ("Kitchen.db"), may name a scan database: it is allowed in Documents, and
    /// it is not one of the working databases, in any case.
    static func isAllowedForScan(_ fileName: String) -> Bool {
        isAllowed(fileName) && !workingDatabases.contains(fileName.lowercased())
    }
}
