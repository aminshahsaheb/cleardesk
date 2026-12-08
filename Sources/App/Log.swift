import os

/// Unified logging. Watch it live with:
///   log stream --predicate 'subsystem == "io.github.aminshahsaheb.cleardesk"' --level debug
enum Log {
    private static let subsystem = "io.github.aminshahsaheb.cleardesk"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let desktop = Logger(subsystem: subsystem, category: "desktop")
    static let updater = Logger(subsystem: subsystem, category: "updater")
}
