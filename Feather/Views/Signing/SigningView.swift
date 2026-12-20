//
//  SigningView.swift
//  Feather
//
//  Created by samara on 14.04.2025.
//

import SwiftUI
import PhotosUI
import NimbleViews
import Zip

// MARK: - View
struct SigningView: View {
	@Environment(\.dismiss) var dismiss
	@StateObject private var _optionsManager = OptionsManager.shared
	@AppStorage("Feather.compressionLevel") private var _compressionLevel: Int = ZipCompression.DefaultCompression.rawValue
	
	@State private var _temporaryOptions: Options = OptionsManager.shared.options
	@State private var _temporaryCertificate: Int
	@State private var _isAltPickerPresenting = false
	@State private var _isFilePickerPresenting = false
	@State private var _isImagePickerPresenting = false
	@State private var _isSigning = false
	@State private var _signingProgress: Double = 0
	@State private var _selectedPhoto: PhotosPickerItem? = nil
	@State var appIcon: UIImage?
	
	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var certificates: FetchedResults<CertificatePair>
	
	private func _selectedCert() -> CertificatePair? {
		guard certificates.indices.contains(_temporaryCertificate) else { return nil }
		return certificates[_temporaryCertificate]
	}
	
	/// 签名设置里的压缩级别：速度 / 大小，与「归档与压缩」共用同一个存储值。
	private var _compressionMode: Binding<Int> {
		Binding(
			get: { self.$_compressionLevel.wrappedValue == ZipCompression.BestCompression.rawValue ? 1 : 0 },
			set: { newValue in
				self.$_compressionLevel.wrappedValue = newValue == 0
					? ZipCompression.BestSpeed.rawValue
					: ZipCompression.BestCompression.rawValue
			}
		)
	}
	
	var app: AppInfoPresentable
	
	init(app: AppInfoPresentable) {
		self.app = app
		let storedCert = UserDefaults.standard.integer(forKey: "feather.selectedCert")
		__temporaryCertificate = State(initialValue: storedCert)
	}
		
	// MARK: Body
	var body: some View {
		NBNavigationView("签名设置", displayMode: .inline) {
			Form {
				_customizationOptions(for: app)
				_cert()
				_pluginSection(for: app)
				_customizationProperties(for: app)
				
				// horrible
				Rectangle()
					.foregroundStyle(.clear)
					.frame(height: 30)
					.listRowBackground(EmptyView())
			}
			.overlay {
				VStack(spacing: 0) {
					Spacer()
					NBVariableBlurView()
						.frame(height: UIDevice.current.userInterfaceIdiom == .pad ? 60 : 80)
						.rotationEffect(.degrees(180))
						.overlay {
							Button {
								_start()
							} label: {
								NBSheetButton(title: .localized("Start Signing"), style: .prominent)
									.padding()
							}
							.buttonStyle(.plain)
							.offset(y: UIDevice.current.userInterfaceIdiom == .pad ? -20 : -40)
						}
				}
				.ignoresSafeArea(edges: .bottom)
			}

			.toolbar {
				NBToolbarButton(role: .dismiss)
				ToolbarItem(placement: .topBarTrailing) {
					Image("Glyph")
						.resizable()
						.scaledToFit()
						.frame(height: 30)
				}
				NBToolbarButton(
					.localized("Reset"),
					style: .text,
					placement: .topBarTrailing
				) {
					_temporaryOptions = OptionsManager.shared.options
					appIcon = nil
				}
			}
			.sheet(isPresented: $_isAltPickerPresenting) { SigningAlternativeIconView(app: app, appIcon: $appIcon, isModifing: .constant(true)) }
			.sheet(isPresented: $_isFilePickerPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes:  [.image],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self.appIcon = UIImage.fromFile(selectedFileURL)?.resizeToSquare()
					}
				)
				.ignoresSafeArea()
			}
			.photosPicker(isPresented: $_isImagePickerPresenting, selection: $_selectedPhoto)
			.onChange(of: _selectedPhoto) { newValue in
				guard let newValue else { return }
				
				Task {
					if let data = try? await newValue.loadTransferable(type: Data.self),
					   let image = UIImage(data: data)?.resizeToSquare() {
						appIcon = image
					}
				}
			}
			.disabled(_isSigning)
			.animation(.smooth, value: _isSigning)
		}
		.onAppear {
			// ppq protection
			if
				_optionsManager.options.ppqProtection,
				let identifier = app.identifier,
				let cert = _selectedCert(),
				cert.ppQCheck
			{
				_temporaryOptions.appIdentifier = "\(identifier).\(_optionsManager.options.ppqString)"
			}
			
			if
				let currentBundleId = app.identifier,
				let newBundleId = _temporaryOptions.identifiers[currentBundleId]
			{
				_temporaryOptions.appIdentifier = newBundleId
			}
			
			if
				let currentName = app.name,
				let newName = _temporaryOptions.displayNames[currentName]
			{
				_temporaryOptions.appName = newName
			}
		}
		.overlay {
			if _isSigning {
				_signingProgressView
					.transition(.opacity)
			}
		}
	}

	/// 签名进度弹窗：居中卡片 + 环形进度 + 图标脉冲动画，签名结束后淡出。
	@ViewBuilder
	private var _signingProgressView: some View {
		ZStack {
			Color.black.opacity(0.45).ignoresSafeArea()
			VStack(spacing: 22) {
				ZStack {
					Circle()
						.stroke(Color.accentColor.opacity(0.25), lineWidth: 6)
						.frame(width: 92, height: 92)
					Circle()
						.trim(from: 0, to: max(0.08, _signingProgress))
						.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
						.frame(width: 92, height: 92)
						.rotationEffect(.degrees(-90))
						.animation(.easeInOut(duration: 0.4), value: _signingProgress)
					FRAppIconView(app: app, size: 54)
						.scaleEffect(_signingProgress >= 1 ? 1.06 : 1)
						.animation(.spring(), value: _signingProgress)
				}
				VStack(spacing: 6) {
					Text("正在签名").font(.headline)
					Text(_signingProgress >= 1 ? "签名完成" : "正在处理应用，请稍候…")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			}
			.padding(28)
			.frame(width: 280)
			.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
			.padding(.horizontal, 40)
		}
	}
}

