//
//  PluginStore.swift
//  Feather
//
//  Manages imported tweak plugin files (.deb / .dylib) shown in the “插件” tab.
//

import Foundation
import SwiftUI

struct PluginFile: Identifiable, Hashable {
	let url: URL
	var id: String { url.lastPathComponent }
	var name: String { url.lastPathComponent }
	var ext: String { url.pathExtension.uppercased() }

	var sizeText: String {
		let value = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
		return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
	}
}

final class PluginStore: ObservableObject {
	static let shared = PluginStore()

	@Published var plugins: [PluginFile] = []

	private var directory: URL {
		let url = URL.documentsDirectory.appendingPathComponent("Plugins", isDirectory: true)
		try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		return url
	}

	init() {
		reload()
	}

	static func isPlugin(_ url: URL) -> Bool {
		["deb", "dylib"].contains(url.pathExtension.lowercased())
	}

	func reload() {
		let files = (try? FileManager.default.contentsOfDirectory(
			at: directory,
			includingPropertiesForKeys: [.fileSizeKey],
			options: [.skipsHiddenFiles]
		)) ?? []
		plugins = files
			.filter { Self.isPlugin($0) }
			.map { PluginFile(url: $0) }
			.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}

	func add(_ urls: [URL]) {
		for url in urls where Self.isPlugin(url) {
			let destination = directory.appendingPathComponent(url.lastPathComponent)
			try? FileManager.default.removeFileIfNeeded(at: destination)
			try? FileManager.default.copyItem(at: url, to: destination)
		}
		reload()
	}

	func delete(_ plugin: PluginFile) {
		try? FileManager.default.removeItem(at: plugin.url)
		reload()
	}
}
