//
//  FileManagerView.swift
//  猫腻签
//
//  App 文件管理：浏览 Documents 目录、新建文件夹、导入文件、解压 zip/ipa/tipa、重命名与删除。
//  签名时添加插件也会优先定位到这里（Documents/Plugins）。
//

import SwiftUI
import NimbleViews
import UniformTypeIdentifiers
import Zip

struct FileManagerView: View {
	/// 当前浏览目录，默认是 App 的 Documents
	let directory: URL

	@State private var _entries: [FileEntry] = []
	@State private var _isImporting = false
	@State private var _showNewFolder = false
	@State private var _newFolderName = ""
	@State private var _renameTarget: FileEntry?
	@State private var _renameText = ""
	@State private var _unzipTarget: FileEntry?
	@State private var _unzipPassword = ""
	// 结果/错误提示（中文按钮，避免系统英文 OK）
	@State private var _alertMessage: String?
	// 删除确认目标
	@State private var _deleteTarget: FileEntry?

	struct FileEntry: Identifiable, Hashable {
		let url: URL
		var id: String { url.absoluteString }
		var name: String { url.lastPathComponent }
		var isDirectory: Bool {
			var isDir: ObjCBool = false
			FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
			return isDir.boolValue
		}
		var sizeText: String {
			guard !isDirectory else { return "" }
			let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
			return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
		}
		var isArchive: Bool {
			["zip", "ipa", "tipa"].contains(url.pathExtension.lowercased())
		}
	}

	var body: some View {
		NBList(directory.lastPathComponent == "Documents" ? "文件管理" : directory.lastPathComponent, type: .list) {
			Section {
				if _entries.isEmpty {
					HStack {
						Spacer()
						Text("此文件夹为空")
							.font(.footnote)
							.foregroundColor(.disabled())
						Spacer()
					}
					.padding(.vertical, 12)
				}
				ForEach(_entries) { entry in
					NavigationLink(destination: FileManagerView(directory: entry.url)) {
						_fileRow(entry)
					}
					.disabled(!entry.isDirectory)
					.contextMenu { _actions(for: entry) }
				}
			} header: {
				Text("\(directory.path)")
					.font(.caption)
					.textCase(.none)
			}
		}
		.toolbar {
			NBToolbarButton(systemImage: "folder.badge.plus", style: .icon, placement: .topBarTrailing) {
				_newFolderName = ""
				_showNewFolder = true
			}
			NBToolbarButton(systemImage: "square.and.arrow.down", style: .icon, placement: .topBarTrailing) {
				_isImporting = true
			}
		}
		.onAppear(perform: _refresh)
		.sheet(isPresented: $_isImporting) {
			FileImporterRepresentableView(
				allowedContentTypes: [.item],
				allowsMultipleSelection: true,
				directoryURL: directory
			) { urls in
				guard !urls.isEmpty else { return }
				for url in urls {
					guard url.startAccessingSecurityScopedResource() else { continue }
					defer { url.stopAccessingSecurityScopedResource() }
					let dest = directory.appendingPathComponent(url.lastPathComponent)
					try? FileManager.default.removeFileIfNeeded(at: dest)
					try? FileManager.default.copyItem(at: url, to: dest)
				}
				_refresh()
			}
			.ignoresSafeArea()
		}
		.alert("新建文件夹", isPresented: $_showNewFolder) {
			TextField("文件夹名称", text: $_newFolderName)
			Button("取消", role: .cancel) {}
			Button("创建") { _createFolder(_newFolderName) }
		}
		.alert("重命名", isPresented: Binding(get: { _renameTarget != nil }, set: { if !$0 { _renameTarget = nil } })) {
			TextField("新名称", text: $_renameText)
			Button("取消", role: .cancel) { _renameTarget = nil }
			Button("确定") {
				if let target = _renameTarget { _rename(target, to: _renameText) }
				_renameTarget = nil
			}
		}
		.alert("解压密码", isPresented: Binding(get: { _unzipTarget != nil }, set: { if !$0 { _unzipTarget = nil } })) {
			TextField("留空表示无密码", text: $_unzipPassword)
			Button("取消", role: .cancel) { _unzipTarget = nil }
			Button("解压") {
				if let target = _unzipTarget { _unzip(target, password: _unzipPassword) }
				_unzipTarget = nil
			}
		} message: {
			Text("压缩包「\(_unzipTarget?.name ?? "")」需要密码吗？留空则直接解压。")
		}
		.alert("删除确认", isPresented: Binding(get: { _deleteTarget != nil }, set: { if !$0 { _deleteTarget = nil } })) {
			Button("取消", role: .cancel) { _deleteTarget = nil }
			Button("删除", role: .destructive) {
				if let target = _deleteTarget { _delete(target) }
				_deleteTarget = nil
			}
		} message: {
			Text("确定要删除「\(_deleteTarget?.name ?? "")」吗？此操作不可撤销。")
		}
		.alert("提示", isPresented: Binding(get: { _alertMessage != nil }, set: { if !$0 { _alertMessage = nil } })) {
			Button("确定") { _alertMessage = nil }
		} message: {
			Text(_alertMessage ?? "")
		}
	}

