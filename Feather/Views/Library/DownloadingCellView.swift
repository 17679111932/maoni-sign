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
	@ObservedObject var download: Download
	@State private var progress: Double = 0
	@State private var unpackageProgress: Double = 0
	@State private var bytesDownloaded: Int64 = 0
	@State private var totalBytes: Int64 = 0
	@State private var speedText: String = "—"
	@State private var lastBytes: Int64 = 0
	@State private var lastSample: Date = Date()

	private var overall: Double {
		download.onlyArchiving ? unpackageProgress : (0.3 * unpackageProgress) + (0.7 * progress)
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
		.onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
			let now = Date()
			let deltaBytes = bytesDownloaded - lastBytes
			let deltaSec = now.timeIntervalSince(lastSample)
			if deltaSec > 0 {
				let bps = Double(deltaBytes) / deltaSec
				if bps > 0 {
					speedText = Self.formatSpeed(bps)
				} else if overall >= 1 {
					speedText = "完成"
				}
			}
			lastBytes = bytesDownloaded
			lastSample = now
		}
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
