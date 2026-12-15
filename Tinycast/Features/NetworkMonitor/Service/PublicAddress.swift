import Foundation
import Network

struct PublicAddress: Sendable {
    let ip: String
    let country: String?

    var flag: String {
        guard let country, country.utf8.count == 2, country.utf8.allSatisfy({ (65...90).contains($0) }) else {
            return ""
        }
        return String(
            String.UnicodeScalarView(country.unicodeScalars.compactMap { UnicodeScalar($0.value + 127397) }))
    }

    @concurrent static func lookup() async throws -> Self {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 4
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        guard let url = URL(string: "https://www.cloudflare.com/cdn-cgi/trace") else {
            throw URLError(.badURL)
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard let value = lines.first(where: { $0.hasPrefix("ip=") }) else {
            throw URLError(.cannotParseResponse)
        }
        let ip = String(value.dropFirst(3))
        guard IPv4Address(ip) != nil || IPv6Address(ip) != nil else { throw URLError(.cannotParseResponse) }
        let country = lines.first(where: { $0.hasPrefix("loc=") }).map { String($0.dropFirst(4)) }
        return Self(ip: ip, country: country)
    }
}
