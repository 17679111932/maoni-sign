//
//  OTAUploader.swift
//  Feather
//
//  服务端 OTA 分发：把设备本地签名后的 IPA 上传到 sign.mnios.cn，
//  由服务端托管并生成 itms-services plist，返回系统可打开的安装链接。
//

import Foundation
import UIKit.UIApplication

final class OTAUploader {
	static let shared = OTAUploader()

	// 服务端 OTA 接口地址。可用 UserDefaults 覆盖，便于换域名。
	private static let _defaultEndpoint = "https://sign.mnios.cn/api/ota.php"
	private var endpoint: String {
		UserDefaults.standard.string(forKey: "Feather.otaEndpoint") ?? Self._defaultEndpoint
	}

	struct OTAError: LocalizedError {
		let message: String
		var errorDescription: String? { message }
	}

	struct OTAResult {
		let installURL: URL
		let plistURL: String
		let ipaURL: String
	}

	/// 上传已签名 IPA，返回 itms-services 安装链接。
	/// - Parameters:
	///   - ipaURL: 本地已签名 IPA 路径
	///   - bundleID: 应用 Bundle Identifier
	///   - appName: 应用名称
	///   - version: 版本号
	///   - progress: 上传进度回调 0~1
	func upload(
		ipaURL: URL,
		bundleID: String,
		appName: String,
		version: String,
		progress: ((Double) -> Void)? = nil
	) async throws -> OTAResult {
		guard let url = URL(string: endpoint) else {
			throw OTAError(message: "OTA 接口地址无效")
		}

		let boundary = "FeatherOTA\(UUID().uuidString)"
		var request = URLRequest(url: url)
		request.httpMethod = "POST"
		request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

		let bodyFile = FileManager.default.temporaryDirectory
			.appendingPathComponent("ota_body_\(UUID().uuidString)")

		do {
			try Self._buildMultipartBody(
				at: bodyFile,
				boundary: boundary,
				ipaURL: ipaURL,
				fields: [
					"bundle_id": bundleID,
					"app_name": appName,
					"version": version,
				]
			)
		} catch {
			throw OTAError(message: "构造上传数据失败：\(error.localizedDescription)")
		}
		defer { try? FileManager.default.removeItem(at: bodyFile) }

		let (data, response): (Data, URLResponse)
		do {
			(data, response) = try await URLSession.shared.upload(for: request, fromFile: bodyFile)
		} catch {
			throw OTAError(message: "上传失败：\(error.localizedDescription)")
		}

		progress?(1.0)

		guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
			let code = (response as? HTTPURLResponse)?.statusCode ?? -1
			throw OTAError(message: "服务端返回 HTTP \(code)")
		}

		let json: [String: Any]
		do {
			json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
		} catch {
			throw OTAError(message: "服务端响应解析失败")
		}

		guard let code = json["code"] as? Int, code == 1 else {
			let msg = json["msg"] as? String ?? "未知错误"
			throw OTAError(message: "服务端错误：\(msg)")
		}
		guard let payload = json["data"] as? [String: Any],
		      let install = payload["install_url"] as? String,
		      let installURL = URL(string: install) else {
			throw OTAError(message: "服务端未返回安装链接")
		}

		return OTAResult(
			installURL: installURL,
			plistURL: payload["plist_url"] as? String ?? "",
			ipaURL: payload["ipa_url"] as? String ?? ""
		)
	}

	/// 用流式写文件的方式拼 multipart body，避免把整个 IPA 读进内存。
	private static func _buildMultipartBody(
		at dest: URL,
		boundary: String,
		ipaURL: URL,
		fields: [String: String]
	) throws {
		FileManager.default.createFile(atPath: dest.path, contents: nil)
		let writer = try FileHandle(forWritingTo: dest)
		defer { try? writer.close() }

		func write(_ string: String) throws {
			guard let data = string.data(using: .utf8) else { return }
			try writer.write(contentsOf: data)
		}

		for (key, value) in fields {
			try write("--\(boundary)\r\n")
			try write("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n")
			try write("\(value)\r\n")
		}

		try write("--\(boundary)\r\n")
		try write("Content-Disposition: form-data; name=\"ipa\"; filename=\"app.ipa\"\r\n")
		try write("Content-Type: application/octet-stream\r\n\r\n")

		let reader = try FileHandle(forReadingFrom: ipaURL)
		defer { try? reader.close() }
		while true {
			let chunk = try reader.read(upToCount: 1024 * 1024) ?? Data()
			if chunk.isEmpty { break }
			try writer.write(contentsOf: chunk)
		}

		try write("\r\n--\(boundary)--\r\n")
	}

	/// 在系统 Safari 中打开 itms-services 链接，触发标准 OTA 安装。
	@MainActor
	static func openInstallURL(_ url: URL) {
		UIApplication.shared.open(url, options: [:], completionHandler: nil)
	}
}
