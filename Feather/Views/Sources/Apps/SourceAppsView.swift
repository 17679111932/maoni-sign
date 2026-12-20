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
	// Category filter (from app.type) + source switcher
	@State private var _selectedType: String? = nil
	@State private var _selectedSource: AltSource? = nil

	/// All sources available for the title menu switcher.
	private var _allSources: [AltSource] {
		let fromVM = Array(viewModel.sources.keys)
		let base = fromVM.isEmpty ? object : fromVM
		return base.sorted { ($0.name ?? "") < ($1.name ?? "") }
	}

	private var _activeSource: AltSource? {
		_selectedSource ?? (object.count == 1 ? object[0] : nil)
	}

	private var _navigationTitle: String {
		if let source = _activeSource {
			return source.name ?? .localized("Unknown")
		}
		return .localized("%lld Sources", arguments: object.count)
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
			// 标题下拉改为软件源选择：多个源时可切换当前显示的源
			ForEach(_allSources) { source in
				Button {
					_selectedSource = source
				} label: {
					HStack {
						Text(source.name ?? .localized("Unknown"))
						Spacer()
						if _activeSource?.objectID == source.objectID {
							Image(systemName: "checkmark")
						}
					}
				}
			}
			// “全部仓库”选项，恢复合并视图
			if object.count > 1 {
				Divider()
				Button {
					_selectedSource = nil
				} label: {
					HStack {
						Text(.localized("All Repositories"))
						Spacer()
						if _selectedSource == nil {
							Image(systemName: "checkmark")
						}
					}
				}
			}
		}
		.toolbar {
			// 只保留分类筛选按钮；公告 message 已置于列表顶部卡片显示
			NBToolbarMenu(
				systemImage: "square.grid.2x2",
				style: .icon,
				placement: .topBarTrailing
			) {
				_categoryActions()
			}
		}
		.onChange(of: _selectedType) { _ in
			_load()
		}
		.onChange(of: _selectedSource?.objectID) { _ in
			_selectedType = nil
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
	
	private func _load() {
		isLoading = true
		
		Task {
			let sourcesToLoad: [AltSource] = {
				if let selected = _selectedSource { return [selected] }
				return object
			}()
			let loadedSources = sourcesToLoad.compactMap { source -> SourceRepositoryContext? in
				guard let baseRepo = viewModel.sources[source] else { return nil }
				// Apply category filter when one is selected.
				var repository = baseRepo
				if let category = _selectedType, let types = Self._types(for: category) {
					repository.apps = repository.apps.filter { app in
						guard let raw = app.type else { return false }
						return types.contains(raw)
					}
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
	/// Fixed categories matching the source's numeric `type` field.
	private static let _categories: [(title: String, key: String?)] = [
		("全部", nil),
		("默认", "0"),
		("应用", "1"),
		("游戏", "2"),
		("影音", "3"),
		("工具", "4"),
		("插件", "5")
	]

	/// Source `type` values belonging to a fixed category key.
	static func _types(for key: String) -> Set<String>? {
		switch key {
		case "0": return ["0"]
		case "1": return ["1"]
		case "2": return ["2"]
		case "3": return ["3"]
		case "4": return ["4"]
		case "5": return ["5"]
		default: return nil
		}
	}

	@ViewBuilder
	private func _categoryActions() -> some View {
		Section("分类") {
			ForEach(Self._categories, id: \.title) { category in
				Button {
					_selectedType = category.key
				} label: {
					HStack {
						Text(category.title)
						Spacer()
						if _selectedType == category.key {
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
