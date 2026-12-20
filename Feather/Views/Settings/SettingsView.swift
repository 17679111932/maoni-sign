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

    
	// TODO: 填入你自己的地址后，放开 _feedback() 的注释即可恢复反馈入口
	// private let _githubUrl = "https://your-domain.com"
    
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

			NBSection("设置") {
				NavigationLink(destination: AppearanceView()) {
					Label("主题", systemImage: "paintbrush")
				}
				NavigationLink(destination: ConfigurationView()) {
					Label("默认签名配置", systemImage: "signature")
				}
			}

			Section {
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
			}

			Section {
				HStack {
					Text("当前版本")
					Spacer()
					Text(Self._appVersion)
						.foregroundStyle(.secondary)
				}
			}
		}
		}
	}
}

// MARK: - View extension
extension SettingsView {
	/// 读取打包时写入 Info.plist 的 MARKETING_VERSION（Feather.xcconfig 中的 FEATHER_PROJECT_VERSION）
	static var _appVersion: String {
		Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.1"
	}

	// TODO: 地址确定后取消注释，并在 body 的 Form 顶部加回 _feedback()
	// @ViewBuilder
	// private func _feedback() -> some View {
	// 	Section {
	// 		Button(.localized("Submit Feedback"), systemImage: "safari") {
	// 			UIApplication.open(URL(string: "\(_githubUrl)/issues/new/choose")!)
	// 		}
	// 		Button(.localized("GitHub Repository"), systemImage: "safari") {
	// 			UIApplication.open(_githubUrl)
	// 		}
	// 	} footer: {
	// 		Text(.localized("If any issues occur within the app please report it via the GitHub repository. When submitting an issue, make sure to submit detailed information."))
	// 	}
	// }
}
