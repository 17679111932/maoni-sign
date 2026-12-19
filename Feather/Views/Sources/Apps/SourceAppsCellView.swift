//
//  SourceAppsCellView.swift
//  Feather
//
//  Created by samara on 3.05.2025.
//

import SwiftUI
import AltSourceKit
import NimbleViews
import Combine
import NukeUI

// Card-style app cell (mirrors the look of third-party signing sources):
// icon + blue title + "version • source" + update time, an action pill on the
// trailing side, and a multi-line description below.
struct SourceAppsCellView: View {
	@AppStorage("Feather.storeCellAppearance") private var _storeCellAppearance: Int = 0

	let sourceURL: URL?
	let source: ASRepository
	let app: ASRepository.App

	private static let _dateFormatter: DateFormatter = {
		let f = DateFormatter()
		f.dateFormat = "yyyy-MM-dd HH:mm"
		return f
	}()

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack(alignment: .center, spacing: 12) {
				// App icon
				LazyImage(url: app.iconURL) { state in
					if let image = state.image {
						image.appIconStyle(size: 52, isCircle: false)
					} else {
						Image("App_Unknown").appIconStyle(size: 52, isCircle: false)
					}
				}

				VStack(alignment: .leading, spacing: 3) {
					Text(app.currentName)
						.font(.headline)
						.foregroundStyle(Color.accentColor)
						.lineLimit(1)

					Text(Self.appMeta(app: app, source: source))
						.font(.caption)
						.foregroundStyle(.primary)
						.lineLimit(1)

					if let date = app.currentDate?.date {
						Text(Self._dateFormatter.string(from: date))
							.font(.caption2)
							.foregroundStyle(.secondary)
							.lineLimit(1)
					}
				}

				Spacer(minLength: 4)

				DownloadButtonView(sourceURL: sourceURL, source: source, app: app, cardStyle: true)
			}

			// Multi-line description (source notes etc.)
			if _storeCellAppearance == 0, let desc = app.localizedDescription, !desc.isEmpty {
				Text(desc)
					.font(.caption)
					.foregroundStyle(.secondary)
					.lineLimit(3)
					.frame(maxWidth: .infinity, alignment: .leading)
			}
		}
		.padding(12)
		.background(
			RoundedRectangle(cornerRadius: 14, style: .continuous)
				.fill(Color(uiColor: .secondarySystemBackground))
		)
		.padding(.horizontal, 12)
		.padding(.vertical, 5)
	}

	static func appMeta(app: ASRepository.App, source: ASRepository) -> String {
		let version = app.currentVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		let sourceName = (source.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		let components = [version, sourceName].filter { !$0.isEmpty }
		return components.isEmpty ? (app.currentName) : components.joined(separator: " • ")
	}

	static func appDescription(app: ASRepository.App) -> String {
		let optionalComponents: [String?] = [
			app.currentVersion,
			app.currentDescription ?? .localized("An awesome application")
		]

		let components: [String] = optionalComponents.compactMap { value in
			guard
				let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
				!trimmed.isEmpty
			else {
				return nil
			}

			return trimmed
		}

		return components.joined(separator: " • ")
	}
}
