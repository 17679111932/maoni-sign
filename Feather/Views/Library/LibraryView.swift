//
//  ContentView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import CoreData
import NimbleViews

// MARK: - View
struct LibraryView: View {
	// Which sections to show. `.all` keeps the original library behavior.
	enum Mode { case all, signed, imported }
	var mode: Mode = .all

	init(mode: Mode = .all) { self.mode = mode }

	@StateObject var downloadManager = DownloadManager.shared
	@StateObject var updateManager = UpdateManager.shared
	
	@State private var _selectedInfoAppPresenting: AnyApp?
	@State private var _selectedSigningAppPresenting: AnyApp?
	@State private var _selectedInstallAppPresenting: AnyApp?
	@State private var _isImportingPresenting = false
	@State private var _isDownloadingPresenting = false
	@State private var _alertDownloadString: String = "" // for _isDownloadingPresenting
	@State private var _updateCheckRotation = 0.0
	@State private var _isUpdateCheckCompleteVisible = false
	
	// MARK: Selection State
	@State private var _selectedAppUUIDs: Set<String> = []
	@State private var _editMode: EditMode = .inactive
	
	@State private var _searchText = ""
	@State private var _selectedScope: Scope = .all

	// Imported tab: 0 = unsigned (original imported apps), 1 = downloading
	@State private var _importedTab: Int = 0

	@Namespace private var _namespace
	
	// horror
	private func filteredAndSortedApps<T>(from apps: FetchedResults<T>) -> [T] where T: NSManagedObject {
		apps.filter {
			_searchText.isEmpty ||
				(($0.value(forKey: "name") as? String)?.localizedCaseInsensitiveContains(_searchText) ?? false)
		}
	}
	
	private var _filteredSignedApps: [Signed] {
		filteredAndSortedApps(from: _signedApps)
	}
	
	private var _filteredImportedApps: [Imported] {
		filteredAndSortedApps(from: _importedApps)
	}
	
