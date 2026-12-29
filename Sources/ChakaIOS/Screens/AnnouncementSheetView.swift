import ChakaIOSKit
import SwiftUI
import WebKit

struct AnnouncementSheetView: View {
    let announcement: AnnouncementInfo
    let appVersion: String
    let locale: ResolvedLocale
    let l10n: L10n
    let onDeepLink: (URL) -> Void
    let onDismiss: () -> Void

    @State private var isLoading = true
    @State private var progress: Double = 0
    @State private var pageTitle = ""
    @State private var loadError: String?
    @State private var reloadTrigger = 0

    private var headerTitle: String {
        if let t = announcement.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return t
        }
        if !pageTitle.isEmpty { return pageTitle }
        return l10n.text(.announcementDefaultTitle)
    }

    var body: some View {
        ZStack {
            ChakaTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(headerTitle)
                        .font(ChakaFont.headline)
                        .foregroundStyle(ChakaTheme.porcelain)
                        .lineLimit(1)
                    Spacer()
                    if let url = announcement.validURL {
                        Button { IOSPlatform.openInSafari(url) } label: {
                            Image(systemName: "safari")
                                .font(.system(size: 16))
                                .foregroundStyle(ChakaTheme.muted)
                                .frame(width: 30, height: 30)
                        }
                        .accessibilityLabel(l10n.text(.openInBrowser))
                    }
                    Button {
                        loadError = nil
                        reloadTrigger += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15))
                            .foregroundStyle(ChakaTheme.muted)
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(l10n.text(.reloadPage))

                    if announcement.dismissible {
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ChakaTheme.muted)
                                .frame(width: 30, height: 30)
                        }
                        .accessibilityLabel(l10n.text(.gotIt))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(ChakaTheme.surface)

                ZStack(alignment: .leading) {
                    Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                    if isLoading && loadError == nil {
                        GeometryReader { geo in
                            Rectangle()
                                .fill(ChakaTheme.cobaltBright)
                                .frame(width: max(20, geo.size.width * min(1, max(0.05, progress))), height: 2)
                        }
                        .frame(height: 2)
                    }
                }

                ZStack {
                    if let url = announcement.validURL {
                        ChakaIOSWebView(
                            url: url,
                            appVersion: appVersion,
                            locale: locale,
                            reloadTrigger: reloadTrigger,
                            isLoading: $isLoading,
                            progress: $progress,
                            pageTitle: $pageTitle,
                            loadError: $loadError,
                            onDeepLink: onDeepLink,
                            onClose: { if announcement.dismissible { onDismiss() } }
                        )
                        .opacity(loadError == nil ? 1 : 0)
                    }
                    if let err = loadError {
                        VStack(spacing: 10) {
                            Text(l10n.text(.failedToLoadPage))
                                .font(ChakaFont.headline)
                                .foregroundStyle(ChakaTheme.porcelain)
                            Text(err)
                                .font(ChakaFont.caption)
                                .foregroundStyle(ChakaTheme.muted)
                                .multilineTextAlignment(.center)
                            Button {
                                loadError = nil
                                reloadTrigger += 1
                            } label: {
                                Text(l10n.text(.retry))
                                    .font(ChakaFont.captionStrong)
                                    .foregroundStyle(ChakaTheme.cobaltBright)
                            }
                        }
                        .padding(24)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ChakaTheme.canvas)

                if announcement.dismissible {
                    Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                    HStack {
                        Spacer()
                        Button(action: onDismiss) {
                            Text(l10n.text(.gotIt))
                                .font(ChakaFont.bodyStrong)
                                .foregroundStyle(ChakaTheme.porcelain)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.cobalt))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(ChakaTheme.surface)
                }
            }
        }
        .interactiveDismissDisabled(!announcement.dismissible)
    }
}

private final class WeakMessageProxy: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(controller, didReceive: message)
    }
}

private struct ChakaIOSWebView: UIViewRepresentable {
    let url: URL
    let appVersion: String
    let locale: ResolvedLocale
    let reloadTrigger: Int
    @Binding var isLoading: Bool
    @Binding var progress: Double
    @Binding var pageTitle: String
    @Binding var loadError: String?
    let onDeepLink: (URL) -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.applicationNameForUserAgent = "Chaka/\(appVersion)"

