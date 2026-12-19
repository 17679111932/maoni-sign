//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import Combine
import NimbleViews
import IDeviceSwift
import OSLog

extension Notification.Name {
	static let featherSigningDidFinish = Notification.Name("Feather.signingDidFinish")
}

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss

	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false
	@State private var progressTask: Task<Void, Never>?
	@State private var _isUploading = false

	// 服务端 OTA 分阶段进度与状态
	private enum SignPhase: Equatable {
		case packaging   // 正在签名/打包
		case uploading   // 正在上传到安装服务器
		case finished    // 签名完成，已唤起系统安装
	}
	@State private var _phase: SignPhase = .packaging
	@State private var _signProgress: Double = 0
	@State private var _installURL: URL?

	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel

	@State var isSharing: Bool

	init(app: AppInfoPresentable, isSharing: Bool = false) {
		self.app = app
		self.isSharing = isSharing
		let viewModel = InstallerStatusViewModel(isIdevice: false)
		self._viewModel = StateObject(wrappedValue: viewModel)
	}

	private var _phaseText: String {
		switch _phase {
		case .packaging: return "正在签名并打包…"
		case .uploading: return "正在上传到安装服务器…"
		case .finished:  return "签名完成，正在唤起安装…"
		}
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

		// 半透明遮罩 + 屏幕居中的卡片，避免像底部 sheet 那样被 tab 条遮挡
		ZStack {
			Color.black.opacity(0.4)
				.ignoresSafeArea()
				.onTapGesture {
					// 点遮罩可后台继续（关闭弹窗但签名任务继续跑）
					if !isSharing, _phase != .finished { dismiss() }
				}

			ZStack {
				// 图标脉冲 + 环形进度，签名完成时淡出
				InstallProgressView(app: app, viewModel: viewModel)
					.opacity(_phase == .finished ? 0.3 : 1)

				// 完成对勾
				if _phase == .finished {
					Image(systemName: "checkmark.circle.fill")
						.font(.system(size: 52))
						.foregroundStyle(.green)
						.shadow(radius: 6)
						.transition(.scale.combined(with: .opacity))
				}

				// 底部：线性进度条 + 状态文字 + 百分比
				VStack(alignment: .leading, spacing: 10) {
					ProgressView(value: _signProgress)
						.progressViewStyle(.linear)
						.tint(_phase == .finished ? Color.green : Color.accentColor)
					_status()
				}
				.padding()
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

				_button()
			}
			.frame(width: min(UIScreen.main.bounds.width - 48, 340), height: 260)
			.background(Color(UIColor.secondarySystemBackground))
			.cornerRadius(cornerRadius)
			.shadow(radius: 20)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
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
		// 签名/上传阶段平滑推进进度条，等真实响应到达后置 1.0
		.onReceive(Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()) { _ in
			guard !isSharing else { return }
			if _phase == .packaging, _signProgress < 0.45 {
				_signProgress = min(0.45, _signProgress + 0.01)
			} else if _phase == .uploading, _signProgress < 0.92 {
				_signProgress = min(0.92, _signProgress + 0.015)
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
		.animation(.easeInOut(duration: 0.3), value: _phase)
	}
	
	@ViewBuilder
	private func _status() -> some View {
		let text = isSharing ? viewModel.statusLabel : _phaseText
		let image = isSharing
			? viewModel.statusImage
			: (_phase == .finished ? "checkmark.circle.fill" : "paperplane.fill")
		HStack(spacing: 8) {
			Label(text, systemImage: image)
				.font(.caption)
				.foregroundStyle(_phase == .finished ? Color.green : Color.primary)
			Spacer()
			Text("\(Int((_signProgress * 100).rounded()))%")
				.font(.caption.monospacedDigit())
				.foregroundStyle(.secondary)
		}
	}
	
	@ViewBuilder
	private func _button() -> some View {
		ZStack {
			if !isSharing, _phase == .finished, let installURL = _installURL {
				Button {
					OTAUploader.openInstallURL(installURL)
				} label: {
					NBButton("重新打开安装", systemImage: "arrow.up.right.square", style: .text)
				}
				.padding()
				.compatTransition()
			} else if isSharing, viewModel.isCompleted {
				Button {
					UIApplication.openApp(with: app.identifier ?? "")
				} label: {
					NBButton("Open", systemImage: "", style: .text)
				}
				.padding()
				.compatTransition()
			} else if !isSharing, _phase != .finished {
				// Let the user close the sheet while signing continues in background.
				Button {
					dismiss()
				} label: {
					Text("后台继续")
						.font(.caption)
						.foregroundStyle(.secondary)
						.padding(.horizontal, 10)
						.padding(.vertical, 5)
						.background(Color(uiColor: .tertiarySystemFill))
						.clipShape(Capsule())
				}
				.padding()
				.compatTransition()
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
		.animation(.easeInOut(duration: 0.3), value: _phase)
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
				await MainActor.run {
					if !sharing {
						self._phase = .packaging
						self._signProgress = 0.02
					}
				}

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
						self._phase = .uploading
						self._isUploading = true
						viewModel.status = .sendingPayload
					}

					let result = try await OTAUploader.shared.upload(
						ipaURL: packageUrl,
						bundleID: bundleID,
						appName: appName,
						version: appVersion
					)

					await MainActor.run {
						self._isUploading = false
						self._signProgress = 1.0
						self._phase = .finished
						self._installURL = result.installURL
						viewModel.status = .ready
						// Global 2-second "签名完成" toast (works even if the sheet was closed).
						NotificationCenter.default.post(name: .featherSigningDidFinish, object: result.installURL)
					}

					// 签名完成后短暂展示完成态，再唤起系统 OTA 安装弹窗
					try? await Task.sleep(nanoseconds: 600_000_000)
					await MainActor.run { OTAUploader.openInstallURL(result.installURL) }
					// sheet 不再自动关闭：用户可看完完成态自行关闭，或点"后台继续"提前关
				}
			} catch {
				await MainActor.run {
					self._isUploading = false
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
