//
//  DeepRevenueChartsView.swift
//  MyChannel
//
//  Created by Keonta.
//

import SwiftUI
import Charts

struct RevenueDataPoint: Identifiable {
    let id = UUID()
    let date: Date
    let amount: Double
    let source: String
}

struct DeepRevenueChartsView: View {
    @State private var selectedRange = "Last 28 Days"
    let ranges = ["Last 7 Days", "Last 28 Days", "Last 90 Days", "Year to Date"]
    
    let data: [RevenueDataPoint] = []
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Picker("Date Range", selection: $selectedRange) {
                        ForEach(ranges, id: \.self) { range in
                            Text(range).tag(range)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding(.horizontal)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Estimated Revenue")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Text(data.isEmpty ? "—" : data.reduce(0) { $0 + $1.amount }.formatted(.currency(code: "USD")))
                            .font(.system(size: 36, weight: .bold))
                        Text("Revenue by source appears after payouts are recorded.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    
                    Group {
                        if data.isEmpty {
                            Text("No revenue in this range.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 160)
                        } else {
                            Chart(data) { point in
                                BarMark(
                                    x: .value("Date", point.date, unit: .day),
                                    y: .value("Revenue", point.amount)
                                )
                                .foregroundStyle(by: .value("Source", point.source))
                            }
                            .frame(height: 300)
                            .padding()
                        }
                    }
                    .padding()
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("Deep Revenue Intel")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(.systemGroupedBackground))
        }
    }
}

#Preview {
    DeepRevenueChartsView()
}