        let bridgeJS = """
        (function() {
          try {
            if (!document.querySelector('meta[name="color-scheme"]')) {
              var meta = document.createElement('meta');
              meta.name = 'color-scheme';
              meta.content = 'dark';
              (document.head || document.documentElement).appendChild(meta);
            }
            var root = document.documentElement.style;
            root.setProperty('--chaka-canvas', '#0E1320');
            root.setProperty('--chaka-surface', '#161D2E');
            root.setProperty('--chaka-text', '#F4F7FC');
            root.setProperty('--chaka-muted', '#ABB7CD');
            root.setProperty('--chaka-accent', '#4E77CE');
            window.chaka = Object.freeze({
              version: \(jsonString(appVersion)),
              locale: \(jsonString(locale.rawValue)),
              close: function() {
                window.webkit.messageHandlers.chakaBridge.postMessage({ action: 'close' });
              },
              openExternal: function(url) {
                window.webkit.messageHandlers.chakaBridge.postMessage({ action: 'openExternal', url: String(url || '') });
              }
            });
          } catch (e) {}
        })();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        config.userContentController.add(WeakMessageProxy(delegate: context.coordinator), name: "chakaBridge")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0x0E / 255.0, green: 0x13 / 255.0, blue: 0x20 / 255.0, alpha: 1.0)
        webView.scrollView.backgroundColor = webView.backgroundColor

        context.coordinator.attachObservers(to: webView)
        context.coordinator.load(url: url, in: webView, locale: locale)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            loadError = nil
            context.coordinator.load(url: url, in: webView, locale: locale)
        } else if context.coordinator.loadedURL != url {
            context.coordinator.load(url: url, in: webView, locale: locale)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "chakaBridge")
        coordinator.detachObservers()
    }

    private func jsonString(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let s = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return s
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: ChakaIOSWebView
        var loadedURL: URL?
        var lastReloadTrigger: Int
        private var progressObs: NSKeyValueObservation?
        private var loadingObs: NSKeyValueObservation?
        private var titleObs: NSKeyValueObservation?

        init(parent: ChakaIOSWebView) {
            self.parent = parent
            self.lastReloadTrigger = parent.reloadTrigger
        }

        func attachObservers(to webView: WKWebView) {
            progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.parent.progress = wv.estimatedProgress }
            }
            loadingObs = webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.parent.isLoading = wv.isLoading }
            }
            titleObs = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    if let t = wv.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                        self?.parent.pageTitle = t
                    }
                }
            }
        }

        func detachObservers() {
            progressObs?.invalidate()
            loadingObs?.invalidate()
            titleObs?.invalidate()
            progressObs = nil
            loadingObs = nil
            titleObs = nil
        }

        func load(url: URL, in webView: WKWebView, locale: ResolvedLocale) {
            loadedURL = url
            var req = URLRequest(url: url)
            req.setValue(locale.rawValue, forHTTPHeaderField: "Accept-Language")
            webView.load(req)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "chakaBridge",
                  let body = message.body as? [String: Any],
                  let action = body["action"] as? String else {
                return
            }
            DispatchQueue.main.async {
                switch action {
                case "close":
                    self.parent.onClose()
                case "openExternal":
                    if let raw = body["url"] as? String {
                        IOSPlatform.openInSafari(raw)
                    }
                default:
                    break
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let target = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            let scheme = target.scheme?.lowercased() ?? ""
            if scheme == "chaka" || scheme == "asumi" {
                DispatchQueue.main.async { self.parent.onDeepLink(target) }
                decisionHandler(.cancel)
                return
            }
            if scheme == "about" {
                decisionHandler(.allow)
                return
            }
            if scheme != "https" {
                decisionHandler(.cancel)
                return
            }
            let currentHost = loadedURL?.host?.lowercased()
            if navigationAction.navigationType == .linkActivated,
               (navigationAction.targetFrame == nil || target.host?.lowercased() != currentHost) {
                DispatchQueue.main.async { IOSPlatform.openInSafari(target) }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let target = navigationAction.request.url, target.scheme?.lowercased() == "https" {
                DispatchQueue.main.async { IOSPlatform.openInSafari(target) }
            }
            return nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            DispatchQueue.main.async { self.parent.loadError = error.localizedDescription }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            DispatchQueue.main.async { self.parent.loadError = error.localizedDescription }
        }
    }
}
