//
//  CreatorCRMView.swift
//  MyChannel
//
//  Created by Keonta.
//

import SwiftUI

struct TopFan: Identifiable {
    let id = UUID()
    let name: String
    let avatarURL: String
    let badgeType: FanBadgeType
    let monthsSubscribed: Int
    let totalTips: Double
}

struct CreatorCRMView: View {
    @State private var searchText = ""
    
    let topFans: [TopFan] = []
    
    var filteredFans: [TopFan] {
        if searchText.isEmpty {
            return topFans
        } else {
            return topFans.filter { $0.name.lowercased().contains(searchText.lowercased()) }
        }
    }
    
    var body: some View {
        NavigationStack {
            List {
                if filteredFans.isEmpty {
                    Text("Fans who tip or subscribe for a long time will show up here.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                ForEach(filteredFans) { fan in
                    fanRow(fan)
                }
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Search fans...")
            .navigationTitle("Creator CRM")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func fanRow(_ fan: TopFan) -> some View {
        HStack(spacing: 16) {
            Circle()
                .fill(Color.gray.opacity(0.3))
                .frame(width: 50, height: 50)
                .overlay(
                    Text(String(fan.name.prefix(1)))
                        .font(.headline)
                        .foregroundColor(.white)
                )

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(fan.name)
                        .font(.headline)
                    FanBadgeView(type: fan.badgeType)
                }

                Text("\(fan.monthsSubscribed) months • $\(String(format: "%.0f", fan.totalTips)) tipped")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    CreatorCRMView()
}
