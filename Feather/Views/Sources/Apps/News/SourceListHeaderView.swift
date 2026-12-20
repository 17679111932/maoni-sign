//
//  SourceListHeaderView.swift
//  Feather
//
//  Announcement (source `message`) shown as a card at the top of the app list,
//  followed by the optional news carousel.
//

import SwiftUI
import AltSourceKit
import NimbleViews

struct SourceListHeaderView: View {
	var message: String?
	var news: [ASRepository.News]?

	var body: some View {
		VStack(spacing: 12) {
			if let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
				VStack(alignment: .leading, spacing: 8) {
					Label("公告", systemImage: "megaphone.fill")
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(Color.accentColor)

					Text(message)
						.font(.caption)
						.foregroundStyle(.primary)
						.textSelection(.enabled)
						.fixedSize(horizontal: false, vertical: true)
						.frame(maxWidth: .infinity, alignment: .leading)
				}
				.padding(14)
				.frame(maxWidth: .infinity, alignment: .leading)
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
