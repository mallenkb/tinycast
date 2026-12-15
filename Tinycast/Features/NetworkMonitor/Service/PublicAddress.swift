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
        configuration.timeoutIntervalForRequest = 4
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        for endpoint in ["https://ipinfo.io/json", "https://api64.ipify.org?format=json"] {
            try Task.checkCancellation()
            guard let url = URL(string: endpoint),
                let (data, response) = try? await session.data(from: url),
                (response as? HTTPURLResponse)?.statusCode == 200,
                let address = try? JSONDecoder().decode(Self.self, from: data), !address.ip.isEmpty
            else { continue }
            return address
        }
        throw URLError(.badServerResponse)
    }
}
