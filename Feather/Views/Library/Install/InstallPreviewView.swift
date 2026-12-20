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
	/// 通用轻提示：object 为要显示的文案（如「已复制」）。
	static let featherToast = Notification.Name("Feather.toast")
}

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss

	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false
	@State private var progressTask: Task<Void, Never>?
	@State private var autoDismissTask: Task<Void, Never>?
	@State private var _isUploading = false

	// 本机安装分阶段进度与状态
	private enum SignPhase: Equatable {
		case packaging   // 正在签名/打包
		case installing  // 正在通过 127.0.0.1 本机安装
		case finished    // 安装完成
	}
	@State private var _phase: SignPhase = .packaging
	@State private var _signProgress: Double = 0
	@State private var _installURL: URL?

	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel
	@StateObject var installer: ServerInstaller

	@State var isSharing: Bool

	init(app: AppInfoPresentable, isSharing: Bool = false) {
		self.app = app
		self.isSharing = isSharing
		let viewModel = InstallerStatusViewModel(isIdevice: false)
		self._viewModel = StateObject(wrappedValue: viewModel)
		self._installer = StateObject(wrappedValue: try! ServerInstaller(app: app, viewModel: viewModel))
	}

	private var _phaseText: String {
		switch _phase {
		case .packaging: return "正在签名并打包…"
		case .installing: return "正在本机安装…"
		case .finished:  return "App已载入完成，请返回桌面查看安装进度"
		}
	}

	// MARK: Body
	var body: some View {
		let cornerRadius: CGFloat = {
			if #available(iOS 26.0, *) {
				28.0
			} else {
				14.0
			}
		}()

		// 全屏半透明遮罩 + 屏幕居中的卡片，避免像底部 sheet 那样被 tab 条遮挡
		ZStack {
			Color.black.opacity(0.4)
				.ignoresSafeArea()
				.onTapGesture {
					// 点遮罩可后台继续（关闭弹窗但签名任务继续跑）
					if !isSharing { dismiss() }
				}

			VStack(spacing: 0) {
				// 右上角关闭按钮：任何阶段都能手动关闭，完成后不再卡住页面
				HStack {
					Spacer()
					Button {
						dismiss()
					} label: {
						Image(systemName: "xmark.circle.fill")
							.font(.title3)
							.foregroundStyle(.secondary)
					}
					.opacity(isSharing ? 0 : 1)
					.disabled(isSharing)
				}
				.padding(.horizontal, 14)
				.padding(.top, 10)

				// 中部：图标脉冲 + 环形进度，签名完成时淡出并显示对勾
				ZStack {
					InstallProgressView(app: app, viewModel: viewModel)
						.opacity(_phase == .finished ? 0.25 : 1)

					if _phase == .finished {
						Image(systemName: "checkmark.circle.fill")
							.font(.system(size: 52))
							.foregroundStyle(.green)
							.shadow(radius: 6)
							.transition(.scale.combined(with: .opacity))
					}
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)

				// 底部：进度条 → 状态行 → 操作按钮，纵向排列避免重叠
				VStack(alignment: .leading, spacing: 10) {
					ProgressView(value: _signProgress)
						.progressViewStyle(.linear)
						.tint(_phase == .finished ? Color.green : Color.accentColor)
					_status()
					_button()
						.frame(maxWidth: .infinity)
				}
				.padding()
			}
			.frame(width: min(UIScreen.main.bounds.width - 48, 340), height: 300)
			.background(Color(uiColor: .secondarySystemBackground))
			.cornerRadius(cornerRadius)
			.shadow(radius: 20)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
		.onReceive(viewModel.$status) { newStatus in
			switch newStatus {
			case .ready:
				guard !isSharing, let url = URL(string: installer.iTunesLinkExternal) else { break }
				// 本机服务已就绪，唤起系统 OTA 安装；plist 走自建 HTTPS 接口，IPA 走 127.0.0.1。
				OTAUploader.openInstallURL(url)
			case .installing:
				guard !isSharing else { break }
				// IPA 已完整流式传输给系统安装器，桌面出现下载进度。
				// 先把进度推满、展示完成文案，再由 onChange(.finished) 延迟关闭弹窗，
				// 让用户确实看到「App已载入完成，请返回桌面查看安装进度」。
				_signProgress = 1.0
				_phase = .finished
				NotificationCenter.default.post(
					name: .featherToast,
					object: "App已载入完成，请返回桌面查看安装进度"
				)
			case .completed:
				progressTask?.cancel()
				progressTask = nil
				installer.releaseKeepAlive()
				#if !targetEnvironment(macCatalyst)
				BackgroundAudioManager.shared.stop()
				#endif
				if !isSharing {
					_signProgress = 1.0
					_phase = .finished
				}
			case .broken(let error):
				progressTask?.cancel()
				progressTask = nil
				installer.releaseKeepAlive()
				#if !targetEnvironment(macCatalyst)
				BackgroundAudioManager.shared.stop()
				#endif
				UIAlertController.showAlertWithOk(
					title: "安装失败",
					message: String(describing: error)
				)
			default:
				break
			}
		}
		.onReceive(viewModel.$installProgress) { value in
			guard !isSharing, _phase == .installing else { return }
			_signProgress = 0.45 + min(1, max(0, value)) * 0.55
		}
		// 打包阶段平滑推进到 0.45；本机安装阶段继续平滑推进到 0.95，
		// 等 IPA 真正传给系统安装器后再由 .installing 状态跳满到 1.0。
		.onReceive(Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()) { _ in
			guard !isSharing else { return }
			if _phase == .packaging, _signProgress < 0.45 {
				_signProgress = min(0.45, _signProgress + 0.01)
			} else if _phase == .installing, _signProgress < 0.95 {
				_signProgress = min(0.95, _signProgress + 0.006)
			}
		}
		.onAppear(perform: _install)
		
		#if !targetEnvironment(macCatalyst)
		.onAppear {
			BackgroundAudioManager.shared.start()
		}
		#endif
		
		.onChange(of: _phase) { newPhase in
			guard !isSharing, newPhase == .finished else { return }
			// 完成后停留一小段时间展示 100% 与提示，再关闭弹窗。
			// 此时 IPA 已完整交给系统安装器，一并释放本地服务保活，
			// 避免 .completed 不再触发时 ServerInstaller.active 长期持有。
			autoDismissTask?.cancel()
			autoDismissTask = Task { @MainActor in
				try? await Task.sleep(nanoseconds: 2_200_000_000)
				guard !Task.isCancelled else { return }
				installer.releaseKeepAlive()
				dismiss()
			}
		}
		.onDisappear {
			progressTask?.cancel()
			progressTask = nil
			autoDismissTask?.cancel()
			autoDismissTask = nil
			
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
				.compatTransition()
			} else if isSharing, viewModel.isCompleted {
				Button {
					UIApplication.openApp(with: app.identifier ?? "")
				} label: {
					NBButton("Open", systemImage: "", style: .text)
				}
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
				.compatTransition()
			}
		}
		.frame(maxWidth: .infinity, minHeight: 26)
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
					// 本机安装：IPA 由 App 内 Vapor 服务在 127.0.0.1 直接提供给系统安装器。
					// 不上传服务器、不经过对象存储/CDN，服务器带宽占用为 0。
					await MainActor.run {
						self._phase = .installing
						self._signProgress = 0.45
						self._isUploading = false
						self.installer.packageUrl = packageUrl
						self.installer.keepAlive()
						viewModel.status = .ready
					}
					// .onReceive(.ready) 会打开 itms-services；ServerInstaller 随后
					// 更新 sendingManifest / sendingPayload / installing / completed。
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
