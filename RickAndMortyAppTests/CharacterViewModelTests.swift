import Foundation
import Testing
@testable import RickAndMortyApp

// MARK: - Helpers
private struct StubPage: Sendable {
    let nextToken: String?
    let items: [UIModel]
}

private final class MockCharacterRepository: CharacterRepositoryProtocol {
    enum Behavior {
        case pageProvider((String?) -> StubPage?)
        case error(Error)
    }

    struct MockError: Error, Equatable { let message: String }

    private let behavior: Behavior
    private(set) var receivedRequests: [(pageToken: String?, name: String?)] = []

    init(behavior: Behavior) {
        self.behavior = behavior
    }

    func fetchCharacters(pageToken: String?, name: String?) async throws -> CharactersModel {
        receivedRequests.append((pageToken, name))
        switch behavior {
        case .error(let err):
            throw err
        case .pageProvider(let provider):
            guard let page = provider(pageToken) else {
                throw MockError(message: "No stub for token: \(pageToken ?? "nil")")
            }
            let results: [CharactersResponseResult] = page.items.map { ui in
                CharactersResponseResult(
                    id: ui.id,
                    name: ui.name,
                    status: Status(rawValue: ui.status) ?? .unknown,
                    species: Species(rawValue: ui.species) ?? .unknown,
                    gender: Gender(rawValue: ui.gender) ?? .unknown,
                    location: Location(name: ui.location, url: ""),
                    image: ui.image,
                    episode: ui.episode,
                    url: "",
                    created: "")
            }
            let info = Info(count: results.count, pages: 1, next: page.nextToken, prev: nil)
            return CharactersModel(info: info, results: results)
        }
    }
}

// MARK: - Fixtures
private extension UIModel {
    static func make(id: Int, name: String = "Rick", status: String = "Alive", species: String = "Human", gender: String = "Male", location: String = "Earth", episodes: [String] = ["S01E01"], image: String = "https://example.com/rick.png") -> UIModel {
        UIModel(id: id, name: name, image: image, episode: episodes, status: status, species: species, gender: gender, location: location)
    }
}

@MainActor
@Suite("CharacterViewModel tests")
struct CharacterViewModelTests {

    // MARK: - initialLoad success populates and clears flags
    @Test
    func initialLoad_success() async throws {
        let repo = MockCharacterRepository(behavior: .pageProvider({ token in
            if token == nil { return StubPage(nextToken: nil, items: [.make(id: 1), .make(id: 2)]) }
            return nil
        }))
        let vm = CharacterViewModel(repo)

        try await vm.initialLoad()

        #expect(vm.didInitialLoadFail == false)
        #expect(vm.uiModelResult.count == 2)
        #expect(vm.isSearching == false)

        #expect(repo.receivedRequests.count == 1)
        #expect(repo.receivedRequests[0].pageToken == nil)
    }

    // MARK: - initialLoad failure toggles didInitialLoadFail
    @Test
    func initialLoad_failure_setsFlag() async {
        let repo = MockCharacterRepository(behavior: .error(MockCharacterRepository.MockError(message: "boom")))
        let vm = CharacterViewModel(repo)

        try? await vm.initialLoad()
        #expect(vm.didInitialLoadFail == true)
        #expect(vm.uiModelResult.isEmpty)
    }

    // MARK: - Pagination accumulates and stops at end
    @Test
    func pagination_accumulates_until_no_more() async throws {
        let repo = MockCharacterRepository(behavior: .pageProvider({ token in
            if token == nil { return StubPage(nextToken: "2", items: [.make(id: 1)]) }
            if token == "2" { return StubPage(nextToken: nil, items: [.make(id: 2), .make(id: 3)]) }
            return nil
        }))
        let vm = CharacterViewModel(repo)

        // Load first page
        try await vm.initialLoad()
        #expect(vm.uiModelResult.count == 1)
        #expect(vm.uiModelResult.first?.id == 1)
        #expect(repo.receivedRequests.count == 1)
        #expect(repo.receivedRequests[0].pageToken == nil)

        // Load second page explicitly and await completion
        try await vm.loadNextPage()

        #expect(repo.receivedRequests.count == 2)
        #expect(repo.receivedRequests[1].pageToken == "2")

        #expect(vm.uiModelResult.count == 3)
        #expect(Set(vm.uiModelResult.map(\.id)) == Set([1,2,3]))

        // No more pages: further load should not change results
        let countBefore = vm.uiModelResult.count
        try await vm.loadNextPage()
        #expect(vm.uiModelResult.count == countBefore)
    }

    // MARK: - Search resets state and loads first page with query
    @Test
    func search_resets_and_loads_first_page() async throws {
        let repo = MockCharacterRepository(behavior: .pageProvider({ token in
            if token == nil { return StubPage(nextToken: nil, items: [.make(id: 10, name: "Morty")]) }
            return nil
        }))
        let vm = CharacterViewModel(repo)

        // Now perform search on vm and verify query is passed
        try await vm.search(by: " Morty  ")
        // Wait a bit for debounce and task execution
        try? await Task.sleep(nanoseconds: 400_000_000)

        #expect(vm.originalQuery == "Morty")
        #expect(vm.uiModelResult.count == 1)
        #expect(repo.receivedRequests.first?.name == "Morty")
    }

