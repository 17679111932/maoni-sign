//
//  CacheDetailView.swift
//  Feather
//
//  清理缓存详情页：按目录展示缓存占用，并支持一键清理。
//

import SwiftUI
import NimbleViews
import Nuke

// MARK: - View
struct CacheDetailView: View {
	private struct CacheEntry: Identifiable {
		let id: String
		let name: String
		let urls: [URL]
		let size: Int64
	}

	@State private var _entries: [CacheEntry] = []

	private var _totalSize: Int64 {
		_entries.reduce(Int64(0)) { $0 + $1.size }
	}

	// MARK: Body
	var body: some View {
		NBList("缓存详情") {
			Section {
				ForEach(_entries) { entry in
					Button {
						_confirmClear(entry)
					} label: {
						HStack(spacing: 12) {
							Label(entry.name, systemImage: "folder")
							Spacer(minLength: 12)
							Text(Self._formatSize(entry.size))
								.foregroundStyle(.secondary)
						}
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.foregroundStyle(.primary)
				}
			} header: {
				Text("缓存目录（总大小：\(Self._formatSize(_totalSize))）")
			}

			Section {
				Button {
					_confirmClearAll()
				} label: {
					Text("清理全部缓存")
						.frame(maxWidth: .infinity)
				}
				.foregroundStyle(.red)
			}
		}
		.onAppear(perform: _refresh)
	}
}

// MARK: - Extension: View
extension CacheDetailView {
	private func _refresh() {
		_entries = Self._buildEntries()
	}

	/// 供「我的」页缓存入口显示总大小
	static func _totalCacheSizeText() -> String {
		let total = _buildEntries().reduce(Int64(0)) { $0 + $1.size }
		return _formatSize(total)
	}

	private static func _buildEntries() -> [CacheEntry] {
		let fileManager = FileManager.default
		let temporary = fileManager.temporaryDirectory
		let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first ?? temporary
		let tempContents = (try? fileManager.contentsOfDirectory(
			at: temporary,
			includingPropertiesForKeys: nil
		)) ?? []

		func tempItems(withPrefix prefix: String) -> [URL] {
			tempContents.filter { $0.lastPathComponent.hasPrefix(prefix) }
		}

		let countedPrefixes = ["FeatherDownloads", "FeatherImport_", "FeatherTweak_"]
		let looseTempItems = tempContents.filter { url in
			!countedPrefixes.contains { url.lastPathComponent.hasPrefix($0) }
		}
		let trashURL = URL.documentsDirectory.appendingPathComponent("Trash", isDirectory: true)
		let iconCacheURL = caches.appendingPathComponent("thewonderofyou.Feather.datacache", isDirectory: true)

		return [
			CacheEntry(id: "trash", name: "回收站", urls: [trashURL], size: _size(of: [trashURL])),
			CacheEntry(id: "downloads", name: "下载项", urls: tempItems(withPrefix: "FeatherDownloads"),
			           size: _size(of: tempItems(withPrefix: "FeatherDownloads"))),
			CacheEntry(id: "imports", name: "导入的文件", urls: tempItems(withPrefix: "FeatherImport_"),
			           size: _size(of: tempItems(withPrefix: "FeatherImport_"))),
			CacheEntry(id: "unzip", name: "解压临时文件", urls: tempItems(withPrefix: "FeatherTweak_"),
			           size: _size(of: tempItems(withPrefix: "FeatherTweak_"))),
			CacheEntry(id: "icons", name: "图标缓存", urls: [iconCacheURL], size: _size(of: [iconCacheURL])),
			CacheEntry(id: "system", name: "系统缓存", urls: [], size: Int64(URLCache.shared.currentDiskUsage)),
			CacheEntry(id: "temp", name: "临时文件", urls: looseTempItems, size: _size(of: looseTempItems))
		]
	}

	private func _confirmClear(_ entry: CacheEntry) {
		let action = UIAlertAction(title: "清理", style: .destructive) { _ in
			_clear(entry)
		}
		UIAlertController.showAlertWithCancel(
			title: "清理\(entry.name)",
			message: "确定要清理「\(entry.name)」吗？\n大小：\(Self._formatSize(entry.size))",
			actions: [action]
		)
	}

	private func _clear(_ entry: CacheEntry) {
		let fileManager = FileManager.default
		for url in entry.urls {
			try? fileManager.removeItem(at: url)
		}

		if entry.id == "system" || entry.id == "icons" {
			ResetView.clearNetworkCache()
			FRIconCache.shared.invalidateAll()
			if let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first {
				try? fileManager.removeItem(
					at: caches.appendingPathComponent("thewonderofyou.Feather.datacache", isDirectory: true)
				)
			}
		}

		_refresh()
	}

	private func _confirmClearAll() {
		let action = UIAlertAction(title: "清理", style: .destructive) { _ in
			_clearAll()
		}
		UIAlertController.showAlertWithCancel(
			title: "清理全部缓存",
			message: "将清理下载项、导入临时文件、解压临时文件、图标与系统缓存，此操作不可撤销。",
			actions: [action]
		)
	}

	private func _clearAll() {
		let fileManager = FileManager.default
		let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first

		ResetView.clearWorkCache()
		ResetView.clearNetworkCache()
		FRIconCache.shared.invalidateAll()

		if let caches {
			try? fileManager.removeItem(
				at: caches.appendingPathComponent("thewonderofyou.Feather.datacache", isDirectory: true)
			)
		}
		try? fileManager.removeItem(
			at: URL.documentsDirectory.appendingPathComponent("Trash", isDirectory: true)
		)

		_refresh()
	}
}

// MARK: - Extension: Helpers
extension CacheDetailView {
	private static func _size(of urls: [URL]) -> Int64 {
		let fileManager = FileManager.default
		return urls.reduce(Int64(0)) { total, url in
			guard fileManager.fileExists(atPath: url.path) else { return total }

			var isDirectory: ObjCBool = false
			fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
			guard isDirectory.boolValue else {
				let fileSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
				return total + Int64(fileSize ?? 0)
			}

			guard let subpaths = try? fileManager.subpathsOfDirectory(atPath: url.path) else { return total }
			return total + subpaths.reduce(Int64(0)) { subTotal, path in
				let fileURL = url.appendingPathComponent(path)
				var isSubDirectory: ObjCBool = false
				guard fileManager.fileExists(atPath: fileURL.path, isDirectory: &isSubDirectory),
				      !isSubDirectory.boolValue
				else { return subTotal }
				let fileSize = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
				return subTotal + Int64(fileSize ?? 0)
			}
		}
	}

	private static func _formatSize(_ bytes: Int64) -> String {
		guard bytes > 0 else { return "0.00Bytes" }
		let value = Double(bytes)
		if value < 1024 { return String(format: "%.2fBytes", value) }
		if value < 1024 * 1024 { return String(format: "%.2fKB", value / 1024) }
		if value < 1024 * 1024 * 1024 { return String(format: "%.2fMB", value / (1024 * 1024)) }
		return String(format: "%.2fGB", value / (1024 * 1024 * 1024))
	}
}
