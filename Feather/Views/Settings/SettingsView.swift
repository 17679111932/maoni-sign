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
		NBNavigationView("我的") {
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
			} footer: {
				Text(.localized("Configure the apps zip compression levels, and custom modifications to apps."))
			}

			Section {
				NavigationLink(destination: CacheDetailView()) {
					Label("清理缓存", systemImage: "trash.circle")
				}
			}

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
}
