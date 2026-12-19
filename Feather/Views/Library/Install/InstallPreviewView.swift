//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss

	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false
	@State private var progressTask: Task<Void, Never>?
	@State private var _isUploading = false
	
	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel
	
	@State var isSharing: Bool
	
	init(app: AppInfoPresentable, isSharing: Bool = false) {
		self.app = app
		self.isSharing = isSharing
		let viewModel = InstallerStatusViewModel(isIdevice: false)
		self._viewModel = StateObject(wrappedValue: viewModel)
	}
	
	// MARK: Body
	var body: some View {
		let cornerRadius = {
			if #available(iOS 26.0, *) {
				28.0
			} else {
				10.5
			}
		}()
		
		ZStack {
			InstallProgressView(app: app, viewModel: viewModel)
			_status()
			_button()
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
		.background(Color(UIColor.secondarySystemBackground))
		.cornerRadius(cornerRadius)
		.padding()
		.onReceive(viewModel.$status) { newStatus in
			switch newStatus {
			case .completed, .broken(_):
				progressTask?.cancel()
				progressTask = nil
				#if !targetEnvironment(macCatalyst)
				BackgroundAudioManager.shared.stop()
				#endif
			default:
				break
			}
		}
		.onAppear(perform: _install)
		
		#if !targetEnvironment(macCatalyst)
		.onAppear {
			BackgroundAudioManager.shared.start()
		}
		#endif
		
		.onDisappear {
			progressTask?.cancel()
			progressTask = nil
			
			#if !targetEnvironment(macCatalyst)
			BackgroundAudioManager.shared.stop()
			#endif
		}
	}
	
	@ViewBuilder
	private func _status() -> some View {
		Label(
			_isUploading ? "正在上传到安装服务器…" : viewModel.statusLabel,
			systemImage: viewModel.statusImage
		)
		.padding()
		.labelStyle(.titleAndIcon)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
		.animation(.smooth, value: viewModel.statusImage)
	}
	
	@ViewBuilder
	private func _button() -> some View {
		ZStack {
			if viewModel.isCompleted {
				Button {
					UIApplication.openApp(with: app.identifier ?? "")
				} label: {
					NBButton("Open", systemImage: "", style: .text)
				}
				.padding()
				.compatTransition()
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
		.animation(.easeInOut(duration: 0.3), value: viewModel.isCompleted)
	}
	
	private func _install() {
		guard isSharing || app.identifier != Bundle.main.bundleIdentifier! else {
			UIAlertController.showAlertWithOk(
				title: .localized("Install"),
				message: .localized("You cannot update ‘%@‘ with itself, please use an alternative tool to update it.", arguments: Bundle.main.name)
			)
			return
		}

		// 在闭包外提取值，避免在 Task.detached 中跨 actor 边界访问 View 属性
		let sharing = isSharing
		let useShareSheet = _useShareSheet
		let bundleID = app.identifier ?? ""
		let appName = app.name ?? "App"
		let appVersion = app.version ?? "1.0"

		Task.detached {
			do {
				let handler = await ArchiveHandler(app: app, viewModel: viewModel)
				try await handler.move()

				let packageUrl = try await handler.archive()

				if sharing {
					// 归档/分享：保持原有导出行为
					let package = try await handler.moveToArchive(packageUrl, shouldOpen: !useShareSheet)
					if !useShareSheet {
						await MainActor.run { dismiss() }
					} else if let package {
						await MainActor.run {
							dismiss()
							UIActivityViewController.show(activityItems: [package])
						}
					}
				} else {
					// 服务端 OTA 分发：上传已签名 IPA → 拿 itms-services 链接 → 系统安装框
					await MainActor.run {
						_isUploading = true
						viewModel.status = .sendingPayload
					}

					let result = try await OTAUploader.shared.upload(
						ipaURL: packageUrl,
						bundleID: bundleID,
						appName: appName,
						version: appVersion
					)

					await MainActor.run {
						_isUploading = false
						viewModel.status = .ready
						OTAUploader.openInstallURL(result.installURL)
					}
				}
			} catch {
				await MainActor.run {
					_isUploading = false
					UIAlertController.showAlertWithOk(
						title: .localized("Install"),
						message: String(describing: error),
						action: {
							dismiss()
						}
					)
				}
			}
		}
	}
	
	private func startInstallProgressPolling(
		bundleID: String,
		viewModel: InstallerStatusViewModel
	) -> Task<Void, Never> {

		Task.detached(priority: .background) {
			var hasStarted = false

			while !Task.isCancelled {
				let rawProgress = await UIApplication.installProgress(for: bundleID) ?? 0.0

				if rawProgress > 0 {
					hasStarted = true
				}

				let progress = await hasStarted
					? _normalizeInstallProgress(rawProgress)
					: 0.0

				Logger.misc.info("Install progress for \(bundleID): \(progress)")

				await MainActor.run {
					viewModel.installProgress = progress
				}

				if hasStarted && rawProgress == 0 {
					await MainActor.run {
						viewModel.installProgress = 1.0
						viewModel.status = .completed(.success(()))
					}
					break
				}

				try? await Task.sleep(nanoseconds: 1_000_000) // 1 ms
			}
		}
	}

	private func _normalizeInstallProgress(_ rawProgress: Double) -> Double {
		min(1.0, max(0.0, (rawProgress - 0.6) / 0.3))
	}
}
