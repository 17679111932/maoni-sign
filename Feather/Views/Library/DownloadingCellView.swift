//
//  DownloadingCellView.swift
//  Feather
//
//  Shows an in-progress IPA download with live percentage and transfer speed.
//

import SwiftUI
import Combine
import NimbleExtensions

struct DownloadingCellView: View {
	let download: Download
	@State private var progress: Double = 0
	@State private var unpackageProgress: Double = 0
	@State private var bytesDownloaded: Int64 = 0
	@State private var totalBytes: Int64 = 0
	@State private var speed: Double = 0

	private var overall: Double {
		download.onlyArchiving ? unpackageProgress : (0.3 * unpackageProgress) + (0.7 * progress)
	}

	private var speedText: String {
		if overall >= 1 { return "完成" }
		guard speed > 0 else { return "计算中…" }
		return Self.formatSpeed(speed)
	}

	var body: some View {
		HStack(spacing: 14) {
			Image(systemName: "arrow.down.circle.fill")
				.font(.system(size: 34))
				.foregroundStyle(Color.accentColor)

			VStack(alignment: .leading, spacing: 5) {
				HStack {
					Text(download.fileName)
						.font(.subheadline.weight(.medium))
						.lineLimit(1)
					Spacer()
					Text("\(Int((overall * 100).rounded()))%")
						.font(.caption.monospacedDigit())
						.foregroundStyle(.secondary)
				}

				ProgressView(value: overall)
					.progressViewStyle(.linear)

				HStack {
					Text(speedText)
						.font(.caption2)
						.foregroundStyle(.secondary)
					Spacer()
					if totalBytes > 0 {
						Text("\(bytesDownloaded.formattedByteCount) / \(totalBytes.formattedByteCount)")
							.font(.caption2)
							.foregroundStyle(.secondary)
					}
				}
			}
		}
		.padding(.vertical, 6)
		.onReceive(download.$progress) { progress = $0 }
		.onReceive(download.$unpackageProgress) { unpackageProgress = $0 }
		.onReceive(download.$bytesDownloaded) { bytesDownloaded = $0 }
		.onReceive(download.$totalBytes) { totalBytes = $0 }
		.onReceive(download.$speedBytesPerSecond) { speed = $0 }
	}

	private static func formatSpeed(_ bytesPerSecond: Double) -> String {
		if bytesPerSecond >= 1_048_576 {
			return String(format: "%.1f MB/s", bytesPerSecond / 1_048_576)
		} else if bytesPerSecond >= 1024 {
			return String(format: "%.0f KB/s", bytesPerSecond / 1024)
		} else {
			return String(format: "%.0f B/s", bytesPerSecond)
		}
	}
}
