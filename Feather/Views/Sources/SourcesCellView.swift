//
//  SourcesCellView.swift
//  Feather
//
//  Created by samara on 1.05.2025.
//

import SwiftUI
import NimbleViews
import NukeUI

// MARK: - View
struct SourcesCellView: View {
	@Environment(\.horizontalSizeClass) private var horizontalSizeClass
	
	var source: AltSource
	/// Fetched repository icon (honours `sourceicon`); falls back to the stored icon.
	var fetchedIconURL: URL? = nil
	
	// MARK: Body
	var body: some View {
		let isRegular = horizontalSizeClass != .compact
		let subtitle: String = {
			if let id = source.identifier, !id.isEmpty {
				return id
			}
			return source.sourceURL?.absoluteString ?? ""
		}()
		
		FRIconCellView(
			title: source.name ?? .localized("Unknown"),
			subtitle: subtitle,
			iconUrl: fetchedIconURL ?? source.iconURL
		)
		.padding(isRegular ? 12 : 0)
		.background(
			isRegular
				? RoundedRectangle(cornerRadius: 18, style: .continuous)
				.fill(Color(.quaternarySystemFill))
				: nil
		)
		.swipeActions {
			_actions(for: source)
			_contextActions(for: source)
		}
		.contextMenu {
			_contextActions(for: source)
			Divider()
			_actions(for: source)
		}
	}
}

// MARK: - Extension: View
extension SourcesCellView {
	@ViewBuilder
	private func _actions(for source: AltSource) -> some View {
		Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
			Storage.shared.deleteSource(for: source)
		}
	}
	
	@ViewBuilder
	private func _contextActions(for source: AltSource) -> some View {
		Button(.localized("Copy"), systemImage: "doc.on.clipboard") {
			// 复制链接不带 udid 等查询参数，只保留干净的源地址
			UIPasteboard.general.string = Self._cleanSourceURL(source.sourceURL)
			NotificationCenter.default.post(name: .featherToast, object: "已复制软件源链接")
		}
	}

	/// 去掉 URL 上的 query/fragment（例如 ?udid=xxx），保留干净的软件源地址。
	private static func _cleanSourceURL(_ url: URL?) -> String? {
		guard let url else { return nil }
		guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
			return url.absoluteString
		}
		components.query = nil
		components.fragment = nil
		return components.url?.absoluteString ?? url.absoluteString
	}
}