	// MARK: Fetch
	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .snappy
	) private var _signedApps: FetchedResults<Signed>
	
	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)],
		animation: .snappy
	) private var _importedApps: FetchedResults<Imported>
	
	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>
	
	// MARK: Body
	var body: some View {
		NBNavigationView(
			mode == .signed ? "下载" : (mode == .imported ? "应用" : "应用"),
			displayMode: .inline
		) {
			NBListAdaptable {
				_listContent
			}
			.searchable(text: $_searchText, placement: .platform())
			.compatSearchScopes($_selectedScope) {
				ForEach(Scope.allCases, id: \.displayName) { scope in
					Text(scope.displayName).tag(scope)
				}
			}
			.scrollDismissesKeyboard(.interactively)
			.overlay {
				_emptyOverlay
			}
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					EditButton()
				}
				
				if _editMode.isEditing {
					NBToolbarButton(
						.localized("Delete"),
						systemImage: "trash",
						isDisabled: _selectedAppUUIDs.isEmpty
					) {
						_bulkDeleteSelectedApps()
					}
				} else {
					ToolbarItem(placement: .topBarTrailing) {
						Button {
							Task {
								await _checkForUpdates()
							}
						} label: {
							Image(systemName: _isUpdateCheckCompleteVisible ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
								.rotationEffect(.degrees(_updateCheckRotation))
								.animation(
									updateManager.isChecking
										? .linear(duration: 0.8).repeatForever(autoreverses: false)
										: .default,
									value: _updateCheckRotation
								)
						}
						.disabled(updateManager.isChecking)
						.accessibilityLabel(.localized("Check for Updates"))
					}
					
					NBToolbarMenu(
						systemImage: "plus",
						style: .icon,
						placement: .topBarTrailing
					) {
						_importActions()
					}
				}
			}
			.environment(\.editMode, $_editMode)
			.sheet(item: $_selectedInfoAppPresenting) { app in
				LibraryInfoView(app: app.base)
			}
			.fullScreenCover(item: $_selectedInstallAppPresenting) { app in
				InstallPreviewView(app: app.base, isSharing: app.archive)
			}
			.fullScreenCover(item: $_selectedSigningAppPresenting) { app in
				SigningView(app: app.base)
					.compatNavigationTransition(id: app.base.uuid ?? "", ns: _namespace)
			}
			#if targetEnvironment(macCatalyst)
			.fileImporter(
				isPresented: $_isImportingPresenting,
				allowedContentTypes: [.ipa, .tipa],
				allowsMultipleSelection: true
			) { result in
				guard let urls = try? result.get() else { return }
				for url in urls {
					let id = "FeatherManualDownload_\(UUID().uuidString)"
					let dl = downloadManager.startArchive(from: url, id: id)
					try? downloadManager.handlePachageFile(url: url, dl: dl)
				}
			}
			#else
			.sheet(isPresented: $_isImportingPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes:  [.ipa, .tipa],
					allowsMultipleSelection: true,
					onDocumentsPicked: { urls in
						guard !urls.isEmpty else { return }
						
						for url in urls {
							let id = "FeatherManualDownload_\(UUID().uuidString)"
							let dl = downloadManager.startArchive(from: url, id: id)
							try? downloadManager.handlePachageFile(url: url, dl: dl)
						}
					}
				)
				.ignoresSafeArea()
			}
			#endif
			.alert(.localized("Import from URL"), isPresented: $_isDownloadingPresenting) {
				TextField(.localized("URL"), text: $_alertDownloadString)
					.textInputAutocapitalization(.never)
				Button(.localized("Cancel"), role: .cancel) {
					_alertDownloadString = ""
				}
				Button(.localized("OK")) {
					if let url = URL(string: _alertDownloadString) {
						_ = downloadManager.startDownload(from: url, id: "FeatherManualDownload_\(UUID().uuidString)")
					}
				}
			}
			.onReceive(NotificationCenter.default.publisher(for: Notification.Name("Feather.installApp"))) { _ in
				if let latest = _signedApps.first {
					_selectedInstallAppPresenting = AnyApp(base: latest)
				}
			}
			.onChange(of: _editMode) { mode in
				if mode == .inactive {
					_selectedAppUUIDs.removeAll()
				}
			}
			.onChange(of: updateManager.isChecking) { isChecking in
				_handleUpdateCheckStateChange(isChecking)
			}
		}
	}
}

// MARK: - Extension: View
extension LibraryView {
	// List content extracted to keep the body expression simple enough for
	// the type-checker (avoids "unable to type-check in reasonable time").
	@ViewBuilder
	private var _listContent: some View {
		// 下载 tab: live list of in-progress downloads (moved from old 未签名/下载中 segmented).
		if mode == .signed {
			Section {
				if downloadManager.downloads.isEmpty {
					HStack {
						Spacer()
						Text("暂无下载中的 IPA")
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.padding(.vertical, 40)
						Spacer()
					}
				} else {
					ForEach(downloadManager.downloads) { download in
						DownloadingCellView(download: download)
					}
				}
			} header: {
				Text("下载中")
			}
		}

		// 应用 tab: segmented switch between 未签名 (imported) and 已签名 (signed).
		if mode == .imported {
			Section {
				Picker("", selection: $_importedTab) {
					Text("未签名").tag(0)
					Text("已签名").tag(1)
				}
				.pickerStyle(.segmented)
				.listRowInsets(EdgeInsets())
			}
		}

		// 未签名 tab: imported-but-unsigned apps.
		if
			mode == .imported, _importedTab == 0,
			!_filteredImportedApps.isEmpty,
			_selectedScope == .all || _selectedScope == .imported
		{
			NBSection(
				.localized("Imported"),
				secondary: _filteredImportedApps.count.description
			) {
				ForEach(_filteredImportedApps, id: \.uuid) { app in
					LibraryCellView(
						app: app,
						selectedInfoAppPresenting: $_selectedInfoAppPresenting,
						selectedSigningAppPresenting: $_selectedSigningAppPresenting,
						selectedInstallAppPresenting: $_selectedInstallAppPresenting,
						selectedAppUUIDs: $_selectedAppUUIDs
					)
					.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
				}
			}
		}

		// 已签名 tab: signed apps.
		if
			mode == .imported, _importedTab == 1,
			!_filteredSignedApps.isEmpty,
			_selectedScope == .all || _selectedScope == .signed
		{
			NBSection(
				.localized("Signed"),
				secondary: _filteredSignedApps.count.description
			) {
				ForEach(_filteredSignedApps, id: \.uuid) { app in
					LibraryCellView(
						app: app,
						selectedInfoAppPresenting: $_selectedInfoAppPresenting,
						selectedSigningAppPresenting: $_selectedSigningAppPresenting,
						selectedInstallAppPresenting: $_selectedInstallAppPresenting,
						selectedAppUUIDs: $_selectedAppUUIDs
					)
					.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
				}
			}
		}
	}