    // MARK: - Search debounce cancels previous task
    @Test
    func search_debounce_cancels_previous() async throws {
        let repo = MockCharacterRepository(behavior: .pageProvider({ token in
            if token == nil { return StubPage(nextToken: nil, items: [.make(id: 42, name: "Birdperson")]) }
            return nil
        }))
        let vm = CharacterViewModel(repo)

        try await vm.search(by: "Bir")
        try await Task.sleep(nanoseconds: 100_000_000) // 100ms < 300ms debounce
        try await vm.search(by: "Birdperson")

        try? await Task.sleep(nanoseconds: 400_000_000)

        #expect(vm.originalQuery == "Birdperson")
        #expect(vm.uiModelResult.map(\.name) == ["Birdperson"])
    }

    // MARK: - Pagination error after initial success doesn't mark initial failure
    @Test
    func pagination_error_does_not_flip_initial_failure() async throws {
        // Configure repo to succeed on first page and throw on second page
        let repo = MockCharacterRepository(behavior: .pageProvider({ token in
            if token == nil { return StubPage(nextToken: "2", items: [.make(id: 1)]) }
            if token == "2" { return nil } // triggers MockError for missing stub
            return nil
        }))
        let vm = CharacterViewModel(repo)

        // Initial load succeeds
        try await vm.initialLoad()
        #expect(vm.didInitialLoadFail == false)
        #expect(vm.uiModelResult.map(\.id) == [1])

        // Simulate that a search query exists; view model only flips didInitialLoadFail on first-time failure when originalQuery is empty
        vm.originalQuery = "Morty"

        // Next page fails; ensure it doesn't flip initial failure and items remain
        do {
            try await vm.loadNextPage()
            // If no error is thrown, this is unexpected for this test setup
            Issue.record("Expected loadNextPage to throw, but it succeeded")
        } catch {
            // We expect the mock error due to missing stub for token "2"
            // Validate state is preserved
            #expect(vm.didInitialLoadFail == false)
            #expect(vm.uiModelResult.map(\.id) == [1])
        }
    }

    // MARK: - Search pagination accumulates across pages
    @Test
    func search_pagination_accumulates_results() async throws {
        // Page provider returns two pages for a search; nil token -> page 1, token "n2" -> page 2
        let repo = MockCharacterRepository(behavior: .pageProvider({ token in
            if token == nil { return StubPage(nextToken: "n2", items: [.make(id: 101, name: "Morty"), .make(id: 102, name: "Morty")]) }
            if token == "n2" { return StubPage(nextToken: nil, items: [.make(id: 103, name: "Morty"), .make(id: 104, name: "Morty")]) }
            return nil
        }))
        let vm = CharacterViewModel(repo)

        // Perform a search; debounce-aware tests already sleep elsewhere, replicate here
        try await vm.search(by: " morty ")
        try? await Task.sleep(nanoseconds: 400_000_000)

        // First page loaded with query trimmed
        #expect(vm.originalQuery == "morty".capitalized || vm.originalQuery == "morty" || vm.originalQuery == "Morty")
        #expect(vm.uiModelResult.map(\.id) == [101, 102])
        #expect(vm.uiModelResult.count == 2)
        #expect(repo.receivedRequests.count == 1)
        #expect(repo.receivedRequests[0].pageToken == nil)
        #expect(repo.receivedRequests[0].name == vm.originalQuery)

        // Load next page and ensure items accumulate and query is preserved
        try await vm.loadNextPage()

        #expect(repo.receivedRequests.count == 2)
        #expect(repo.receivedRequests[1].pageToken == "n2")
        #expect(repo.receivedRequests[1].name == vm.originalQuery)
        #expect(Set(vm.uiModelResult.map(\.id)) == Set([101, 102, 103, 104]))
        #expect(vm.uiModelResult.count == 4)
    }

    // MARK: - Search pagination stops at end
    @Test
    func search_pagination_stops_when_no_more_pages() async throws {
        // Only one page for the search query
        let repo = MockCharacterRepository(behavior: .pageProvider({ token in
            if token == nil { return StubPage(nextToken: nil, items: [.make(id: 201, name: "Summer")]) }
            return nil
        }))
        let vm = CharacterViewModel(repo)

        try await vm.search(by: "Summer")
        try? await Task.sleep(nanoseconds: 400_000_000)

        #expect(vm.uiModelResult.map(\.id) == [201])
        #expect(repo.receivedRequests.count == 1)

        // Attempt to load more; no changes expected
        let countBefore = vm.uiModelResult.count
        try await vm.loadNextPage()
        #expect(vm.uiModelResult.count == countBefore)
        #expect(repo.receivedRequests.count == 1)
    }
}