// MARK: - Extension: View
extension SigningView {
	@ViewBuilder
	private func _customizationOptions(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Customization")) {
			Menu {
				Button(.localized("Select Alternative Icon"), systemImage: "app.dashed") { _isAltPickerPresenting = true }
				Button(.localized("Choose from Files"), systemImage: "folder") { _isFilePickerPresenting = true }
				Button(.localized("Choose from Photos"), systemImage: "photo") { _isImagePickerPresenting = true }
			} label: {
				HStack {
					Text("桌面图标")
					Spacer(minLength: 12)
					if let icon = appIcon {
						Image(uiImage: icon)
							.appIconStyle()
					} else {
						FRAppIconView(app: app, size: 56)
					}
				}
			}
			
			_infoCell(.localized("Name"), desc: _temporaryOptions.appName ?? app.name) {
				SigningPropertiesView(
					title: .localized("Name"),
					initialValue: _temporaryOptions.appName ?? (app.name ?? ""),
					bindingValue: $_temporaryOptions.appName
				)
			}
			_infoCell(.localized("Identifier"), desc: _temporaryOptions.appIdentifier ?? app.identifier) {
				SigningPropertiesView(
					title: .localized("Identifier"),
					initialValue: _temporaryOptions.appIdentifier ?? (app.identifier ?? ""),
					bindingValue: $_temporaryOptions.appIdentifier
				)
			}
			_infoCell(.localized("Version"), desc: _temporaryOptions.appVersion ?? app.version) {
				SigningPropertiesView(
					title: .localized("Version"),
					initialValue: _temporaryOptions.appVersion ?? (app.version ?? ""),
					bindingValue: $_temporaryOptions.appVersion
				)
			}
		}
	}
	
	@ViewBuilder
	private func _cert() -> some View {
		NBSection("选择证书") {
			if let cert = _selectedCert() {
				NavigationLink {
					CertificatesView(selectedCert: $_temporaryCertificate)
				} label: {
					CertificatesCellView(
						cert: cert
					)
				}
			} else {
				Text(.localized("No Certificate"))
					.font(.footnote)
					.foregroundColor(.disabled())
			}
		}
	}
	
	/// 移除插件 / 注入插件，放到一级入口（原「自定义」同级）单独成模块。
	@ViewBuilder
	private func _pluginSection(for app: AppInfoPresentable) -> some View {
		NBSection("插件管理") {
			NavigationLink("移除插件") {
				SigningDylibView(
					app: app,
					options: $_temporaryOptions.optional(),
					useDeleteIcon: true
				)
			}
			NavigationLink("注入插件") {
				SigningTweaksView(options: $_temporaryOptions)
			}
		}
	}
	
	@ViewBuilder
	private func _customizationProperties(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Advanced")) {
			// 「属性」改为原地展开的「签名设置」，列出常用签名选项
			DisclosureGroup("签名设置") {
				_signingSettings()
			}
		}
	}
	
	/// 签名设置里的具体开关，每项都对应真实的签名行为。
	@ViewBuilder
	private func _signingSettings() -> some View {
		// 压缩级别放在第一项，与「归档与压缩」共用同一份设置
		HStack(spacing: 12) {
			Text("压缩级别")
			Spacer(minLength: 12)
			Picker("", selection: _compressionMode) {
				Text("速度").tag(0)
				Text("大小").tag(1)
			}
			.pickerStyle(.segmented)
			.labelsHidden()
			.frame(maxWidth: 220)
		}
		
		_settingToggle("仅修改，不重新签名", isOn: Binding(
			get: { _temporaryOptions.signingOption == .onlyModify },
			set: { _temporaryOptions.signingOption = $0 ? .onlyModify : .default }
		))
		_settingToggle("自动修改越狱依赖", isOn: $_temporaryOptions.autoModifyJailbreakDeps)
		_settingToggle("开启文件访问", isOn: $_temporaryOptions.fileSharing)
		_settingToggle("移除应用跳转", isOn: $_temporaryOptions.removeURLScheme)
		_settingToggle("移除描述文件", isOn: $_temporaryOptions.removeProvisioning)
		_settingToggle("修复白图标", isOn: $_temporaryOptions.fixWhiteIcon)
		_settingToggle("签名后立即安装", isOn: $_temporaryOptions.post_installAppAfterSigned)
		_settingToggle("签名后删除", isOn: $_temporaryOptions.post_deleteAppAfterSigned)
		_settingToggle("启用液态玻璃", isOn: $_temporaryOptions.experiment_supportLiquidGlass)
			.disabled(_temporaryOptions.experiment_disableLiquidGlass)
		_settingToggle("iPad 全屏", isOn: $_temporaryOptions.ipadFullscreen)
	}
	
	@ViewBuilder
	private func _settingToggle(_ title: String, isOn: Binding<Bool>) -> some View {
		Toggle(isOn: isOn) {
			Text(title)
		}
	}
	
	@ViewBuilder
	private func _infoCell<V: View>(_ title: String, desc: String?, @ViewBuilder destination: () -> V) -> some View {
		NavigationLink {
			destination()
		} label: {
			LabeledContent(title) {
				Text(desc ?? .localized("Unknown"))
			}
		}
	}
}

