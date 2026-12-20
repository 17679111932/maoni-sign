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
	/// Card-style sources list uses a filled orange pill; detail page keeps the default.
	var cardStyle: Bool = false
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
						} else if cardStyle {
							Text("下载")
						} else {
							Text(.localized("Get"))
						}
					}
					.lineLimit(0)
					.font(.headline.bold())
					.foregroundStyle(cardStyle ? Color.white : Color.accentColor)
					.padding(.horizontal, cardStyle ? 22 : 24)
					.padding(.vertical, 6)
					.background(
						cardStyle
							? (app.isLocked ? Color.orange : Color.accentColor)
							: Color(uiColor: .quaternarySystemFill)
					)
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

	/// Locked apps (paid sources) have no downloadURL. Present an alert with a
	/// code field: the user can paste their purchased code for in-app activation
	/// (unlockURL?code=&udid=), open the purchase link (payURL), or just refresh.
	private func _showUnlockAlert() {
		let alert = UIAlertController(
			title: "需要解锁",
			message: "输入购买到的解锁码激活，或前往购买；激活成功后软件源会自动刷新。",
			preferredStyle: .alert
		)

		alert.addTextField { field in
			field.placeholder = "解锁码"
			field.autocapitalizationType = .allCharacters
			field.autocorrectionType = .no
			field.spellCheckingType = .no
			field.returnKeyType = .done
		}

		let unlockURL = source?.unlockURL
		let udid = SourceUnlocker.resolveUDID(sourceURL: sourceURL, message: source?.sourceMessage)

		// 应用内激活卡密
		alert.addAction(
			UIAlertAction(title: "激活解锁码", style: .default) { [weak alert] _ in
				let code = alert?.textFields?.first?.text?
					.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
				guard !code.isEmpty else {
					UIAlertController.showAlertWithOk(title: "解锁", message: "请先输入解锁码。")
					return
				}
				guard let unlockURL else {
					UIAlertController.showAlertWithOk(title: "解锁", message: "该源不支持应用内激活，请前往购买。")
					return
				}
				Task {
					do {
						let msg = try await SourceUnlocker.activate(code: code, unlockURL: unlockURL, udid: udid)
						await MainActor.run {
							if msg.contains("解锁成功") {
								UIAlertController.showAlertWithOk(
									title: "解锁成功",
									message: "正在重新加载软件源…",
									action: {
										NotificationCenter.default.post(name: .featherRefreshSources, object: nil)
									}
								)
							} else {
								UIAlertController.showAlertWithOk(
									title: "激活失败",
									message: msg.isEmpty ? "服务端未返回有效提示。" : msg
								)
							}
						}
					} catch {
						await MainActor.run {
							UIAlertController.showAlertWithOk(title: "激活失败", message: error.localizedDescription)
						}
					}
				}
			}
		)

		if let payURL = source?.payURL {
			alert.addAction(
				UIAlertAction(title: "购买解锁码", style: .default) { _ in
					UIApplication.open(payURL)
				}
			)
		}

		alert.addAction(
			UIAlertAction(title: "已解锁，刷新", style: .default) { _ in
				NotificationCenter.default.post(name: .featherRefreshSources, object: nil)
			}
		)

		alert.addAction(UIAlertAction(title: "取消", style: .cancel))

		UIApplication.topViewController()?.present(alert, animated: true)
	}
}
