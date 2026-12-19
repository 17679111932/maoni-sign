//
//  DownloadButtonView.swift
//  Feather
//
//  Created by samsam on 7/25/25.
//

import SwiftUI
import Combine
import AltSourceKit
import NimbleViews

struct DownloadButtonView: View {
	let sourceURL: URL?
	let source: ASRepository?
	let app: ASRepository.App
	@ObservedObject private var downloadManager = DownloadManager.shared

	@State private var downloadProgress: Double = 0
	@State private var cancellable: AnyCancellable?

	var body: some View {
		ZStack {
			if let currentDownload = downloadManager.getDownload(by: app.currentUniqueId) {
				ZStack {
					Circle()
						.trim(from: 0, to: downloadProgress)
						.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
						.rotationEffect(.degrees(-90))
						.frame(width: 31, height: 31)
						.animation(.smooth, value: downloadProgress)

					Image(systemName: downloadProgress >= 0.75 ? "archivebox" : "square.fill")
						.foregroundStyle(.tint)
						.font(.footnote).bold()
				}
				.onTapGesture {
					if downloadProgress <= 0.75 {
						downloadManager.cancelDownload(currentDownload)
					}
				}
				.compatTransition()
			} else {
				Button {
					if app.isLocked {
						_showUnlockAlert()
					} else if let url = app.currentDownloadUrl {
						_ = downloadManager.startDownload(
							from: url,
							id: app.currentUniqueId,
							sourceProvenance: _sourceProvenance()
						)
					}
				} label: {
					Group {
						if app.isLocked {
							Text("解锁")
						} else {
							Text(.localized("Get"))
						}
					}
					.lineLimit(0)
					.font(.headline.bold())
					.foregroundStyle(Color.accentColor)
					.padding(.horizontal, 24)
					.padding(.vertical, 6)
					.background(Color(uiColor: .quaternarySystemFill))
					.clipShape(Capsule())
				}
				.buttonStyle(.borderless)
				.compatTransition()
			}
		}
		.onAppear(perform: setupObserver)
		.onDisappear { cancellable?.cancel() }
		.onChange(of: downloadManager.downloads.description) { _ in
			setupObserver()
		}
		.animation(.easeInOut(duration: 0.3), value: downloadManager.getDownload(by: app.currentUniqueId) != nil)
	}

	private func setupObserver() {
		cancellable?.cancel()
		guard let download = downloadManager.getDownload(by: app.currentUniqueId) else {
			downloadProgress = 0
			return
		}
		downloadProgress = download.overallProgress

		let publisher = Publishers.CombineLatest(
			download.$progress,
			download.$unpackageProgress
		)

		cancellable = publisher.sink { _, _ in
			downloadProgress = download.overallProgress
		}
	}
	
	private func _sourceProvenance() -> SourceAppProvenance? {
		guard let source else { return nil }
		return SourceAppProvenance(sourceURL: sourceURL, repository: source, app: app)
	}

	/// Locked apps (paid sources) have no downloadURL. Show an alert that lets the
	/// user open the source's purchase link (payURL), then refresh the repository
	/// after activating their code so the downloadURL becomes available.
	private func _showUnlockAlert() {
		var actions: [UIAlertAction] = []

		if let payURL = source?.payURL {
			actions.append(
				UIAlertAction(title: "购买解锁码", style: .default) { _ in
					UIApplication.open(payURL)
				}
			)
		}

		actions.append(
			UIAlertAction(title: "已解锁，刷新", style: .default) { _ in
				NotificationCenter.default.post(name: .featherRefreshSources, object: nil)
			}
		)

		UIAlertController.showAlertWithCancel(
			title: "需要解锁",
			message: "此应用需要解锁码。购买并激活后，点“已解锁，刷新”重新加载软件源即可下载。",
			actions: actions
		)
	}
}
