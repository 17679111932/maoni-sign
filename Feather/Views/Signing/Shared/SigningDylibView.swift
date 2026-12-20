//
//  SigningOptionsDylibSharedView.swift
//  Feather
//
//  Created by samara on 19.04.2025.
//

import SwiftUI
import NimbleViews
import Zsign

// MARK: - View
struct SigningDylibView: View {
	@State private var _dylibs: [String] = []
	@State private var _hiddenDylibCount: Int = 0
	
	var app: AppInfoPresentable
	@Binding var options: Options?
	/// 为「移除插件」入口使用删除图标替代开关
	var useDeleteIcon: Bool = false
	
	var body: some View {
		NBList(useDeleteIcon ? "移除插件" : .localized("Dylibs"), type: .list) {
			Section {
				ForEach(_dylibs, id: \.self) { dylib in
					if useDeleteIcon {
						_deleteRow(title: dylib)
					} else {
						SigningToggleCellView(
							title: dylib,
							displayTitle: Self._fileName(of: dylib),
							options: $options,
							arrayKeyPath: \.disInjectionFiles
						)
					}
				}
			}
			.disabled(options == nil)
			
			NBSection(.localized("Hidden")) {
				Text(verbatim: .localized("%lld required system dylibs not shown.", arguments: _hiddenDylibCount))
					.font(.footnote)
					.foregroundColor(.disabled())
			}
		}
		.onAppear(perform: _loadDylibs)
	}
	
	@ViewBuilder
	private func _deleteRow(title: String) -> some View {
		let isRemoved: Bool = {
			guard let options else { return false }
			// disInjectionFiles 中包含该路径时表示「已移除注入」
			return options.disInjectionFiles.contains(title)
		}()
		HStack(spacing: 10) {
			Image(systemName: "puzzlepiece.extension")
				.foregroundStyle(.secondary)
			Text(Self._fileName(of: title))
				.lineLimit(1)
			Spacer(minLength: 4)
			Button {
				guard var opts = options else { return }
				if let idx = opts.disInjectionFiles.firstIndex(of: title) {
					opts.disInjectionFiles.remove(at: idx)
				} else {
					opts.disInjectionFiles.append(title)
				}
				options = opts
			} label: {
				Image(systemName: isRemoved ? "trash.circle.fill" : "trash.circle")
					.foregroundStyle(isRemoved ? Color.red : Color.secondary)
					.imageScale(.large)
			}
			.buttonStyle(.borderless)
		}
	}
}

// MARK: - Extension: View
extension SigningDylibView {
	/// 取路径最后一段作为显示名（如 @executable_path/xnsp.dylib -> xnsp.dylib）
	private static func _fileName(of path: String) -> String {
		(path as NSString).lastPathComponent
	}

	private func _loadDylibs() {
		guard let path = Storage.shared.getAppDirectory(for: app) else { return }
		
		let bundle = Bundle(url: path)
		let execPath = path.appendingPathComponent(bundle?.exec ?? "").relativePath
		
		let allDylibs = Zsign.listDylibs(appExecutable: execPath).map { $0 as String }
		
		_dylibs = allDylibs.filter { $0.hasPrefix("@rpath") || $0.hasPrefix("@executable_path") }
		_hiddenDylibCount = allDylibs.count - _dylibs.count
	}
}
