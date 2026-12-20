//
//  ConfigurationView.swift
//  猫腻签
//
//  默认签名配置：与签名页「签名设置」保持相同的选项，每项带图标。
//

import SwiftUI
import NimbleViews
import Zip

// MARK: - View
struct ConfigurationView: View {
	@StateObject private var _optionsManager = OptionsManager.shared
	@AppStorage("Feather.compressionLevel") private var _compressionLevel: Int = ZipCompression.DefaultCompression.rawValue
	@State var isRandomAlertPresenting = false
	@State var randomString = ""

	/// 压缩级别分段控件：速度 / 大小，与签名页共用同一份存储值。
	private var _compressionBinding: Binding<Int> {
		Binding(
			get: { self.$_compressionLevel.wrappedValue == ZipCompression.BestCompression.rawValue ? 1 : 0 },
			set: { newValue in
				self.$_compressionLevel.wrappedValue = newValue == 0
					? ZipCompression.BestSpeed.rawValue
					: ZipCompression.BestCompression.rawValue
			}
		)
	}

	// MARK: Body
	var body: some View {
		NBList("默认签名配置") {
			HStack(spacing: 12) {
				Label("压缩级别", systemImage: "archivebox")
				Spacer(minLength: 12)
				Picker("", selection: _compressionBinding) {
					Text("速度").tag(0)
					Text("大小").tag(1)
				}
				.pickerStyle(.segmented)
				.labelsHidden()
				.frame(maxWidth: 220)
			}

			_settingToggle("仅修改，不重新签名", systemImage: "pencil.circle", isOn: Binding(
				get: { _optionsManager.options.signingOption == .onlyModify },
				set: { _optionsManager.options.signingOption = $0 ? .onlyModify : .default }
			))
			_settingToggle("自动修改越狱依赖", systemImage: "wrench.and.screwdriver", isOn: $_optionsManager.options.autoModifyJailbreakDeps)
			_settingToggle("开启文件访问", systemImage: "folder.badge.person.crop", isOn: $_optionsManager.options.fileSharing)
			_settingToggle("移除应用跳转", systemImage: "ellipsis.curlybraces", isOn: $_optionsManager.options.removeURLScheme)
			_settingToggle("移除描述文件", systemImage: "doc.badge.gearshape", isOn: $_optionsManager.options.removeProvisioning)
			_settingToggle("修复白图标", systemImage: "app.dashed", isOn: $_optionsManager.options.fixWhiteIcon)
			_settingToggle("签名后立即安装", systemImage: "arrow.down.circle", isOn: $_optionsManager.options.post_installAppAfterSigned)
			_settingToggle("签名后删除", systemImage: "trash", isOn: $_optionsManager.options.post_deleteAppAfterSigned)
			_settingToggle("启用液态玻璃", systemImage: "26.circle", isOn: $_optionsManager.options.experiment_supportLiquidGlass)
				.disabled(_optionsManager.options.experiment_disableLiquidGlass)
			_settingToggle("iPad 全屏", systemImage: "ipad.landscape", isOn: $_optionsManager.options.ipadFullscreen)
		}
		.toolbar {
			NBToolbarMenu(
				systemImage: "character.textbox",
				style: .icon,
				placement: .topBarTrailing
			) {
				_randomMenuItem()
			}
		}
		.alert(_optionsManager.options.ppqString, isPresented: $isRandomAlertPresenting) {
			_randomMenuAlert()
		}
		.onChange(of: _optionsManager.options) { _ in
			_optionsManager.saveOptions()
		}
	}

	@ViewBuilder
	private func _settingToggle(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
		Toggle(isOn: isOn) {
			Label(title, systemImage: systemImage)
		}
	}
}

// MARK: - Extension: View
extension ConfigurationView {
	@ViewBuilder
	private func _randomMenuItem() -> some View {
		Section(_optionsManager.options.ppqString) {
			Button(.localized("Change")) {
				isRandomAlertPresenting = true
			}
			Button(.localized("Copy")) {
				UIPasteboard.general.string = _optionsManager.options.ppqString
			}
		}
	}

	@ViewBuilder
	private func _randomMenuAlert() -> some View {
		TextField(.localized("String"), text: $randomString)
		Button(.localized("Save")) {
			if !randomString.isEmpty {
				_optionsManager.options.ppqString = randomString
			}
		}

		Button(.localized("Cancel"), role: .cancel) {}
	}
}
