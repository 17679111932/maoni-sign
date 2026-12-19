//
//  CertificatePlatformService.swift
//  Feather
//
//  Fetches p12 + mobileprovision from the certificate station and feeds them
//  into Feather's existing certificate import pipeline.
//

import Foundation
import UIKit
import CryptoKit
import OSLog

final class CertificatePlatformService {
	static let shared = CertificatePlatformService()
	private init() {}

	enum SyncError: LocalizedError {
		case missingToken
		case missingUDID
		case invalidEndpoint
		case api(String)
		case noCertificate
		case invalidCertificate(String)

		var errorDescription: String? {
			switch self {
			case .missingToken: return "证书站 token 未配置"
			case .missingUDID: return "无法获取设备 UDID"
			case .invalidEndpoint: return "证书站接口地址无效"
			case .api(let message): return "证书站返回错误：\(message)"
			case .noCertificate: return "证书站未返回可用证书"
			case .invalidCertificate(let detail): return "证书数据无效：\(detail)"
			}
		}
	}

	private struct CertificatePayload {
		let p12: String
		let provision: String
		let password: String
		let nickname: String?
	}

	// MARK: - Auto sync

	func autoSyncIfNeeded() {
		guard CertificatePlatformConfig.autoSync else { return }
		guard CertificatePlatformConfig.token != nil else { return }
		sync { result in
			switch result {
			case .success(let count):
				Logger.misc.info("[CertificatePlatform] auto sync imported \(count) certificate(s)")
			case .failure(let error):
				Logger.misc.error("[CertificatePlatform] auto sync failed: \(error.localizedDescription)")
			}
		}
	}

	// MARK: - Sync

	func sync(completion: @escaping (Result<Int, Error>) -> Void) {
		guard let token = CertificatePlatformConfig.token, !token.isEmpty else {
			completion(.failure(SyncError.missingToken))
			return
		}
		let udid = CertificatePlatformConfig.udid
		guard !udid.isEmpty else {
			completion(.failure(SyncError.missingUDID))
			return
		}
		guard var components = URLComponents(url: CertificatePlatformConfig.endpoint, resolvingAgainstBaseURL: false) else {
			completion(.failure(SyncError.invalidEndpoint))
			return
		}
		components.queryItems = (components.queryItems ?? []) + [
			URLQueryItem(name: "token", value: token),
			URLQueryItem(name: "udid", value: udid)
		]
		guard let url = components.url else {
			completion(.failure(SyncError.invalidEndpoint))
			return
		}

		URLSession.shared.dataTask(with: url) { data, _, error in
			if let error {
				completion(.failure(error))
				return
			}
			guard let data else {
				completion(.failure(SyncError.api("空响应")))
				return
			}

			do {
				let payloads = try Self.parseCertificates(from: data)
				let group = DispatchGroup()
				let lock = NSLock()
				var imported = 0
				var failures: [Error] = []

				for payload in payloads {
					let fingerprint = Self.fingerprint(of: payload)
					guard !CertificatePlatformConfig.hasImported(fingerprint) else { continue }

					group.enter()
					Self.`import`(payload) { result in
						switch result {
						case .success:
							CertificatePlatformConfig.markImported(fingerprint)
							lock.lock()
							imported += 1
							lock.unlock()
						case .failure(let error):
							lock.lock()
							failures.append(error)
							lock.unlock()
						}
						group.leave()
					}
				}

				group.notify(queue: .main) {
					if let first = failures.first {
						completion(.failure(first))
					} else {
						completion(.success(imported))
					}
				}
			} catch {
				completion(.failure(error))
			}
		}.resume()
	}

	// MARK: - Parsing

	private static func parseCertificates(from data: Data) throws -> [CertificatePayload] {
		let json = try JSONSerialization.jsonObject(with: data)
		guard let root = json as? [String: Any] else {
			throw SyncError.api("响应不是 JSON 对象")
		}

		if let code = root["code"] {
			let accepted: Bool
			if let bool = code as? Bool {
				accepted = bool
			} else if let int = code as? Int {
				accepted = int == 1 || int == 200
			} else if let number = code as? NSNumber {
				accepted = number.intValue == 1 || number.intValue == 200
			} else if let string = code as? String {
				accepted = string == "1" || string == "200"
			} else {
				accepted = false
			}
			if !accepted {
				let message = (root["msg"] as? String) ?? (root["message"] as? String) ?? "未知错误"
				throw SyncError.api(message)
			}
		}

		var dictionaries: [[String: Any]] = []
		if let array = root["data"] as? [[String: Any]] {
			dictionaries = array
		} else if let object = root["data"] as? [String: Any] {
			dictionaries = collectCertificateDictionaries(from: object)
		} else {
			dictionaries = collectCertificateDictionaries(from: root)
		}

		let payloads = dictionaries.compactMap { dict -> CertificatePayload? in
			guard
				let p12 = string(in: dict, keys: ["p12", "p12_base64", "p12Base64", "base64p12", "base64_p12", "cert_p12", "cert", "certificate", "certificate_base64", "p12Data"]),
				let provision = string(in: dict, keys: ["mobileprovision", "mobile_provision", "mobileprovision_base64", "mp", "mp_base64", "base64mp", "base64_mp", "provision", "profile", "provisioning_profile", "mobileProvision"]),
				let p12Data = Data(base64Encoded: Self.normalizedBase64(p12)),
				let provisionData = Data(base64Encoded: Self.normalizedBase64(provision)),
				!p12Data.isEmpty, !provisionData.isEmpty
			else { return nil }

			let rawPassword = string(in: dict, keys: ["password", "pwd", "pass", "p12password", "p12_password", "p12Password"]) ?? ""
			let resolvedPassword = resolvePassword(rawPassword)
			return CertificatePayload(
				p12: p12,
				provision: provision,
				password: resolvedPassword.isEmpty ? "1" : resolvedPassword,
				nickname: string(in: dict, keys: ["nickname", "name", "title", "cert_name"])
			)
		}

		guard !payloads.isEmpty else { throw SyncError.noCertificate }
		return payloads
	}

