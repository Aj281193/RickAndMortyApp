import Foundation

protocol CharacterRepositoryProtocol {
    func fetchCharacters(pageToken: String?, name: String?) async throws -> CharactersModel
}

final class CharacterRepository: CharacterRepositoryProtocol {
  
    private let service: APIServiceProtocol
    
    init(service: APIServiceProtocol) {
        self.service = service
    }
    

    func fetchCharacters(pageToken: String?, name: String?) async throws -> CharactersModel {
        var components: [String] = []
        
        var pageValue: String? = nil
        var nameValue: String? = name
        
        if let pageToken, !pageToken.isEmpty {
            if let url = URL(string: pageToken), let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
                // Extract page and name from the full next URL if present
                if let pageItem = queryItems.first(where: { $0.name == "page" }), let value = pageItem.value, !value.isEmpty {
                    pageValue = value
                }
                if nameValue == nil || nameValue?.isEmpty == true, let nameItem = queryItems.first(where: { $0.name == "name" }), let value = nameItem.value, !value.isEmpty {
                    nameValue = value
                }
            } else {
                // Treat token as a page number
                pageValue = pageToken
            }
        }
        
        if let pageValue, !pageValue.isEmpty {
            components.append("page=\(pageValue)")
        }
        if let nameValue, !nameValue.isEmpty {
            let encodedName = nameValue.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? nameValue
            components.append("name=\(encodedName)")
        }
        
        let query = components.isEmpty ? "" : "?" + components.joined(separator: "&")
        let path = "/character\(query)"
        return try await service.get(path, as: CharactersModel.self)
    }
}

