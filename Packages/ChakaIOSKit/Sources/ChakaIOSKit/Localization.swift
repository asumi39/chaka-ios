import Foundation

/// Resolved UI locale supported across Chaka clients.
public enum ResolvedLocale: String, CaseIterable, Sendable {
    case en
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
}

/// User-selectable language preference (persisted locally).
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"

    public var id: String { rawValue }

    public func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLocale {
        switch self {
        case .en: return .en
        case .zhHans: return .zhHans
        case .zhHant: return .zhHant
        case .system:
            for raw in preferredLanguages {
                let tag = raw.lowercased().replacingOccurrences(of: "_", with: "-")
                if tag.hasPrefix("zh-hant")
                    || tag.hasPrefix("zh-tw")
                    || tag.hasPrefix("zh-hk")
                    || tag.hasPrefix("zh-mo") {
                    return .zhHant
                }
                if tag == "zh" || tag.hasPrefix("zh-hans") || tag.hasPrefix("zh-cn") || tag.hasPrefix("zh-sg") || tag.hasPrefix("zh-") {
                    return .zhHans
                }
                if tag == "en" || tag.hasPrefix("en-") {
                    return .en
                }
            }
            return .en
        }
    }

    public func nativeLabel(in locale: ResolvedLocale) -> String {
        switch self {
        case .system: return L10n(locale: locale).text(.langFollowSystem)
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        }
    }
}

/// Trilingual iOS localization table with complete key-set parity verified by `LocalizationTests`.
public struct L10n: Sendable {
    public let locale: ResolvedLocale

    public init(locale: ResolvedLocale) {
        self.locale = locale
    }

    public enum Key: String, CaseIterable, Sendable {
        case connect, disconnect, connected, disconnected, connecting, offline, protected, waitingForService
        case tapToConnect, retry, cancel, add, done, removeEllipsis, remove, enable, off, timeout, unknown, unlimited
        case settings, startingChaka, couldNotReachService
        case refreshUsage, thisMonth, expiresPrefix, peakPrefix, noUsageYet, noData
        case tailnet, tailnetNoneConnected, addTailnetTitle, tailnetOAuthSubtitle
        case authorizeInBrowser, copyIPFormat, removeTailnetConfirmTitle, removeTailnetConfirmBody
        case fieldName, fieldNameOptionalPlaceholder, fieldHostname, fieldHostnamePlaceholder, fieldAuthKey
        case fieldAuthKeyPlaceholder, fieldExitNode, fieldExitNodePlaceholder, acceptSubnetRoutes, advancedOptions
        case signInWithTailscale, waitingForTailscaleSignIn, waitingForTailscaleSignInBody, openBrowser, copyLink
        case copied, cancelSignIn, tailnetNameRequiredForKey
        case lines, ping, noLinesAvailable, refreshToSyncLines, enhancedEncryption, encrypted, copyLineName
        case dismissError, smart, global, vpn, allAppRouting, active, ready
        case vpnPermissionRequired, vpnSettings, simulatorVpnUnsupported
        case signInSubtitle, signInFieldLabel, signInPlaceholder, paste, continueAction, signInInviteHint
        case language, langFollowSystem, connectionCheck, check, checkFailed, direct, copyIP
        case account, signedOut, signOutEllipsis, signOut, service, details, core, mode, protocolLabel
        case signOutConfirmTitle, signOutConfirmBody
        case softwareUpdate, updateAvailableTitle, updateRequiredTitle, updateRequiredBody, openUpdatePage, dismiss
        case checkForUpdates, checking, upToDate, updateAvailableBadge, updateRequiredBadge, updateNotConfigured
        case autoCheckUpdates
        case connectOnDemand, connectOnDemandSubtitle
        case autoSync, syncEveryHours, syncEveryMinutes
        case settingsTabGeneral, settingsTabNetwork, settingsTabUpdates, settingsTabAccount
        case manageTailnets, tailnetEmptySettings, releaseNotes, copyInfo, openSignIn, signedOutSettingsPrompt
        case appVersionLabel, clearInput, startupSection
        case announcementDefaultTitle, gotIt, openInBrowser, reloadPage, failedToLoadPage
        case debugConsoleTitle, debugLive, debugPaused, debugPause, debugResume, debugClear
        case debugCopyLogs, debugCopied, debugSearchPlaceholder, debugAllLevels, debugAllSources
        case debugLogLevel, debugNoLogs
        case regionUSDirect, regionJPDirect, regionJPResidential, regionCFRelay, regionOther
        case tagRelay, tagResidential
    }

