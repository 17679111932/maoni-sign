//
//  SourceAppsView.swift
//  Feather
//
//  Created by samara on 1.05.2025.
//

import SwiftUI
import AltSourceKit
import NimbleViews
import UIKit

// MARK: - Extension: View (Enil)
extension SourceAppsView {
	enum SortOption: String, CaseIterable {
		case `default` = "default"
		case name
		case date
		
		var displayName: String {
			switch self {
			case .default:  .localized("Default")
			case .name: 	.localized("Name")
			case .date: 	.localized("Date")
			}
		}
	}
}

// MARK: - View
struct SourceAppsView: View {
	@AppStorage("Feather.sortOptionRawValue") private var _sortOptionRawValue: String = SortOption.default.rawValue
	@AppStorage("Feather.sortAscending") private var _sortAscending: Bool = true
	
	@State private var _sortOption: SortOption = .default
	@State private var _selectedRoute: SourceAppRoute?
	
	@State var isLoading = true
	@State var hasLoadedOnce = false
	@State private var _searchText = ""
	// Category filter (from app.type) + source details sheet
	@State private var _selectedType: String? = nil
	@State private var _showDetails = false

	private var _navigationTitle: String {
		if object.count == 1 {
			object[0].name ?? .localized("Unknown")
		} else {
			.localized("%lld Sources", arguments: object.count)
		}
	}
	
	var object: [AltSource]
	@ObservedObject var viewModel: SourcesViewModel
	@State private var _sourceContexts: [SourceRepositoryContext]?
	
	// MARK: Body
	var body: some View {
		ZStack {
			if
				let _sourceContexts,
				!_sourceContexts.isEmpty
			{
				SourceAppsTableRepresentableView(
					sourceContexts: _sourceContexts,
					searchText: $_searchText,
					sortOption: $_sortOption,
					sortAscending: $_sortAscending,
					onSelect: {self._selectedRoute = $0}
				)
				.ignoresSafeArea()
			} else {
				ProgressView()
			}
		}
		.navigationTitle(_navigationTitle)
		.navigationBarTitleDisplayMode(.inline)
		.searchable(text: $_searchText, placement: .platform())
		.toolbarTitleMenu {
			if
				let _sourceContexts,
				_sourceContexts.count == 1
			{
				if let url = _sourceContexts[0].repository.website {
					Button(.localized("Visit Website"), systemImage: "globe") {
						UIApplication.open(url)
					}
				}
				
				if let url = _sourceContexts[0].repository.patreonURL {
					Button(.localized("Visit Patreon"), systemImage: "dollarsign.circle") {
						UIApplication.open(url)
					}
				}
			}
			
			Divider()
			
			Button(.localized("Copy"), systemImage: "doc.on.doc") {
				guard !object.isEmpty else {
					UIAlertController.showAlertWithOk(
						title: .localized("Error"),
						message: .localized("No sources to copy")
					)
					return
				}
				UIPasteboard.general.string = object.map {
					$0.sourceURL!.absoluteString
				}.joined(separator: "\n")
				UIAlertController.showAlertWithOk(
					title: .localized("Success"),
					message: .localized("Sources copied to clipboard")
				)
			}
		}
		.toolbar {
			// Details (source announcement) — top bar trailing
			NBToolbarButton(
				systemImage: "info.circle",
				style: .icon,
				placement: .topBarTrailing
			) {
				_showDetails = true
			}

			// Category filter — top bar trailing
			NBToolbarMenu(
				systemImage: "square.grid.2x2",
				style: .icon,
				placement: .topBarTrailing
			) {
				_categoryActions()
			}

			NBToolbarMenu(
				systemImage: "line.3.horizontal.decrease",
				style: .icon,
				placement: .topBarTrailing
			) {
				_sortActions()
			}
		}
		.sheet(isPresented: $_showDetails) {
			_sourceDetailsView()
		}
		.onChange(of: _selectedType) { _ in
			_load()
		}
		.onAppear {
			if !hasLoadedOnce, viewModel.isFinished {
				_load()
				hasLoadedOnce = true
			}
			_sortOption = SortOption(rawValue: _sortOptionRawValue) ?? .default
		}
		.onChange(of: viewModel.isFinished) { _ in
			_load()
		}
		.onChange(of: _sortOption) { newValue in
			_sortOptionRawValue = newValue.rawValue
		}
		.navigationDestinationIfAvailable(item: $_selectedRoute) { route in
			SourceAppsDetailView(
				sourceURL: route.sourceURL,
				source: route.source,
				app: route.app
			)
		}
	}
	