	@ViewBuilder
	private func _fileRow(_ entry: FileEntry) -> some View {
		HStack(spacing: 12) {
			Image(systemName: entry.isDirectory ? "folder.fill" : (entry.isArchive ? "archivebox" : "doc"))
				.foregroundStyle(entry.isDirectory ? Color.accentColor : Color.gray)
				.frame(width: 24)
			VStack(alignment: .leading, spacing: 2) {
				Text(entry.name)
					.lineLimit(1)
				if !entry.isDirectory {
					Text(entry.sizeText)
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			}
			Spacer(minLength: 8)
			if entry.isArchive {
				Image(systemName: "arrow.down.circle")
					.foregroundStyle(.secondary)
					.font(.caption)
			}
		}
	}

	@ViewBuilder
	private func _actions(for entry: FileEntry) -> some View {
		if entry.isDirectory {
			NavigationLink(destination: FileManagerView(directory: entry.url)) {
				Label("打开", systemImage: "folder")
			}
		}
		if entry.isArchive {
			Button {
				_unzipPassword = ""
				_unzipTarget = entry
			} label: {
				Label("解压到当前目录", systemImage: "archivebox")
			}
		}
		Button {
			_renameText = entry.name
			_renameTarget = entry
		} label: {
			Label("重命名", systemImage: "pencil")
		}
		Button(role: .destructive) {
			_confirmDelete(entry)
		} label: {
			Label("删除", systemImage: "trash")
		}
	}
}

// MARK: - Actions
extension FileManagerView {
	private func _refresh() {
		let fm = FileManager.default
		let urls = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])) ?? []
		_entries = urls
			.map { FileEntry(url: $0) }
			.sorted { a, b in
				if a.isDirectory != b.isDirectory { return a.isDirectory }
				return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
			}
	}

	private func _createFolder(_ name: String) {
		let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		let dest = directory.appendingPathComponent(trimmed, isDirectory: true)
		guard !FileManager.default.fileExists(atPath: dest.path) else {
			_alertMessage = "创建失败：同名文件或文件夹已存在"
			return
		}
		do {
			try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
			_refresh()
		} catch {
			_alertMessage = "创建失败，请检查名称是否合法或存储空间是否充足"
		}
	}

	private func _rename(_ entry: FileEntry, to name: String) {
		let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty, trimmed != entry.name else { return }
		let dest = directory.appendingPathComponent(trimmed)
		guard !FileManager.default.fileExists(atPath: dest.path) else {
			_alertMessage = "重命名失败：同名文件或文件夹已存在"
			return
		}
		do {
			try FileManager.default.moveItem(at: entry.url, to: dest)
			_refresh()
		} catch {
			_alertMessage = "重命名失败，请检查名称是否合法"
		}
	}

	private func _confirmDelete(_ entry: FileEntry) {
		_deleteTarget = entry
	}

	private func _delete(_ entry: FileEntry) {
		do {
			try FileManager.default.removeItem(at: entry.url)
			_refresh()
		} catch {
			_alertMessage = "删除失败，请稍后重试"
		}
	}

	private func _unzip(_ entry: FileEntry, password: String) {
		let ext = entry.url.pathExtension.lowercased()
		if ext == "ipa" || ext == "tipa" {
			Zip.addCustomFileExtension(ext)
		}
		let baseName = (entry.name as NSString).deletingPathExtension
		let dest = directory.appendingPathComponent(baseName, isDirectory: true)
		if FileManager.default.fileExists(atPath: dest.path) {
			try? FileManager.default.removeItem(at: dest)
		}
		do {
			try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
			try Zip.unzipFile(entry.url, destination: dest, overwrite: true, password: password.isEmpty ? nil : password)
			_refresh()
			_alertMessage = "解压完成，已解压到「\(baseName)」文件夹"
		} catch {
			try? FileManager.default.removeItem(at: dest)
			_alertMessage = "解压失败，请确认压缩包完整或密码正确"
		}
	}
}
