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
		NBNavigationView(.localized("Settings")) {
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
					NavigationLink(destination: CertPlatformConfigView()) {
						Label("证书站配置", systemImage: "server.rack")
					}

				} footer: {
					Text(.localized("Add and manage certificates used for signing applications."))
				}

			Section {
					NavigationLink(destination: AppearanceView()) {
						Label(.localized("Appearance"), systemImage: "paintbrush")
					}
				}

				NBSection(.localized("Features")) {
					NavigationLink(destination: ConfigurationView()) {
						Label(.localized("Signing Options"), systemImage: "signature")
					}
					NavigationLink(destination: ArchiveView()) {
						Label(.localized("Archive & Compression"), systemImage: "archivebox")
					}
					NavigationLink(destination: InstallationView()) {
						Label(.localized("Installation"), systemImage: "arrow.down.circle")
					}
				} footer: {
					Text(.localized("Configure the apps way of installing, its zip compression levels, and custom modifications to apps."))
				}
                
				_directories()
                
				Section {
					NavigationLink(destination: ResetView()) {
						Label(.localized("Reset"), systemImage: "trash")
					}
				} footer: {
					Text(.localized("Reset the applications sources, certificates, apps, and general contents."))
				}
			}
		}
	}
}

// MARK: - View extension
extension SettingsView {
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
    
	@ViewBuilder
	private func _directories() -> some View {
		NBSection(.localized("Misc")) {
			Button(.localized("Open Documents"), systemImage: "folder") {
				UIApplication.open(URL.documentsDirectory.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Archives"), systemImage: "folder") {
				UIApplication.open(FileManager.default.archives.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Certificates"), systemImage: "folder") {
				UIApplication.open(FileManager.default.certificates.toSharedDocumentsURL()!)
			}
		} footer: {
			Text(.localized("All of the apps files are contained in the documents directory, here are some quick links to these."))
		}
	}
}

// MARK: - 证书站配置
struct CertPlatformConfigView: View {
	@State private var token: String = ""
	@State private var udid: String = ""
	@State private var endpoint: String = CertificatePlatformConfig.defaultEndpoint
	@State private var autoSync: Bool = true
	@State private var message: String = ""
	@State private var busy: Bool = false

	var body: some View {
		Form {
			Section {
				SecureField("证书站 Token", text: $token)
				TextField("UDID", text: $udid)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
				TextField("接口地址", text: $endpoint)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
				Toggle("启动时自动同步", isOn: $autoSync)
			} footer: {
				Text("Token 来自你的证书站；UDID 留空则使用设备 ID。接口默认指向 cer.zyxq.cc。")
			}
			Section {
				Button {
					saveAndSync()
				} label: {
					if busy {
						ProgressView()
					} else {
						Label("保存并同步证书", systemImage: "arrow.triangle.2.circlepath")
					}
				}
				.disabled(busy)
				Button("仅立即同步", systemImage: "square.and.arrow.down") {
					syncOnly()
				}
				.disabled(busy)
			}
			if !message.isEmpty {
				Section {
					Text(message).font(.footnote)
				}
			}
		}
		.navigationTitle("证书站配置")
		.onAppear { load() }
	}

	private func load() {
		token = CertificatePlatformConfig.token ?? ""
		udid = UserDefaults.standard.string(forKey: "feather.certPlatform.udid") ?? ""
		endpoint = UserDefaults.standard.string(forKey: "feather.certPlatform.endpoint") ?? CertificatePlatformConfig.defaultEndpoint
		autoSync = CertificatePlatformConfig.autoSync
	}

	private func saveAndSync() {
		CertificatePlatformConfig.configure(endpoint: endpoint, token: token, udid: udid, autoSync: autoSync)
		syncOnly()
	}

	private func syncOnly() {
		busy = true
		message = "同步中…"
		CertificatePlatformService.shared.sync { result in
			DispatchQueue.main.async {
				busy = false
				switch result {
				case .success(let count):
					message = "同步完成，导入 \(count) 张证书。"
				case .failure(let error):
					message = "同步失败：\(error.localizedDescription)"
				}
			}
		}
	}
}
