import Foundation

extension URL {
    /// A URL written in the source. An invalid literal is a programmer error.
    init(literal: StaticString) {
        guard let url = URL(string: "\(literal)") else {
            preconditionFailure("Invalid URL literal: \(literal)")
        }
        self = url
    }
}
