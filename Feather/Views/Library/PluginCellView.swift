//
//  PluginCellView.swift
//  Feather
//
//  Row for an imported tweak plugin (.deb / .dylib).
//

import SwiftUI

struct PluginCellView: View {
	let plugin: PluginFile
	let store: PluginStore

	var body: some View {
		HStack(spacing: 12) {
			Image(systemName: plugin.ext == "DEB" ? "shippingbox.fill" : "wrench.and.screwdriver.fill")
				.font(.system(size: 26))
				.foregroundStyle(Color.accentColor)
				.frame(width: 34)

			VStack(alignment: .leading, spacing: 3) {
				Text(plugin.name)
					.font(.subheadline.weight(.medium))
					.lineLimit(1)
				Text("\(plugin.ext) · \(plugin.sizeText)")
					.font(.caption2)
					.foregroundStyle(.secondary)
			}

			Spacer()
		}
		.padding(.vertical, 4)
		.swipeActions(edge: .trailing, allowsFullSwipe: true) {
			Button(role: .destructive) {
				store.delete(plugin)
			} label: {
				Label("删除", systemImage: "trash")
			}
		}
		.contextMenu {
			Button(role: .destructive) {
				store.delete(plugin)
			} label: {
				Label("删除", systemImage: "trash")
			}
		}
	}
}
