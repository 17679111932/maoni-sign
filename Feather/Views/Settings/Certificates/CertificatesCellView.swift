//
//  CertificateCellView.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import SwiftUI
import NimbleViews
import UIKit

// MARK: - View
struct CertificatesCellView: View {
	@State var data: Certificate?
	
	@ObservedObject var cert: CertificatePair
	
	@State private var _isUDIDAlertPresenting = false

	// 三个快捷操作回调；仅在证书列表页传入，传入 nil 时不显示操作栏
	var onShowInfo: (() -> Void)?
	var onViewEntitlements: (() -> Void)?
	var onRefreshStatus: (() -> Void)?
	
	// UDID from the provisioning profile's ProvisionedDevices list.
	private var _udid: String? {
		let devices = data?.ProvisionedDevices ?? []
		return devices.first(where: { !$0.isEmpty })
	}

	// Expiration date shown as "yyyy-MM-dd HH:mm".
	private static let _expirationFormatter: DateFormatter = {
		let formatter = DateFormatter()
		formatter.dateFormat = "yyyy-MM-dd HH:mm"
		return formatter
	}()

	private var _expirationText: String {
		let date = cert.expiration ?? data?.ExpirationDate
		let value = date.map { Self._expirationFormatter.string(from: $0) } ?? .localized("Unknown")
		return "到期时间：" + value
	}
	
	// MARK: Body
	var body: some View {
		VStack(spacing: 6) {
			VStack(alignment: .leading, spacing: 2) {
				// Title: UDID (fallback to nickname when no device bound).
				let titleText = _udid ?? cert.nickname ?? data?.Name ?? .localized("Unknown")
				Text(titleText)
					.font(.headline)
					.lineLimit(1)
					.truncationMode(.middle)
					.onTapGesture { _isUDIDAlertPresenting = true }
				
				// Subtitle: expiration date, e.g. 2027-03-19 05:02.
				Text(_expirationText)
					.font(.subheadline)
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			
			_certInfoPill(data: cert)

			// 天数下方三个快捷操作：查看信息 / 查看权限 / 刷新状态
			if onShowInfo != nil || onViewEntitlements != nil || onRefreshStatus != nil {
				_actionRow()
			}
		}
		.contentTransition(.opacity)
		.frame(maxWidth: .infinity, alignment: .leading)
		.onAppear {
			withAnimation {
				data = Storage.shared.getProvisionFileDecoded(for: cert)
			}
		}
		.alert("设备 UDID", isPresented: $_isUDIDAlertPresenting, presenting: _udid) { udid in
			Button("取消", role: .cancel) { }
			Button("复制") {
				UIPasteboard.general.string = udid
				NotificationCenter.default.post(name: .featherToast, object: "已复制设备 UDID")
			}
		} message: { udid in
			Text(udid)
				.textSelection(.enabled)
		}
	}
}

// MARK: - Extension: View
extension CertificatesCellView {
	@ViewBuilder
	private func _actionRow() -> some View {
		HStack(spacing: 8) {
			if let onShowInfo {
				_actionButton(title: .localized("Get Info"), systemImage: "info.circle", action: onShowInfo)
			}
			if let onViewEntitlements {
				_actionButton(title: "查看授权", systemImage: "person.text.rectangle", action: onViewEntitlements)
			}
			if let onRefreshStatus {
				_actionButton(title: "刷新状态", systemImage: "arrow.triangle.2.circlepath", action: onRefreshStatus)
			}
		}
		.padding(.top, 2)
	}

	@ViewBuilder
	private func _actionButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			HStack(spacing: 4) {
				Image(systemName: systemImage)
				Text(title)
					.lineLimit(1)
			}
			.font(.caption2.weight(.medium))
			.frame(maxWidth: .infinity)
			.padding(.vertical, 7)
			.background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
		}
		.buttonStyle(.plain)
		.foregroundStyle(.primary)
	}

	@ViewBuilder
	private func _certInfoPill(data: CertificatePair) -> some View {
		let pillItems = _buildPills(from: data)
		HStack(spacing: 6) {
			ForEach(pillItems.indices, id: \.hashValue) { index in
				let pill = pillItems[index]
				NBPillView(
					title: pill.title,
					icon: pill.icon,
					color: pill.color,
					index: index,
					count: pillItems.count
				)
			}
		}
	}
	
	private func _buildPills(from cert: CertificatePair) -> [NBPillItem] {
		var pills: [NBPillItem] = []
		
		if cert.ppQCheck == true {
			pills.append(NBPillItem(title: .localized("PPQCheck"), icon: "checkmark.shield", color: .red))
		}
		
		if cert.revoked == true {
			pills.append(NBPillItem(title: .localized("Revoked"), icon: "xmark.octagon", color: .red))
		}
		
		if let info = cert.expiration?.expirationInfo() {
			pills.append(NBPillItem(
				title: info.formatted,
				icon: info.icon,
				color: info.color
			))
		}
		
		return pills
	}
}