// MARK: - Extension: View (import)
extension SigningView {
	private func _start() {
		guard
			_selectedCert() != nil || _temporaryOptions.signingOption != .default
		else {
			UIAlertController.showAlertWithOk(
				title: .localized("No Certificate"),
				message: .localized("Please go to settings and import a valid certificate"),
				isCancel: true
			)
			return
		}

		let generator = UIImpactFeedbackGenerator(style: .light)
		generator.impactOccurred()
		_isSigning = true
		_signingProgress = 0.05

		// 分阶段推进进度，让弹窗动画持续到签名完成（真实签名完成回调会置为 1）
		_signingTick()

		FR.signPackageFile(
			app,
			using: _temporaryOptions,
			icon: appIcon,
			certificate: _selectedCert()
		) { error in
			if let error {
				_signingProgress = 0
				_isSigning = false
				let ok = UIAlertAction(title: .localized("Dismiss"), style: .cancel) { _ in
					dismiss()
				}

				UIAlertController.showAlert(
					title: "Error",
					message: error.localizedDescription,
					actions: [ok]
				)
			} else {
				if
					_temporaryOptions.post_deleteAppAfterSigned,
					!app.isSigned
				{
					Storage.shared.deleteApp(for: app)
				}

				let shouldInstall = _temporaryOptions.post_installAppAfterSigned
				_signingProgress = 1
				// 先让「完成」态展示片刻，再关闭签名页；安装通知在签名页关闭后再发，
				// 确保 CoreData 已刷新且 LibraryView 已回到前台，避免通知竞态。
				DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
					_isSigning = false
					dismiss()
					if shouldInstall {
						DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
							NotificationCenter.default.post(name: Notification.Name("Feather.installApp"), object: nil)
						}
					}
				}
			}
		}
	}

	/// 进度动画：在未完成时逐步逼近 0.9，避免长时间停在起点。
	private func _signingTick() {
		guard _isSigning else { return }
		if _signingProgress < 0.9 {
			_signingProgress = min(0.9, _signingProgress + 0.08)
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
			self._signingTick()
		}
	}
}
