//
//  CertCheckResultView.swift
//  Feather
//
//  与网页版「检测权限」弹窗保持一致的展示：证书信息 / 描述文件信息 /
//  权限列表 / 绑定设备。数据来自 CertCheckService（同一个后端接口）。
//

import SwiftUI
import NimbleViews

struct CertCheckResultView: View {
	let cert: CertificatePair

	@State private var phase: Phase = .loading

	private enum Phase {
		case loading
		case loaded(CertCheckData)
		case failed(String)
	}

	/// 优先取描述文件里绑定的设备 UDID，与证书查询页检测入口一致；
	/// 否则回落到证书站配置的 UDID。
	private var udid: String {
		let devices = Storage.shared.getProvisionFileDecoded(for: cert)?.ProvisionedDevices ?? []
		if let first = devices.first(where: { !$0.isEmpty }) { return first }
		return CertificatePlatformConfig.udid
	}

	var body: some View {
		NBNavigationView("证书权限检测", displayMode: .inline) {
			Group {
				switch phase {
				case .loading:
					VStack(spacing: 12) {
						ProgressView()
						Text("正在检测，请稍候…")
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
				case .failed(let message):
					VStack(spacing: 14) {
						Image(systemName: "exclamationmark.triangle")
							.font(.system(size: 34))
							.foregroundStyle(.orange)
						Text(message)
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.multilineTextAlignment(.center)
						Button("重新检测") { load() }
							.buttonStyle(.borderedProminent)
					}.padding()
				case .loaded(let data):
					Form {
						certSection(data.cert, certType: data.profile?.cert_type)
						profileSection(data.profile, matching: data.matching)
						permissionsSection(data.permissions)
						devicesSection(data.devices)
						if let note = data.note, !note.isEmpty {
							Section {
								Text(note)
									.font(.caption)
									.foregroundStyle(.secondary)
							}
						}
					}
				}
			}
		}
		.toolbar {
			NBToolbarButton(role: .close)
		}
		.onAppear { load() }
	}

	private func load() {
		phase = .loading
		CertCheckService.shared.check(udid: udid) { result in
			DispatchQueue.main.async {
				switch result {
				case .success(let data):
					phase = .loaded(data)
				case .failure(let error):
					phase = .failed(error.localizedDescription)
				}
			}
		}
	}

	// MARK: - Sections

	@ViewBuilder
	private func certSection(_ cert: CertCheckCert?, certType: String?) -> some View {
		Section("证书信息") {
			_row("证书名称", cert?.name)
			_row("证书类型", certType)
			_row("签发机构", cert?.issuer)
			_row("生效时间", cert?.from)
			_row("过期时间", cert?.to)
			if let c = cert {
				_badgeRow("证书状态", c.status ?? (c.status_ok == true ? "正常" : "异常"), ok: c.status_ok == true)
			}
		}
	}

	@ViewBuilder
	private func profileSection(_ profile: CertCheckProfile?, matching: Bool?) -> some View {
		Section("描述文件信息") {
			_row("配置名称", profile?.app_name)
			_row("应用标识", profile?.app_id)
			_row("开发者", (profile?.developers ?? []).joined(separator: ", "))
			_row("所属平台", (profile?.platform ?? []).joined(separator: ", "))
			_row("创建时间", profile?.from)
			_row("到期时间", profile?.expire)
			if let days = profile?.days_left {
				_badgeRow("剩余天数", "\(days) 天", ok: days >= 0)
			}
			if let matching {
				_badgeRow("证书匹配", matching ? "匹配" : "不匹配", ok: matching)
			}
		}
	}

	@ViewBuilder
	private func permissionsSection(_ permissions: [CertCheckPermission]?) -> some View {
		let allowed = (permissions ?? []).filter { $0.allowed == true }
		Section {
			if allowed.isEmpty {
				Text("未检测到特殊权限")
					.font(.subheadline)
					.foregroundStyle(.secondary)
			} else {
				ForEach(allowed, id: \.key) { perm in
					Label(perm.name ?? perm.key ?? "", systemImage: "checkmark.circle.fill")
						.foregroundStyle(.green)
				}
			}
		} header: {
			Text("权限列表  共 \(allowed.count) 项")
		}
	}

	@ViewBuilder
	private func devicesSection(_ devices: [String]?) -> some View {
		let list = devices ?? []
		Section {
			if list.isEmpty {
				Text("未绑定设备（企业/发布证书）")
					.font(.subheadline)
					.foregroundStyle(.secondary)
			} else {
				ForEach(list, id: \.self) { udid in
					Text(udid)
						.font(.caption)
						.textSelection(.enabled)
				}
			}
		} header: {
			Text("绑定设备  共 \(list.count) 台")
		}
	}

	// MARK: - Rows

	@ViewBuilder
	private func _row(_ label: String, _ value: String?) -> some View {
		LabeledContent(label) {
			Text(value ?? "-")
				.foregroundStyle(value == nil ? .secondary : .primary)
				.textSelection(.enabled)
		}
	}

	@ViewBuilder
	private func _badgeRow(_ label: String, _ value: String, ok: Bool) -> some View {
		LabeledContent(label) {
			Text(value)
				.foregroundStyle(ok ? .green : .red)
		}
	}
}
