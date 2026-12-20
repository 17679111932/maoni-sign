//
//  SourceListHeaderView.swift
//  Feather
//
//  Announcement (source `message`) shown as a card at the top of the app list,
//  with the app count / refresh time above it and the optional news carousel below.
//

import SwiftUI
import AltSourceKit
import NimbleViews

struct SourceListHeaderView: View {
	var message: String?
	var news: [ASRepository.News]?
	/// Total number of apps in the current source (already category-filtered).
	var appCount: Int? = nil
	/// Human readable refresh time, e.g. "12:48".
	var refreshTime: String? = nil

	var body: some View {
		VStack(spacing: 12) {
			// App count + refresh time, centered above the announcement card.
			if let appCount {
				HStack(spacing: 5) {
					Text("共 \(appCount) 个应用")
					if let refreshTime, !refreshTime.isEmpty {
						Text("· 刷新于 \(refreshTime)")
					}
				}
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.frame(maxWidth: .infinity, alignment: .center)
			}

			if let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
				VStack(alignment: .center, spacing: 8) {
					Label("公告", systemImage: "megaphone.fill")
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(Color.accentColor)

					Text(message)
						.font(.caption)
						.foregroundStyle(.primary)
						.textSelection(.enabled)
						.multilineTextAlignment(.center)
						.fixedSize(horizontal: false, vertical: true)
						.frame(maxWidth: .infinity, alignment: .center)
				}
				.padding(14)
				.frame(maxWidth: .infinity, alignment: .center)
				.background(
					RoundedRectangle(cornerRadius: 16, style: .continuous)
						.fill(Color(uiColor: .systemBackground))
				)
				.overlay(
					RoundedRectangle(cornerRadius: 16, style: .continuous)
						.strokeBorder(Color.gray.opacity(0.18), lineWidth: 0.5)
				)
				.shadow(color: .black.opacity(0.06), radius: 4, x: 0, y: 1)
				.padding(.horizontal, 12)
			}

			if let news, !news.isEmpty {
				SourceNewsView(news: news)
			}
		}
		.padding(.vertical, 8)
	}
}
