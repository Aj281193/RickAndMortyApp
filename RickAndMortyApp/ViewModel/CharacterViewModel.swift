//
//  CharacterViewModel.swift
//  RickAndMortyApp
//
//  Created by Ashish Jaiswal on 30/10/26.
//

import SwiftUI
import Combine


final class CharacterViewModel: ObservableObject {
    @Published var uiModelResult: [UIModel] = []
    @Published var originalQuery: String = ""
    @Published var didInitialLoadFail = false
    @Published var isSearching = false
    
    var hasMorePages: Bool { hasMore }
    var isLoadingPagePublic: Bool { isLoadingPage }
    
    private var hasMore = true
    private var nextPageToken: String? = nil
    private var lastRequestedNextToken: String? = nil
    private var searchDebounceTask: Task<Void, Never>? = nil
    private var isLoadingPage = false
    
    private let repository: CharacterRepositoryProtocol

    init(_ repository: CharacterRepositoryProtocol) {
        self.repository = repository
    }

    @MainActor
    func search(by query: String) async throws {
        isSearching = false
        
        //cancel the running task
        searchDebounceTask?.cancel()
        //start the fresh task
        searchDebounceTask = Task {
            
            try? await Task.sleep(nanoseconds: 300_000_000)
            
            if Task.isCancelled {
                isSearching = false
                return
            }
            // Normalize query (trim whitespace)
            let currentQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            
            // If query hasn't changed, do nothing
            guard currentQuery != originalQuery else { return }
            
            // Update query and reset pagination state
            originalQuery = currentQuery
            isSearching = !originalQuery.isEmpty
            uiModelResult = []
            hasMore = true
            nextPageToken = nil
            lastRequestedNextToken = nil
            
            // Kick off a fresh load for the first page with the new query
            do {
                try await loadNextPage()
            } catch {
                hasMore = false
                isSearching = false
            }
        }
    }

    func initialLoad() async throws {
        didInitialLoadFail = false
        guard uiModelResult.isEmpty else {
            didInitialLoadFail = false
            return
        }
        //initialize the feild for first time call
        hasMore = true
        originalQuery = ""
        nextPageToken = nil
        lastRequestedNextToken = nil
        
        try await loadNextPage()
    }

    @MainActor
    func loadNextPage() async throws {
        // Gate on main actor to avoid races
        guard hasMore, !isLoadingPage else { return }

        // Capture current token and mark loading immediately
        let token = nextPageToken
        let tokenKey = token ?? "FIRST_PAGE"

        // Prevent requesting the same token repeatedly
        if lastRequestedNextToken == tokenKey {
            return
        }

        isLoadingPage = true
        lastRequestedNextToken = tokenKey

        print("loadNextPage start: token=\(String(describing: token)) isLoading=\(isLoadingPage)")

        // Perform the fetch off the main actor
        do {
            let page = try await repository.fetchCharacters(pageToken: token, name: originalQuery.isEmpty ? nil : originalQuery)
            let mapped = UIModel.map(from: page.results)

            // Update state back on main actor
            self.uiModelResult.append(contentsOf: mapped)
            self.nextPageToken = page.info.next
            self.hasMore = (self.nextPageToken != nil)
            self.isSearching = false
            self.isLoadingPage = false

            print("loadNextPage end: nextToken=\(String(describing: self.nextPageToken)) hasMore=\(self.hasMore)")
        } catch {
            self.hasMore = false
            self.isSearching = false
            self.isLoadingPage = false
            if self.originalQuery.isEmpty {
                self.didInitialLoadFail = true
            }
            print("loadNextPage error: \(error)")
            throw error
        }
    }
}

