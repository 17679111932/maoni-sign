//
//  SourceUnlocker.swift
//  Feather
//
//  付费软件源（猫腻源 zyxq.cc）卡密激活：
//  请求 unlockURL?code=<卡密>&udid=<UDID>，服务端把卡密绑定到设备后，
//  重新拉取源即可拿到 lock=1 应用的真实 downloadURL。
//

import Foundation

final class SourceUnlocker {
	struct UnlockError: LocalizedError {
		let message: String
		var errorDescription: String? { message }
	}

	/// 从注入 IPA 的软件源 URL 中提取 udid 查询参数（Signer 注入时已固化）。
	/// 兜底再从源的 message 公告里解析 "UDID：xxx"。
	static func resolveUDID(sourceURL: URL?, message: String?) -> String? {
		if let sourceURL,
		   let components = URLComponents(url: sourceURL, resolvingAgainstBaseURL: false),
		   let udid = components.queryItems?.first(where: { $0.name.lowercased() == "udid" })?.value,
		   !udid.isEmpty {
			return udid
		}

		if let message {
			let pattern = "UDID[：:]\\s*([0-9A-Fa-f-]{20,})"
			if let regex = try? NSRegularExpression(pattern: pattern),
			   let match = regex.firstMatch(
				in: message,
				range: NSRange(message.startIndex..., in: message)
			   ),
			   let range = Range(match.range(at: 1), in: message) {
				return String(message[range]).trimmingCharacters(in: .whitespacesAndNewlines)
			}
		}
		return nil
	}

	/// 调用 unlockURL?code=&udid= 激活卡密，返回服务端 msg。
	/// 注意：成功时服务端 code 也是 0，需靠 msg 是否含“解锁成功”判断。
	static func activate(code: String, unlockURL: URL, udid: String?) async throws -> String {
		guard var components = URLComponents(url: unlockURL, resolvingAgainstBaseURL: false) else {
			throw UnlockError(message: "解锁地址无效")
		}
		var items = components.queryItems ?? []
		items.removeAll { $0.name == "code" || $0.name.lowercased() == "udid" }
		items.append(URLQueryItem(name: "code", value: code))
		if let udid, !udid.isEmpty {
			items.append(URLQueryItem(name: "udid", value: udid))
		}
		components.queryItems = items
		guard let url = components.url else {
			throw UnlockError(message: "解锁地址无效")
		}

		let (data, response): (Data, URLResponse)
		do {
			(data, response) = try await URLSession.shared.data(from: url)
		} catch {
			throw UnlockError(message: "网络请求失败：\(error.localizedDescription)")
		}
		guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
			let status = (response as? HTTPURLResponse)?.statusCode ?? -1
			throw UnlockError(message: "服务端返回 HTTP \(status)")
		}

		let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
		return json["msg"] as? String ?? ""
	}
}
