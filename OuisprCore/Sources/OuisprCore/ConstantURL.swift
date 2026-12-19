// OuisprCore/Sources/OuisprCore/ConstantURL.swift
// A URL written in the source, without a force unwrap at every call site.
import Foundation

extension URL {
    /// A URL from a string literal the source controls.
    ///
    /// WHY not `URL(string:)!`: the project bans force unwraps, and SwiftLint versions
    /// disagree on whether a literal's unwrap needs a `disable`. A literal that does not
    /// parse is a programming error, caught the first time the screen is built.
    public init(constant string: StaticString) {
        guard let url = URL(string: "\(string)") else {
            preconditionFailure("Malformed URL literal: \(string)")
        }
        self = url
    }
}