	@ViewBuilder
	private var _emptyOverlay: some View {
		// 下载 tab: no downloads message.
		if mode == .signed, downloadManager.downloads.isEmpty {
			if #available(iOS 17, *) {
				ContentUnavailableView {
					Label("暂无下载任务", systemImage: "arrow.down.circle")
				} description: {
					Text(" ")
				}
			}
		}
		// 未签名 tab: no imported apps.
		if mode == .imported, _importedTab == 0, _filteredImportedApps.isEmpty {
			if #available(iOS 17, *) {
				ContentUnavailableView {
					Label("无未签名的应用", systemImage: "questionmark.app.fill")
				} description: {
					Text("通过右上角 + 导入 IPA 文件")
				}
			}
		}
		// 已签名 tab: no signed apps.
		if mode == .imported, _importedTab == 1, _filteredSignedApps.isEmpty {
			if #available(iOS 17, *) {
				ContentUnavailableView {
					Label("无已签名的应用", systemImage: "questionmark.app.fill")
				} description: {
					Text(" ")
				}
			}
		}
	}

	@ViewBuilder
	private func _importActions() -> some View {
		Button(.localized("Import from Files"), systemImage: "folder") {
			_isImportingPresenting = true
		}
		Button(.localized("Import from URL"), systemImage: "globe") {
			_isDownloadingPresenting = true
		}
	}
}

// MARK: - Extension: Bulk Delete
extension LibraryView {
	private func _bulkDeleteSelectedApps() {
		let selectedApps = _getAllApps().filter { app in
			guard let uuid = app.uuid else { return false }
			return _selectedAppUUIDs.contains(uuid)
		}
		
		for app in selectedApps {
			Storage.shared.deleteApp(for: app)
		}
		
		_selectedAppUUIDs.removeAll()
		
		// _editMode = .inactive
	}
	
	private func _getAllApps() -> [AppInfoPresentable] {
		var allApps: [AppInfoPresentable] = []
		
		if mode != .imported, _selectedScope == .all || _selectedScope == .signed {
			allApps.append(contentsOf: _filteredSignedApps)
		}
		
		if mode != .signed, _selectedScope == .all || _selectedScope == .imported {
			allApps.append(contentsOf: _filteredImportedApps)
		}
		
		return allApps
	}
	
	private func _checkForUpdates() async {
		let localApps = _signedApps.map { $0 as AppInfoPresentable } + _importedApps.map { $0 as AppInfoPresentable }
		await updateManager.checkForUpdates(
			sources: Array(_sources),
			localApps: localApps
		)
	}
	
	private func _handleUpdateCheckStateChange(_ isChecking: Bool) {
		if isChecking {
			_isUpdateCheckCompleteVisible = false
			_updateCheckRotation = 0
			withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
				_updateCheckRotation = 360
			}
		} else {
			withAnimation(.none) {
				_updateCheckRotation = 0
			}
			
			_isUpdateCheckCompleteVisible = true
			Task { @MainActor in
				try? await Task.sleep(nanoseconds: 900_000_000)
				if !updateManager.isChecking {
					_isUpdateCheckCompleteVisible = false
				}
			}
		}
	}
}

// MARK: - Extension: View (Sort)
extension LibraryView {
	enum Scope: CaseIterable {
		case all
		case signed
		case imported
		
		var displayName: String {
			switch self {
			case .all: return .localized("All")
			case .signed: return .localized("Signed")
			case .imported: return .localized("Imported")
			}
		}
	}
}
