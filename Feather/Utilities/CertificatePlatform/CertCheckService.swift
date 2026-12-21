//
//  CertCheckService.swift
//  Feather
//
//  证书权限检测服务：调用与网页版「检测权限」完全相同的后端接口
//  api/cert_check.php?udid=<设备 UDID>，由服务端拉取 p12 / 描述文件并检测权限，
//  App 只负责展示结构化结果（与网页 renderCheck 一致）。
//

import Foundation

// MARK: - Models（与 api/cert_check.php 返回结构一一对应）

struct CertCheckResponse: Decodable {
	let code: Int
	let msg: String?
	let data: CertCheckData?
}

struct CertCheckData: Decodable {
	let cert: CertCheckCert?
	let profile: CertCheckProfile?
	let matching: Bool?
	let permissions: [CertCheckPermission]?
	let allowed_count: Int?
	let devices: [String]?
	let device_count: Int?
	let note: String?
}

struct CertCheckCert: Decodable {
	let name: String?
	let issuer: String?
	let from: String?
	let to: String?
	let status: String?
	let status_ok: Bool?
}

struct CertCheckProfile: Decodable {
	let cert_type: String?
	let developers: [String]?
	let app_name: String?
	let app_id: String?
	let platform: [String]?
	let from: String?
	let expire: String?
	let days_left: Int?
}

struct CertCheckPermission: Decodable {
	let key: String?
	let name: String?
	let allowed: Bool?
}

// MARK: - Service

final class CertCheckService {
	static let shared = CertCheckService()
	private init() {}

	static let defaultEndpoint = "https://sign.mnios.cn/api/cert_check.php"
	private let endpointKey = "Feather.certCheckEndpoint"

	var endpoint: URL {
		let raw = UserDefaults.standard.string(forKey: endpointKey) ?? Self.defaultEndpoint
		return URL(string: raw) ?? URL(string: Self.defaultEndpoint)!
	}

	/// 允许通过 feather://cert-platform-config?check=<url> 覆盖检测接口域名
	func configure(endpoint: String?) {
		guard let endpoint, !endpoint.isEmpty else { return }
		UserDefaults.standard.set(endpoint, forKey: endpointKey)
	}

	enum CheckError: LocalizedError {
		case missingUDID
		case invalidEndpoint
		case api(String)
		case decode

		var errorDescription: String? {
			switch self {
			case .missingUDID: return "无法获取设备 UDID"
			case .invalidEndpoint: return "检测接口地址无效"
			case .api(let message): return message
			case .decode: return "检测结果解析失败"
			}
		}
	}

	/// 调用与网页版完全相同的检测接口。
	/// - Parameter udid: 证书描述文件里绑定的设备 UDID
	func check(udid: String, completion: @escaping (Result<CertCheckData, Error>) -> Void) {
		guard !udid.isEmpty else {
			completion(.failure(CheckError.missingUDID))
			return
		}
		guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
			completion(.failure(CheckError.invalidEndpoint))
			return
		}
		components.queryItems = (components.queryItems ?? []) + [
			URLQueryItem(name: "udid", value: udid)
		]
		guard let url = components.url else {
			completion(.failure(CheckError.invalidEndpoint))
			return
		}

		URLSession.shared.dataTask(with: url) { data, response, error in
			if let error {
				completion(.failure(error))
				return
			}
			guard let data else {
				completion(.failure(CheckError.api("检测服务无响应")))
				return
			}
			do {
				let decoded = try JSONDecoder().decode(CertCheckResponse.self, from: data)
				guard decoded.code == 1 else {
					completion(.failure(CheckError.api(decoded.msg ?? "检测失败，请稍后重试")))
					return
				}
				guard let result = decoded.data else {
					completion(.failure(CheckError.api("检测服务未返回数据")))
					return
				}
				completion(.success(result))
			} catch {
				completion(.failure(CheckError.decode))
			}
		}.resume()
	}
}
