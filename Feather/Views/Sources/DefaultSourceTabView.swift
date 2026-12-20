//
//  DefaultSourceTabView.swift
//  Feather
//
//  资源 tab 默认直接进入已配置软件源的应用列表，而不是软件源列表。
//

import SwiftUI
import CoreData
import NimbleViews

struct DefaultSourceTabView: View {
	@StateObject private var _viewModel = SourcesViewModel.shared
	@State private var _isAddingPresenting = false
	@State private var _isSourceListPresenting = false

	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>

	var body: some View {
		NBNavigationView("软件源", displayMode: .inline) {
			Group {
				if let source = _sources.first {
					SourceAppsView(object: [source], viewModel: _viewModel)
				} else if #available(iOS 17, *) {
					ContentUnavailableView {
						Label("软件源", systemImage: "globe.desk.fill")
					} description: {
						Text("添加一个软件源后即可浏览应用")
					} actions: {
						Button {
							_isAddingPresenting = true
						} label: {
							NBButton("添加软件源", style: .text)
						}
					}
				} else {
					VStack(spacing: 12) {
						Image(systemName: "globe.desk.fill").font(.largeTitle)
						Text("添加一个软件源后即可浏览应用")
						Button("添加软件源") { _isAddingPresenting = true }
					}
				}
			}
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					Button {
						_isSourceListPresenting = true
					} label: {
						Image(systemName: "chevron.left")
					}
					.accessibilityLabel("软件源列表")
				}
				ToolbarItem(placement: .topBarTrailing) {
					Button {
						_isAddingPresenting = true
					} label: {
						Image(systemName: "plus")
					}
				}
			}
			.sheet(isPresented: $_isAddingPresenting) {
				SourcesAddView()
			}
			.fullScreenCover(isPresented: $_isSourceListPresenting) {
				SourcesView(showsCloseButton: true)
			}
		}
		.task(id: Array(_sources)) {
			await _viewModel.fetchSources(_sources)
		}
		.onReceive(NotificationCenter.default.publisher(for: .featherRefreshSources)) { _ in
			Task { await _viewModel.fetchSources(_sources, refresh: true) }
		}
	}
}