	/// Distinct category values (app.type) present in the loaded sources.
	private var _availableTypes: [String] {
		var seen = Set<String>()
		var result: [String] = []
		for ctx in _sourceContexts ?? [] {
			for app in ctx.repository.apps {
				if let t = app.type, !t.isEmpty, !seen.contains(t) {
					seen.insert(t)
					result.append(t)
				}
			}
		}
		return result.sorted { ($0 as NSString).integerValue < ($1 as NSString).integerValue }
	}

	private func _load() {
		isLoading = true
		
		Task {
			let loadedSources = object.compactMap { source -> SourceRepositoryContext? in
				guard let repository = viewModel.sources[source] else { return nil }
				// Apply category filter when one is selected.
				var repository = repository
				if let type = _selectedType {
					var apps = repository.apps
					apps = apps.filter { $0.type == type }
					repository.apps = apps
				}
				return SourceRepositoryContext(sourceURL: source.sourceURL, repository: repository)
			}
			_sourceContexts = loadedSources
			withAnimation(.easeIn(duration: 0.2)) {
				isLoading = false
			}
		}
	}
	
	struct SourceRepositoryContext: Equatable {
		let sourceURL: URL?
		let repository: ASRepository
		
		static func == (lhs: SourceRepositoryContext, rhs: SourceRepositoryContext) -> Bool {
			lhs.sourceURL == rhs.sourceURL &&
			lhs.repository.id == rhs.repository.id &&
			lhs.repository.name == rhs.repository.name &&
			lhs.repository.apps.map { "\($0.currentUniqueId)|\($0.currentVersion ?? "")" } ==
			rhs.repository.apps.map { "\($0.currentUniqueId)|\($0.currentVersion ?? "")" }
		}
	}
	
	struct SourceAppRoute: Identifiable, Hashable {
		let sourceURL: URL?
		let source: ASRepository
		let app: ASRepository.App
		let id: String = UUID().uuidString
	}
}

// MARK: - Extension: View (Sort)
extension SourceAppsView {
	@ViewBuilder
	private func _categoryActions() -> some View {
		Section("分类") {
			Button {
				_selectedType = nil
			} label: {
				HStack {
					Text("全部")
					Spacer()
					if _selectedType == nil {
						Image(systemName: "checkmark")
					}
				}
			}
			ForEach(_availableTypes, id: \.self) { type in
				Button {
					_selectedType = type
				} label: {
					HStack {
						Text("分类 \(type)")
						Spacer()
						if _selectedType == type {
							Image(systemName: "checkmark")
						}
					}
				}
			}
		}
	}

	@ViewBuilder
	private func _sourceDetailsView() -> some View {
		NBNavigationView("软件源详情") {
			ScrollView {
				VStack(alignment: .leading, spacing: 16) {
					if let name = _sourceContexts?.first?.repository.name {
						Text(name)
							.font(.title2.bold())
					}
					if let message = _sourceContexts?.first?.repository.sourceMessage, !message.isEmpty {
						Text(message)
							.font(.body)
							.textSelection(.enabled)
					} else {
						Text("暂无详情")
							.foregroundStyle(.secondary)
					}
					if let sourceURL = object.first?.sourceURL {
						Text(sourceURL.absoluteString)
							.font(.caption)
							.foregroundStyle(.secondary)
							.textSelection(.enabled)
					}
				}
				.padding()
				.frame(maxWidth: .infinity, alignment: .leading)
			}
		}
	}

	@ViewBuilder
	private func _sortActions() -> some View {
		Section(.localized("Filter by")) {
			ForEach(SortOption.allCases, id: \.displayName) { opt in
				_sortButton(for: opt)
			}
		}
	}
	
	private func _sortButton(for option: SortOption) -> some View {
		Button {
			if _sortOption == option {
				_sortAscending.toggle()
			} else {
				_sortOption = option
				_sortAscending = true
			}
		} label: {
			HStack {
				Text(option.displayName)
				Spacer()
				if _sortOption == option {
					Image(systemName: _sortAscending ? "chevron.up" : "chevron.down")
				}
			}
		}
	}
}

import SwiftUI

extension View {
	@ViewBuilder
	func navigationDestinationIfAvailable<Item: Identifiable & Hashable, Destination: View>(
		item: Binding<Item?>,
		@ViewBuilder destination: @escaping (Item) -> Destination
	) -> some View {
		if #available(iOS 17, *) {
			self.navigationDestination(item: item, destination: destination)
		} else {
			self
		}
	}
}
