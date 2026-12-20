//
//  CertificatesView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews
import Zsign

// MARK: - View
struct CertificatesView: View {
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	
	@State private var _isAddingPresenting = false
	@State private var _isSelectedInfoPresenting: CertificatePair?
	@State private var _isEntitlementsPresenting: CertificatePair?

	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	//
	private var _bindingSelectedCert: Binding<Int>?
	private var _selectedCertBinding: Binding<Int> {
		_bindingSelectedCert ?? $_storedSelectedCert
	}
	
	init(selectedCert: Binding<Int>? = nil) {
		self._bindingSelectedCert = selectedCert
	}
	
	// MARK: Body
	var body: some View {
		List {
			ForEach(Array(_certificates.enumerated()), id: \.element.uuid) { index, cert in
				_cellButton(for: cert, at: index)
					.listRowSeparator(.hidden)
					.listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
					.listRowBackground(Color.clear)
					.swipeActions(edge: .leading, allowsFullSwipe: true) {
						if cert.isDefault != true {
							Button(role: .destructive) {
								Storage.shared.deleteCertificate(for: cert)
							} label: {
								Label(.localized("Delete"), systemImage: "trash")
							}
						}
					}
			}
		}
		.listStyle(.plain)
		.scrollContentBackground(.hidden)
		.navigationTitle(.localized("Certificates"))
		.overlay {
			if _certificates.isEmpty {
				if #available(iOS 17, *) {
					ContentUnavailableView {
						Label(.localized("No Certificates"), systemImage: "questionmark.folder.fill")
					} description: {
						Text(.localized("Get started signing by importing your first certificate."))
					} actions: {
						Button {
							_isAddingPresenting = true
						} label: {
							NBButton(.localized("Import"), style: .text)
						}
					}
				}
			}
		}
		.toolbar {
			if _bindingSelectedCert == nil {
				NBToolbarButton(
					systemImage: "plus",
					style: .icon,
					placement: .topBarTrailing
				) {
					_isAddingPresenting = true
				}
			}
		}
		.sheet(item: $_isSelectedInfoPresenting) { cert in
			CertificatesInfoView(cert: cert)
		}
		.sheet(item: $_isEntitlementsPresenting) { cert in
			_EntitlementsSheet(cert: cert)
		}
		.sheet(isPresented: $_isAddingPresenting) {
			CertificatesAddView()
				.presentationDetents([.medium])
		}
	}
}

// MARK: - View extension
extension CertificatesView {
	@ViewBuilder
	private func _cellButton(for cert: CertificatePair, at index: Int) -> some View {
		let cornerRadius = {
			if #available(iOS 26.0, *) {
				28.0
			} else {
				10.5
			}
		}()
		
		Button {
			_selectedCertBinding.wrappedValue = index
		} label: {
			CertificatesCellView(
				cert: cert,
				onShowInfo: { _isSelectedInfoPresenting = cert },
				onViewEntitlements: { _isEntitlementsPresenting = cert },
				onRefreshStatus: {
					Storage.shared.revokagedCertificate(for: cert)
					NotificationCenter.default.post(name: .featherToast, object: "正在检查证书状态…")
				}
			)
			.padding()
			.background(
				RoundedRectangle(cornerRadius: cornerRadius)
					.fill(Color(uiColor: .quaternarySystemFill))
			)
			.overlay(
				RoundedRectangle(cornerRadius: cornerRadius)
					.strokeBorder(
						_selectedCertBinding.wrappedValue == index ? Color.accentColor : Color.clear,
						lineWidth: 2
					)
			)
			.transaction {
				$0.animation = nil
			}
		}
		.buttonStyle(.plain)
	}
}

// MARK: - 授权信息 Sheet（对应长按菜单的「查看授权」）
private struct _EntitlementsSheet: View {
	let cert: CertificatePair
	@State private var _entitlements: [String: AnyCodable] = [:]

	var body: some View {
		NBNavigationView(.localized("Entitlements"), displayMode: .inline) {
			CertificatesInfoEntitlementView(entitlements: _entitlements)
		}
		.toolbar {
			NBToolbarButton(role: .close)
		}
		.onAppear {
			_entitlements = Storage.shared.getProvisionFileDecoded(for: cert)?.Entitlements ?? [:]
		}
	}
}
