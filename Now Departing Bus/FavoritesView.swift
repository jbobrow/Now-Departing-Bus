//
//  FavoritesView.swift
//  Now Departing Bus
//
//  A simple list for now. Live times and widgets come with milestone 3.
//

import SwiftUI

struct FavoritesView: View {
    @ObservedObject private var favorites = FavoritesStore.shared
    @ObservedObject private var index = StopIndex.shared

    var body: some View {
        NavigationStack {
            Group {
                if favorites.favorites.isEmpty {
                    VStack {
                        Spacer()
                        MessageCard(
                            symbol: "heart",
                            title: "No favorites yet",
                            message: "Open a bus from Nearby and tap Add to Favorites."
                        )
                        .padding(.horizontal, 16)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(favorites.favorites) { favorite in
                            NavigationLink(value: favorite) {
                                HStack(spacing: 12) {
                                    RouteBadge(routeID: favorite.routeID, style: index.style(for: favorite.routeID))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(index.stop(favorite.stopCode)?.name ?? favorite.stopName)
                                            .font(.subheadline.weight(.semibold))
                                        if !favorite.headsign.isEmpty {
                                            Text("To \(favorite.headsign)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Color(white: 0.085))
                        }
                        .onDelete(perform: favorites.remove(atOffsets:))
                        .onMove(perform: favorites.move(fromOffsets:toOffset:))
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Favorites")
            .navigationDestination(for: FavoriteBus.self) { favorite in
                CountdownView(target: CountdownTarget(favorite: favorite))
            }
        }
    }
}
