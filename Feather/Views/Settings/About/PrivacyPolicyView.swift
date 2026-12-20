//
//  PrivacyPolicyView.swift
//  Feather
//
//  内部使用的隐私政策说明。
//

import SwiftUI
import NimbleViews

struct PrivacyPolicyView: View {
	var body: some View {
		NBList("隐私政策") {
			Section {
				Text("本应用仅供内部使用。我们不会收集、上传或共享你的个人信息、通讯录、照片或设备标识。")
			} header: {
				Text("信息收集")
			}

			Section {
				Text("签名证书、应用文件、下载记录与偏好设置仅保存在你的设备本地。应用切换到后台或重新启动后，这些数据仍保留在本地。")
			} header: {
				Text("本地数据")
			}

			Section {
				Text("签名与安装过程会访问你自行配置的证书服务与软件源地址；这些请求由你主动配置并仅用于完成签名、下载与安装。")
			} header: {
				Text("网络访问")
			}

			Section {
				Text("你可以在「我的 - 重置」中清除本地数据，也可以在「我的 - 清理缓存」中清理临时文件与缓存。")
			} header: {
				Text("数据管理")
			}
		}
	}
}
