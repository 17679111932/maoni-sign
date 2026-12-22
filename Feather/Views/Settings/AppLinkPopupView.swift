//
//  AppLinkPopupView.swift
//  猫腻签
//
//  App「我的」页快捷入口中「弹窗」类型的居中弹窗：
//  显示后台配置的文字内容；若未填文字但填了网址，则在弹窗内加载网页。
//

import SwiftUI
import WebKit

struct AppLinkPopupView: View {
	let link: AppConfigLink
	let onDismiss: () -> Void

	private var hasContent: Bool { !link.popupContent.isEmpty }
	private var webURL: URL? { link.safeURL }

	var body: some View {
		ZStack {
			Color.black.opacity(0.45)
				.ignoresSafeArea()
				.onTapGesture { onDismiss() }

			VStack(spacing: 0) {
				HStack(spacing: 10) {
					Image(systemName: "doc.text")
						.font(.headline)
						.foregroundStyle(Color.accentColor)
					Text(link.title)
						.font(.headline)
						.foregroundStyle(.primary)
						.lineLimit(1)
					Spacer()
					Button {
						onDismiss()
					} label: {
						Image(systemName: "xmark.circle.fill")
							.font(.title3)
							.foregroundStyle(.secondary)
					}
					.accessibilityLabel("关闭")
				}
				.padding(.horizontal, 18)
				.padding(.vertical, 14)

				Divider()

				VStack(spacing: 0) {
					if hasContent {
						ScrollView {
							Text(link.popupContent)
								.font(.body)
								.foregroundStyle(.primary)
								.frame(maxWidth: .infinity, alignment: .leading)
								.padding(.horizontal, 18)
								.padding(.vertical, 14)
						}
						.frame(maxHeight: 320)
					}
					if let url = webURL {
						if hasContent {
							Button {
								UIApplication.shared.open(url, options: [:])
							} label: {
								HStack {
									Image(systemName: "safari")
									Text("打开网页")
								}
								.font(.subheadline.weight(.medium))
								.foregroundStyle(Color.accentColor)
								.frame(maxWidth: .infinity)
								.padding(.vertical, 10)
							}
							.padding(.horizontal, 18)
							Divider()
						} else {
							AppLinkWebView(url: url)
								.frame(height: 420)
						}
					}
				}

				Divider()
				Button {
					onDismiss()
				} label: {
					Text("我知道了")
						.font(.body.weight(.medium))
						.foregroundStyle(Color.accentColor)
						.frame(maxWidth: .infinity)
						.padding(.vertical, 12)
				}
			}
			.frame(maxWidth: 340)
			.background(
				RoundedRectangle(cornerRadius: 18, style: .continuous)
					.fill(Color(.systemBackground))
					.shadow(color: Color.black.opacity(0.18), radius: 24, x: 0, y: 8)
			)
			.padding(.horizontal, 24)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

private struct AppLinkWebView: UIViewRepresentable {
	let url: URL

	func makeUIView(context: Context) -> WKWebView {
		let webView = WKWebView(frame: .zero)
		webView.load(URLRequest(url: url))
		return webView
	}

	func updateUIView(_ uiView: WKWebView, context: Context) {}
}
