//
//  DownloadingCellView.swift
//  Feather
//
//  Shows an in-progress download with live state + speed, tap to pause/resume,
//  and swipe-to-delete.
//

import SwiftUI
import Combine
import NimbleExtensions

struct DownloadingCellView: View {
	@ObservedObject var downloadManager = DownloadManager.shared
	let download: Download

	@State private var progress: Double = 0
	@State private var unpackageProgress: Double = 0
	@State private var bytesDownloaded: Int64 = 0
	@State private var totalBytes: Int64 = 0
	@State private var speed: Double = 0
	@State private var isPaused: Bool = false
	@State private var isAutoRetrying: Bool = false

	private var overall: Double {
		download.onlyArchiving ? unpackageProgress : (0.3 * unpackageProgress) + (0.7 * progress)
	}

	private var isActive: Bool { !isPaused && overall < 1 }

	private var statusText: String {
		if isAutoRetrying { return "网络重连中…" }
		if isPaused { return "已暂停" }
		if overall >= 1 { return "完成" }
		if download.onlyArchiving { return "处理中" }
		guard speed > 0 else { return "下载中 · 计算中…" }
		return "下载中 · \(Self.formatSpeed(speed))"
	}

	var body: some View {
		HStack(spacing: 14) {
			Image(systemName: isPaused ? "pause.circle.fill" : "arrow.down.circle.fill")
				.font(.system(size: 34))
				.foregroundStyle(isActive ? Color.green : Color.accentColor)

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
					.tint(isActive ? Color.green : Color.accentColor)

				HStack {
					Text(statusText)
						.font(.caption2.weight(.medium))
						.foregroundStyle(isActive ? Color.green : Color.secondary)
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
		.contentShape(Rectangle())
		.onTapGesture {
			if download.onlyArchiving { return }
			if isPaused {
				downloadManager.resumeDownload(download)
			} else {
				downloadManager.pauseDownload(download)
			}
		}
		.swipeActions(edge: .trailing, allowsFullSwipe: true) {
			Button(role: .destructive) {
				downloadManager.cancelDownload(download)
			} label: {
				Label("删除", systemImage: "trash")
			}
		}
		.contextMenu {
			Button {
				if isPaused { downloadManager.resumeDownload(download) }
				else { downloadManager.pauseDownload(download) }
			} label: {
				Label(isPaused ? "继续下载" : "暂停下载",
					  systemImage: isPaused ? "play.circle" : "pause.circle")
			}
			Button(role: .destructive) {
				downloadManager.cancelDownload(download)
			} label: {
				Label("删除", systemImage: "trash")
			}
		}
		.onReceive(download.$progress) { progress = $0 }
		.onReceive(download.$unpackageProgress) { unpackageProgress = $0 }
		.onReceive(download.$bytesDownloaded) { bytesDownloaded = $0 }
		.onReceive(download.$totalBytes) { totalBytes = $0 }
		.onReceive(download.$speedBytesPerSecond) { speed = $0 }
		.onReceive(download.$isPaused) { isPaused = $0 }
		.onReceive(download.$isAutoRetrying) { isAutoRetrying = $0 }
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
