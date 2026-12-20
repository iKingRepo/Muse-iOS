//
//  SessionSettingsManager.swift
//  Reynard
//
//  Created by Minh Ton on 28/6/26.
//

import Foundation
import GeckoView

final class SessionSettingsManager {
    let websiteMode: WebsiteModeSettingManager
    let pageZoom: PageZoomSettingManager
    let language: LanguageSettingManager
    
    init(
        websiteMode: WebsiteModeSettingManager = WebsiteModeSettingManager(),
        pageZoom: PageZoomSettingManager = PageZoomSettingManager(),
        language: LanguageSettingManager = LanguageSettingManager()
    ) {
        self.websiteMode = websiteMode
        self.pageZoom = pageZoom
        self.language = language
    }
    
    func settings(for url: String?, tabID: UUID?) -> GeckoSessionSettings {
        let languageSetting = language.setting()
        #if MUSE_APP
        let sessionContextId: String? = "gvctx6d75736531"
        let unsafeSessionContextId: String? = "muse1"
        #else
        let sessionContextId: String? = nil
        let unsafeSessionContextId: String? = nil
        #endif
        guard let url else {
            return GeckoSessionSettings(
                websiteMode: .mobile,
                pageZoom: .default,
                language: languageSetting,
                sessionContextId: sessionContextId,
                unsafeSessionContextId: unsafeSessionContextId
            )
        }
        
        return GeckoSessionSettings(
            websiteMode: websiteMode.setting(for: url, tabID: tabID),
            pageZoom: pageZoom.setting(for: url),
            language: languageSetting,
            sessionContextId: sessionContextId,
            unsafeSessionContextId: unsafeSessionContextId
        )
    }
    
    func needsUpdate(
        for session: GeckoSession,
        currentURL: String?,
        requestedURL: String,
        tabID: UUID
    ) -> Bool {
        let requestedSettings = settings(for: requestedURL, tabID: tabID)
        if session.settings.language != requestedSettings.language {
            return true
        }
        
        guard let currentURL,
              let currentHost = DomainMatcher.host(from: currentURL),
              let requestedHost = DomainMatcher.host(from: requestedURL),
              currentHost != requestedHost else {
            return false
        }
        return session.settings != requestedSettings
    }
}