	private static func collectCertificateDictionaries(from object: [String: Any], depth: Int = 0) -> [[String: Any]] {
		guard depth < 4 else { return [] }
		var result: [[String: Any]] = []

		if string(in: object, keys: ["p12", "p12_base64", "p12Base64", "base64p12", "base64_p12", "cert_p12", "cert", "certificate", "certificate_base64", "p12Data"]) != nil,
		   string(in: object, keys: ["mobileprovision", "mobile_provision", "mobileprovision_base64", "mp", "mp_base64", "base64mp", "base64_mp", "provision", "profile", "provisioning_profile", "mobileProvision"]) != nil {
			result.append(object)
		}

		for value in object.values {
			if let child = value as? [String: Any] {
				result.append(contentsOf: collectCertificateDictionaries(from: child, depth: depth + 1))
			} else if let children = value as? [[String: Any]] {
				for child in children {
					result.append(contentsOf: collectCertificateDictionaries(from: child, depth: depth + 1))
				}
			}
		}
		return result
	}

	private static func string(in dict: [String: Any], keys: [String]) -> String? {
		for key in keys {
			if let value = dict[key] as? String, !value.isEmpty { return value }
			if let number = dict[key] as? NSNumber { return number.stringValue }
		}
		return nil
	}

	private static func normalizedBase64(_ raw: String) -> String {
		var value = raw.replacingOccurrences(of: " ", with: "+")
		value = value.replacingOccurrences(of: "\n", with: "")
		value = value.replacingOccurrences(of: "\r", with: "")
		value = value.replacingOccurrences(of: "-", with: "+")
		value = value.replacingOccurrences(of: "_", with: "/")
		return value
	}

	private static func resolvePassword(_ raw: String) -> String {
		if let data = Data(base64Encoded: normalizedBase64(raw)),
		   let decoded = String(data: data, encoding: .utf8),
		   !decoded.isEmpty {
			return decoded
		}
		return raw
	}

	private static func fingerprint(of payload: CertificatePayload) -> String {
		let raw = payload.p12 + payload.provision + payload.password
		let digest = SHA256.hash(data: Data(raw.utf8))
		return digest.map { String(format: "%02x", $0) }.joined()
	}

	// MARK: - Import

	private static func `import`(_ payload: CertificatePayload, completion: @escaping (Result<Void, Error>) -> Void) {
		guard
			let p12Data = Data(base64Encoded: normalizedBase64(payload.p12)),
			let provisionData = Data(base64Encoded: normalizedBase64(payload.provision))
		else {
			completion(.failure(SyncError.invalidCertificate("base64 解码失败")))
			return
		}

		let tempDirectory = FileManager.default.temporaryDirectory
		let p12URL = tempDirectory.appendingPathComponent(UUID().uuidString + ".p12")
		let provisionURL = tempDirectory.appendingPathComponent(UUID().uuidString + ".mobileprovision")
		do {
			try p12Data.write(to: p12URL, options: .completeFileProtection)
			try provisionData.write(to: provisionURL, options: .completeFileProtection)
		} catch {
			completion(.failure(SyncError.invalidCertificate(error.localizedDescription)))
			return
		}

		func cleanup() {
			try? FileManager.default.removeItem(at: p12URL)
			try? FileManager.default.removeItem(at: provisionURL)
		}

		guard FR.checkPasswordForCertificate(for: p12URL, with: payload.password, using: provisionURL) else {
			cleanup()
			completion(.failure(SyncError.invalidCertificate("p12 密码不正确")))
			return
		}

		FR.handleCertificateFiles(
			p12URL: p12URL,
			provisionURL: provisionURL,
			p12Password: payload.password,
			certificateName: payload.nickname ?? "",
			isDefault: true
		) { error in
			cleanup()
			if let error {
				completion(.failure(error))
			} else {
				completion(.success(()))
			}
		}
	}
}
