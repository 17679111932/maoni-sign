//
//  SettingsView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import NimbleViews
import UIKit
import Darwin
import IDeviceSwift

// MARK: - View
struct SettingsView: View {
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0

	// 应用配置：App「我的」页快捷入口（签名注入 + 运行时刷新）
	@StateObject private var _appConfig = AppConfigLoader.shared
	@State private var _openURL: URL?

	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>

	private var selectedCertificate: CertificatePair? {
		guard
			_storedSelectedCert >= 0,
			_storedSelectedCert < _certificates.count
		else {
			return nil
		}
		return _certificates[_storedSelectedCert]
	}


	// MARK: Body
	var body: some View {
		NBNavigationView("我的", displayMode: .inline) {
		Form {
				NBSection(.localized("Certificates")) {

					if let cert = selectedCertificate {
						CertificatesCellView(cert: cert)
					} else {
						Text(.localized("No Certificate"))
							.font(.footnote)
							.foregroundColor(.disabled())
					}
					NavigationLink(destination: CertificatesView()) {
						Label(.localized("Certificates"), systemImage: "checkmark.seal")
					}

				} footer: {
					Text(.localized("Add and manage certificates used for signing applications."))
				}

			// 应用配置：快捷入口链接（后台可配置，优先显示在设置模块上方）
			if !_appConfig.links.isEmpty {
				NBSection(_appConfig.title, systemName: "link") {
					ForEach(_appConfig.links) { link in
						Button {
							_openURL = link.safeURL
						} label: {
							Label(link.title, systemImage: "safari")
								.foregroundStyle(.primary)
						}
						.contextMenu {
							Button {
								if let url = link.safeURL { UIApplication.open(url) }
							} label: {
								Label("在浏览器打开", systemImage: "arrow.up.forward.safari")
							}
						}
					}
				} footer: {
					Text("点击在 App 内打开，长按可跳转浏览器。")
				}
			}

			NBSection("设置") {
				NavigationLink(destination: AppearanceView()) {
					Label("主题", systemImage: "paintbrush")
				}
				NavigationLink(destination: ConfigurationView()) {
					Label("默认签名配置", systemImage: "signature")
				}
			}

			Section {
				NavigationLink(destination: FileManagerView(directory: URL.documentsDirectory)) {
					Label("文件管理", systemImage: "folder.badge.gearshape")
				}
				NavigationLink(destination: CacheDetailView()) {
					HStack(spacing: 12) {
						Label("清理缓存", systemImage: "trash.circle")
						Spacer(minLength: 8)
						Text(CacheDetailView._totalCacheSizeText())
							.foregroundStyle(.secondary)
					}
				}
			}

			Section {
				NavigationLink(destination: PrivacyPolicyView()) {
					Label("隐私政策", systemImage: "hand.raised")
				}
				HStack {
					Label("当前版本", systemImage: "info.circle")
					Spacer()
					Text(Self._appVersion)
						.foregroundStyle(.secondary)
				}
			}
		}
		}
		.sheet(isPresented: Binding(get: { _openURL != nil }, set: { if !$0 { _openURL = nil } })) {
			if let url = _openURL {
				SafariRepresentableView(url: url)
					.ignoresSafeArea()
			}
		}
		.onAppear {
			_appConfig.loadBundledIfNeeded()
			_appConfig.refresh()
		}
	}
}

// MARK: - View extension
extension SettingsView {
	/// 读取打包时写入 Info.plist 的 MARKETING_VERSION（Feather.xcconfig 中的 FEATHER_PROJECT_VERSION）
	static var _appVersion: String {
		Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.1"
	}
}
