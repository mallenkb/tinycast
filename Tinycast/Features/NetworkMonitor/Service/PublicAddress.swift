import Foundation

struct PublicAddress: Decodable, Sendable {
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
        configuration.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        guard let url = URL(string: "https://ipinfo.io/json") else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}