    public func text(_ key: Key) -> String {
        Self.table(for: locale)[key] ?? Self.enTable[key] ?? key.rawValue
    }

    public func format(_ key: Key, _ args: String...) -> String {
        var result = text(key)
        for arg in args {
            if let range = result.range(of: "%@") {
                result.replaceSubrange(range, with: arg)
            }
        }
        return result
    }

    public func groupLabel(id: String, fallback: String) -> String {
        switch id {
        case "us_direct": return text(.regionUSDirect)
        case "jp_direct": return text(.regionJPDirect)
        case "jp_residential": return text(.regionJPResidential)
        case "cf_relay": return text(.regionCFRelay)
        case "other": return text(.regionOther)
        default: return fallback
        }
    }

    public func compactTag(_ raw: String?) -> String? {
        switch raw?.lowercased() {
        case nil: return nil
        case "relay": return text(.tagRelay)
        case "residential": return text(.tagResidential)
        default: return raw
        }
    }

    public static func table(for locale: ResolvedLocale) -> [Key: String] {
        switch locale {
        case .en: return enTable
        case .zhHans: return zhHansTable
        case .zhHant: return zhHantTable
        }
    }

    public static let enTable: [Key: String] = [
        .connect: "Connect",
        .disconnect: "Disconnect",
        .connected: "Connected",
        .disconnected: "Disconnected",
        .connecting: "Connecting",
        .offline: "Offline",
        .protected: "Protected",
        .waitingForService: "Waiting for service",
        .tapToConnect: "Tap to connect",
        .retry: "Retry",
        .cancel: "Cancel",
        .add: "Add",
        .done: "Done",
        .removeEllipsis: "Remove...",
        .remove: "Remove",
        .enable: "Enable",
        .off: "Off",
        .timeout: "Timeout",
        .unknown: "Unknown",
        .unlimited: "Unlimited",
        .settings: "Settings",
        .startingChaka: "Starting Chaka",
        .couldNotReachService: "Could not start core service",
        .refreshUsage: "Refresh usage",
        .thisMonth: "This month",
        .expiresPrefix: "Expires %@",
        .peakPrefix: "Peak %@",
        .noUsageYet: "No usage yet",
        .noData: "No data",
        .tailnet: "Tailnet",
        .tailnetNoneConnected: "None connected",
        .addTailnetTitle: "Add Tailnet",
        .tailnetOAuthSubtitle: "Sign in with your official Tailscale account in the browser.",
        .authorizeInBrowser: "Authorize in Browser",
        .copyIPFormat: "Copy IP (%@)",
        .removeTailnetConfirmTitle: "Remove \"%@\"?",
        .removeTailnetConfirmBody: "This removes the saved tailnet configuration from Chaka.",
        .fieldName: "Name",
        .fieldNameOptionalPlaceholder: "Personal or Work (optional)",
        .fieldHostname: "Hostname",
        .fieldHostnamePlaceholder: "chaka-ios (optional)",
        .fieldAuthKey: "Auth key",
        .fieldAuthKeyPlaceholder: "tskey-auth-... (optional)",
        .fieldExitNode: "Exit node",
        .fieldExitNodePlaceholder: "IP or node name (optional)",
        .acceptSubnetRoutes: "Accept subnet routes",
        .advancedOptions: "Advanced",
        .signInWithTailscale: "Sign in with Tailscale",
        .waitingForTailscaleSignIn: "Waiting for Tailscale sign-in...",
        .waitingForTailscaleSignInBody: "Finish signing in using your browser. Chaka will connect automatically.",
        .openBrowser: "Open Browser",
        .copyLink: "Copy Link",
        .copied: "Copied",
        .cancelSignIn: "Cancel Sign-In",
        .tailnetNameRequiredForKey: "Enter a name when using an auth key.",
        .lines: "Lines",
        .ping: "Ping",
        .noLinesAvailable: "No lines available",
        .refreshToSyncLines: "Refresh your account to sync available lines.",
        .enhancedEncryption: "Enhanced encryption",
        .encrypted: "Encrypted",
        .copyLineName: "Copy Line Name",
        .dismissError: "Dismiss error",
        .smart: "Smart",
        .global: "Global",
        .vpn: "VPN",
        .allAppRouting: "All-app routing",
        .active: "Active",
        .ready: "Ready",
        .vpnPermissionRequired: "VPN permission is required to connect.",
        .vpnSettings: "VPN Settings",
        .simulatorVpnUnsupported: "Packet Tunnel VPN requires a signed physical iOS device.",
        .signInSubtitle: "Paste your personal link to sign in",
        .signInFieldLabel: "Access link",
        .signInPlaceholder: "https://.../sub/...",
        .paste: "Paste",
        .continueAction: "Continue",
        .signInInviteHint: "Or open your invite page for one-click sign-in.",
        .language: "Language",
        .langFollowSystem: "Follow System",
        .connectionCheck: "Connection check",
        .check: "Check",
        .checkFailed: "Check failed",
        .direct: "Direct",
        .copyIP: "Copy IP address",
        .account: "Account",
        .signedOut: "Signed out",
        .signOutEllipsis: "Sign Out...",
        .signOut: "Sign Out",
        .service: "Service",
        .details: "Details",
        .core: "Core",
        .mode: "Mode",
        .protocolLabel: "Protocol",
        .signOutConfirmTitle: "Sign out of %@?",
        .signOutConfirmBody: "You will need your personal access pass to sign back in.",
        .softwareUpdate: "Software update",
        .updateAvailableTitle: "Update available (%@)",
        .updateRequiredTitle: "Update required (%@+)",
        .updateRequiredBody: "Please install the latest version to keep using Chaka.",
        .openUpdatePage: "Open Update",
        .dismiss: "Dismiss",
        .checkForUpdates: "Check",
        .checking: "Checking...",
        .upToDate: "Up to date",
        .updateAvailableBadge: "%@ available",
        .updateRequiredBadge: "Requires %@+",
        .updateNotConfigured: "No update source configured",
        .autoCheckUpdates: "Check automatically",
        .connectOnDemand: "Connect on Demand",
        .connectOnDemandSubtitle: "Automatically reconnect VPN when network activity occurs",
        .autoSync: "Auto-sync",
        .syncEveryHours: "Every %@h",
        .syncEveryMinutes: "Every %@m",
        .settingsTabGeneral: "General",
        .settingsTabNetwork: "Network",
        .settingsTabUpdates: "Updates",
        .settingsTabAccount: "Account",
        .manageTailnets: "Manage Tailnets",
        .tailnetEmptySettings: "No Tailnets configured yet.",
        .releaseNotes: "Release notes",
        .copyInfo: "Copy info",
        .openSignIn: "Open Sign In",
        .signedOutSettingsPrompt: "Sign in with your personal access link to sync lines and usage.",
        .appVersionLabel: "App",
        .clearInput: "Clear",
        .startupSection: "Startup",
        .announcementDefaultTitle: "Notice",
        .gotIt: "Got it",
        .openInBrowser: "Open in Browser",
        .reloadPage: "Reload",
        .failedToLoadPage: "Unable to load page",
        .debugConsoleTitle: "Debug Console",
        .debugLive: "Live",
        .debugPaused: "Paused",
        .debugPause: "Pause",
        .debugResume: "Resume",
        .debugClear: "Clear",
        .debugCopyLogs: "Copy",
        .debugCopied: "Copied",
        .debugSearchPlaceholder: "Filter logs…",
        .debugAllLevels: "All",
        .debugAllSources: "All sources",
        .debugLogLevel: "Core level",
        .debugNoLogs: "No log entries yet",
        .regionUSDirect: "United States",
        .regionJPDirect: "Japan",
        .regionJPResidential: "Japan Residential",
        .regionCFRelay: "CDN Relay",
        .regionOther: "Other",
        .tagRelay: "Relay",
        .tagResidential: "Residential",
    ]

