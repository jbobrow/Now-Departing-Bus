//
//  RoutesView.swift
//  Now Departing Bus
//
//  A placeholder: the borough grid with search comes in milestone 4.
//

import SwiftUI

struct RoutesView: View {
    var body: some View {
        NavigationStack {
            VStack {
                Spacer()
                MessageCard(
                    symbol: "bus",
                    title: "Routes are coming",
                    message: "Every route by borough, with search by route, street or stop code."
                )
                .padding(.horizontal, 16)
                Spacer()
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Routes")
        }
    }
}
