//
//  AppConfigLoader.swift
//  猫腻签
//
//  读取签名时注入 IPA 的 signing-assets/app_config.json（App「我的」页快捷入口），
//  并在运行时按 config_url 拉取最新链接，管理员改链接无需重新签名安装。
//  所有链接强制校验为 http/https，防止 javascript: 等危险 scheme。
//

import Foundation
import OSLog
import Combine

/// 单条快捷入口（type=link 直接打开浏览器；type=popup 在 App 内居中弹窗显示内容）
struct AppConfigLink: Decodable, Identifiable, Hashable {
	let title: String
	let type: String?
	let url: String?
	let content: String?

	var id: String { (type ?? "link") + "|" + (url ?? "") + "|" + title }

	/// 弹窗类型：在 App 屏幕中间弹出页面显示内容
	var isPopup: Bool { type == "popup" }

	/// 弹窗文字内容
	var popupContent: String {
		(content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
	}

	/// 仅允许 http/https，防止 javascript:/data: 等危险链接
	var safeURL: URL? {
		guard let raw = url, let u = URL(string: raw), let scheme = u.scheme?.lowercased() else { return nil }
		guard scheme == "http" || scheme == "https" else { return nil }
		return u
	}

	/// 校验条目有效性：链接必须有合法网址；弹窗需有文字内容或合法网址
	var isValid: Bool {
		guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
		return isPopup ? (safeURL != nil || !popupContent.isEmpty) : (safeURL != nil)
	}
}

/// 内置配置（IPA 内 signing-assets/app_config.json）
private struct BundledAppConfig: Decodable {
	let title: String?
	let links: [AppConfigLink]?
	let config_url: String?
}

/// 运行时接口 /api/app_links.php 返回结构
private struct RemoteAppConfig: Decodable {
	let code: Int
	let data: RemoteAppData?
}
private struct RemoteAppData: Decodable {
	let title: String?
	let links: [AppConfigLink]?
}

final class AppConfigLoader: ObservableObject {
	static let shared = AppConfigLoader()

	@Published var title: String = "快捷入口"
	@Published var links: [AppConfigLink] = []

	private var configURL: URL?
	private var didLoadBundled = false

	private init() {}

	// MARK: - 内置配置（签名时注入）

	/// 从 IPA 内 signing-assets/app_config.json 读取；返回是否成功读到
	@discardableResult
	func loadBundledIfNeeded() -> Bool {
		guard !didLoadBundled else { return !links.isEmpty }
		didLoadBundled = true

		guard
			let assetsURL = Bundle.main.url(forResource: "signing-assets", withExtension: nil)
		else {
			Logger.misc.debug("[AppConfig] no signing-assets bundle")
			return false
		}
		let configURL = assetsURL.appendingPathComponent("app_config.json")
		guard
			let data = try? Data(contentsOf: configURL),
			let decoded = try? JSONDecoder().decode(BundledAppConfig.self, from: data)
		else {
			Logger.misc.debug("[AppConfig] no bundled app_config.json")
			return false
		}

		apply(title: decoded.title, links: decoded.links)
		if let urlString = decoded.config_url, let url = URL(string: urlString),
		   let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
			self.configURL = url
		}
		return !links.isEmpty
	}

	// MARK: - 运行时刷新

	/// 按内置 config_url 拉取最新链接；无网络或未配置时静默保留内置配置
	func refresh(completion: ((Bool) -> Void)? = nil) {
		loadBundledIfNeeded()
		guard let configURL else {
			completion?(false)
			return
		}
		URLSession.shared.dataTask(with: configURL) { data, _, error in
			if let error {
				Logger.misc.error("[AppConfig] refresh failed: \(error.localizedDescription)")
				DispatchQueue.main.async { completion?(false) }
				return
			}
			guard let data,
			      let decoded = try? JSONDecoder().decode(RemoteAppConfig.self, from: data),
			      decoded.code == 1, let remote = decoded.data
			else {
				DispatchQueue.main.async { completion?(false) }
				return
			}
			DispatchQueue.main.async {
				self.apply(title: remote.title, links: remote.links)
				completion?(true)
			}
		}.resume()
	}

	// MARK: - 应用

	private func apply(title: String?, links: [AppConfigLink]?) {
		if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
			self.title = title
		}
		let valid = (links ?? []).filter { $0.isValid }
		self.links = Array(valid.prefix(12))
	}
}