    public static let zhHansTable: [Key: String] = [
        .connect: "连接",
        .disconnect: "断开",
        .connected: "已连接",
        .disconnected: "未连接",
        .connecting: "正在连接",
        .offline: "离线",
        .protected: "已保护",
        .waitingForService: "正在等待服务",
        .tapToConnect: "点击连接",
        .retry: "重试",
        .cancel: "取消",
        .add: "添加",
        .done: "完成",
        .removeEllipsis: "移除...",
        .remove: "移除",
        .enable: "启用",
        .off: "关闭",
        .timeout: "超时",
        .unknown: "未知",
        .unlimited: "不限额",
        .settings: "设置",
        .startingChaka: "正在启动 Chaka",
        .couldNotReachService: "无法启动核心服务",
        .refreshUsage: "刷新用量",
        .thisMonth: "本月",
        .expiresPrefix: "到期 %@",
        .peakPrefix: "峰值 %@",
        .noUsageYet: "暂无用量",
        .noData: "暂无数据",
        .tailnet: "Tailnet",
        .tailnetNoneConnected: "未连接",
        .addTailnetTitle: "添加 Tailnet",
        .tailnetOAuthSubtitle: "在浏览器中登录官方 Tailscale 账号。",
        .authorizeInBrowser: "在浏览器中授权",
        .copyIPFormat: "复制 IP (%@)",
        .removeTailnetConfirmTitle: "移除「%@」？",
        .removeTailnetConfirmBody: "这将从 Chaka 中删除已保存的 Tailnet 配置。",
        .fieldName: "名称",
        .fieldNameOptionalPlaceholder: "个人或工作（可选）",
        .fieldHostname: "主机名",
        .fieldHostnamePlaceholder: "chaka-ios（可选）",
        .fieldAuthKey: "授权密钥",
        .fieldAuthKeyPlaceholder: "tskey-auth-...（可选）",
        .fieldExitNode: "出口节点",
        .fieldExitNodePlaceholder: "IP 或节点名（可选）",
        .acceptSubnetRoutes: "接收子网路由",
        .advancedOptions: "高级选项",
        .signInWithTailscale: "使用 Tailscale 登录",
        .waitingForTailscaleSignIn: "正在等待 Tailscale 登录...",
        .waitingForTailscaleSignInBody: "请在浏览器中完成授权，Chaka 会自动连接。",
        .openBrowser: "打开浏览器",
        .copyLink: "复制链接",
        .copied: "已复制",
        .cancelSignIn: "取消登录",
        .tailnetNameRequiredForKey: "使用授权密钥时请填写名称。",
        .lines: "线路",
        .ping: "测速",
        .noLinesAvailable: "暂无可用线路",
        .refreshToSyncLines: "请刷新账号以同步可用线路。",
        .enhancedEncryption: "增强加密",
        .encrypted: "已加密",
        .copyLineName: "复制线路名称",
        .dismissError: "关闭错误提示",
        .smart: "智能",
        .global: "全局",
        .vpn: "VPN",
        .allAppRouting: "全局应用接管",
        .active: "已启用",
        .ready: "就绪",
        .vpnPermissionRequired: "需要授予 VPN 权限才能连接。",
        .vpnSettings: "系统设置",
        .simulatorVpnUnsupported: "Packet Tunnel VPN 需要在已签名的 iOS 真机上运行。",
        .signInSubtitle: "粘贴你的专属链接以登录",
        .signInFieldLabel: "专属链接",
        .signInPlaceholder: "https://.../sub/...",
        .paste: "粘贴",
        .continueAction: "继续",
        .signInInviteHint: "或在邀请页点击一键登录即可自动绑定。",
        .language: "语言",
        .langFollowSystem: "跟随系统",
        .connectionCheck: "连通性检测",
        .check: "检测",
        .checkFailed: "检测失败",
        .direct: "直连",
        .copyIP: "复制 IP 地址",
        .account: "账号",
        .signedOut: "未登录",
        .signOutEllipsis: "退出登录...",
        .signOut: "退出登录",
        .service: "服务",
        .details: "详情",
        .core: "内核",
        .mode: "模式",
        .protocolLabel: "协议",
        .signOutConfirmTitle: "退出账号 %@？",
        .signOutConfirmBody: "重新登录需要你的专属访问凭证。",
        .softwareUpdate: "软件更新",
        .updateAvailableTitle: "发现新版本 (%@)",
        .updateRequiredTitle: "需要更新 (%@ 及以上)",
        .updateRequiredBody: "请更新至最新版本以继续使用 Chaka。",
        .openUpdatePage: "前往更新",
        .dismiss: "忽略",
        .checkForUpdates: "检查",
        .checking: "检查中...",
        .upToDate: "已是最新",
        .updateAvailableBadge: "可更新至 %@",
        .updateRequiredBadge: "最低要求 %@",
        .updateNotConfigured: "未配置更新源",
        .autoCheckUpdates: "自动检查更新",
        .connectOnDemand: "按需自动连接",
        .connectOnDemandSubtitle: "产生网络请求时自动恢复 VPN 连接",
        .autoSync: "定时同步",
        .syncEveryHours: "每 %@ 小时",
        .syncEveryMinutes: "每 %@ 分钟",
        .settingsTabGeneral: "通用",
        .settingsTabNetwork: "网络",
        .settingsTabUpdates: "更新",
        .settingsTabAccount: "账号",
        .manageTailnets: "管理 Tailnet",
        .tailnetEmptySettings: "尚未添加任何 Tailnet。",
        .releaseNotes: "更新说明",
        .copyInfo: "复制信息",
        .openSignIn: "前往登录",
        .signedOutSettingsPrompt: "使用专属访问链接登录后即可同步线路与用量。",
        .appVersionLabel: "客户端",
        .clearInput: "清空",
        .startupSection: "启动",
        .announcementDefaultTitle: "公告",
        .gotIt: "知道了",
        .openInBrowser: "在浏览器中打开",
        .reloadPage: "重新加载",
        .failedToLoadPage: "页面加载失败",
        .debugConsoleTitle: "除错控制台",
        .debugLive: "实时",
        .debugPaused: "已暂停",
        .debugPause: "暂停",
        .debugResume: "继续",
        .debugClear: "清空",
        .debugCopyLogs: "复制",
        .debugCopied: "已复制",
        .debugSearchPlaceholder: "筛选日志…",
        .debugAllLevels: "全部",
        .debugAllSources: "全部来源",
        .debugLogLevel: "内核级别",
        .debugNoLogs: "暂无日志记录",
        .regionUSDirect: "美国",
        .regionJPDirect: "日本",
        .regionJPResidential: "日本家宽",
        .regionCFRelay: "CDN 中转",
        .regionOther: "其他",
        .tagRelay: "中转",
        .tagResidential: "家宽",
    ]

    public static let zhHantTable: [Key: String] = [
        .connect: "連線",
        .disconnect: "中斷",
        .connected: "已連線",
        .disconnected: "未連線",
        .connecting: "正在連線",
        .offline: "離線",
        .protected: "已保護",
        .waitingForService: "正在等待服務",
        .tapToConnect: "點擊連線",
        .retry: "重試",
        .cancel: "取消",
        .add: "新增",
        .done: "完成",
        .removeEllipsis: "移除...",
        .remove: "移除",
        .enable: "啟用",
        .off: "關閉",
        .timeout: "逾時",
        .unknown: "未知",
        .unlimited: "無限額",
        .settings: "設定",
        .startingChaka: "正在啟動 Chaka",
        .couldNotReachService: "無法啟動核心服務",
        .refreshUsage: "重新整理用量",
        .thisMonth: "本月",
        .expiresPrefix: "到期 %@",
        .peakPrefix: "峰值 %@",
        .noUsageYet: "暫無用量",
        .noData: "暫無資料",
        .tailnet: "Tailnet",
        .tailnetNoneConnected: "未連線",
        .addTailnetTitle: "新增 Tailnet",
        .tailnetOAuthSubtitle: "在瀏覽器中登入官方 Tailscale 帳號。",
        .authorizeInBrowser: "在瀏覽器中授權",
        .copyIPFormat: "複製 IP (%@)",
        .removeTailnetConfirmTitle: "移除「%@」？",
        .removeTailnetConfirmBody: "這將從 Chaka 中刪除已儲存的 Tailnet 設定。",
        .fieldName: "名稱",
        .fieldNameOptionalPlaceholder: "個人或工作（選填）",
        .fieldHostname: "主機名稱",
        .fieldHostnamePlaceholder: "chaka-ios（選填）",
        .fieldAuthKey: "授權金鑰",
        .fieldAuthKeyPlaceholder: "tskey-auth-...（選填）",
        .fieldExitNode: "出口節點",
        .fieldExitNodePlaceholder: "IP 或節點名稱（選填）",
        .acceptSubnetRoutes: "接受子網路路由",
        .advancedOptions: "進階選項",
        .signInWithTailscale: "使用 Tailscale 登入",
        .waitingForTailscaleSignIn: "正在等待 Tailscale 登入...",
        .waitingForTailscaleSignInBody: "請在瀏覽器中完成授權，Chaka 會自動連線。",
        .openBrowser: "開啟瀏覽器",
        .copyLink: "複製連結",
        .copied: "已複製",
        .cancelSignIn: "取消登入",
        .tailnetNameRequiredForKey: "使用授權金鑰時請填寫名稱。",
        .lines: "線路",
        .ping: "測速",
        .noLinesAvailable: "暫無可用線路",
        .refreshToSyncLines: "請重新整理帳號以同步可用線路。",
        .enhancedEncryption: "增強加密",
        .encrypted: "已加密",
        .copyLineName: "複製線路名稱",
        .dismissError: "關閉錯誤提示",
        .smart: "智慧",
        .global: "全域",
        .vpn: "VPN",
        .allAppRouting: "全域應用接管",
        .active: "已啟用",
        .ready: "就緒",
        .vpnPermissionRequired: "需要授予 VPN 權限才能連線。",
        .vpnSettings: "系統設定",
        .simulatorVpnUnsupported: "Packet Tunnel VPN 需要在已簽名的 iOS 實機上執行。",
        .signInSubtitle: "貼上你的專屬連結以登入",
        .signInFieldLabel: "專屬連結",
        .signInPlaceholder: "https://.../sub/...",
        .paste: "貼上",
        .continueAction: "繼續",
        .signInInviteHint: "或在邀請頁點擊一鍵登入即可自動綁定。",
        .language: "語言",
        .langFollowSystem: "跟隨系統",
        .connectionCheck: "連線檢測",
        .check: "檢測",
        .checkFailed: "檢測失敗",
        .direct: "直連",
        .copyIP: "複製 IP 位址",
        .account: "帳號",
        .signedOut: "未登入",
        .signOutEllipsis: "登出...",
        .signOut: "登出",
        .service: "服務",
        .details: "詳情",
        .core: "核心",
        .mode: "模式",
        .protocolLabel: "協定",
        .signOutConfirmTitle: "登出帳號 %@？",
        .signOutConfirmBody: "重新登入需要你的專屬存取憑證。",
        .softwareUpdate: "軟體更新",
        .updateAvailableTitle: "發現新版本 (%@)",
        .updateRequiredTitle: "需要更新 (%@ 以上)",
        .updateRequiredBody: "請更新至最新版本以繼續使用 Chaka。",
        .openUpdatePage: "前往更新",
        .dismiss: "忽略",
        .checkForUpdates: "檢查",
        .checking: "檢查中...",
        .upToDate: "已是最新",
        .updateAvailableBadge: "可更新至 %@",
        .updateRequiredBadge: "最低要求 %@",
        .updateNotConfigured: "未設定更新來源",
        .autoCheckUpdates: "自動檢查更新",
        .connectOnDemand: "按需自動連線",
        .connectOnDemandSubtitle: "產生網路請求時自動恢復 VPN 連線",
        .autoSync: "定時同步",
        .syncEveryHours: "每 %@ 小時",
        .syncEveryMinutes: "每 %@ 分鐘",
        .settingsTabGeneral: "一般",
        .settingsTabNetwork: "網路",
        .settingsTabUpdates: "更新",
        .settingsTabAccount: "帳號",
        .manageTailnets: "管理 Tailnet",
        .tailnetEmptySettings: "尚未新增任何 Tailnet。",
        .releaseNotes: "更新說明",
        .copyInfo: "複製資訊",
        .openSignIn: "前往登入",
        .signedOutSettingsPrompt: "使用專屬存取連結登入後即可同步線路與用量。",
        .appVersionLabel: "用戶端",
        .clearInput: "清除",
        .startupSection: "啟動",
        .announcementDefaultTitle: "公告",
        .gotIt: "知道了",
        .openInBrowser: "在瀏覽器中開啟",
        .reloadPage: "重新載入",
        .failedToLoadPage: "頁面載入失敗",
        .debugConsoleTitle: "除錯主控台",
        .debugLive: "即時",
        .debugPaused: "已暫停",
        .debugPause: "暫停",
        .debugResume: "繼續",
        .debugClear: "清除",
        .debugCopyLogs: "複製",
        .debugCopied: "已複製",
        .debugSearchPlaceholder: "篩選日誌…",
        .debugAllLevels: "全部",
        .debugAllSources: "全部來源",
        .debugLogLevel: "核心層級",
        .debugNoLogs: "暫無日誌記錄",
        .regionUSDirect: "美國",
        .regionJPDirect: "日本",
        .regionJPResidential: "日本家寬",
        .regionCFRelay: "CDN 中轉",
        .regionOther: "其他",
        .tagRelay: "中轉",
        .tagResidential: "家寬",
    ]
}
