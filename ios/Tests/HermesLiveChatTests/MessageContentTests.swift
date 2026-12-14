import UIKit
import XCTest
@testable import HermesLiveChat

/// [MessageContentType] / [MessageSenderType] / [MessageDisplayRules] 的纯函数单测。
///
/// 不依赖 UIKit 行为（虽然测试 target 因模块整体含 UIKit 而在模拟器上运行），
/// 覆盖「类型映射」「展示文案兜底」「是否渲染 markdown」三类核心规则，与 Android / Flutter 对齐。
final class MessageContentTests: XCTestCase {
    func testContentTypeKnownRawMapsToEnum() {
        XCTAssertEqual(MessageContentType.from("text"), .text)
        XCTAssertEqual(MessageContentType.from("image"), .image)
        XCTAssertEqual(MessageContentType.from("file"), .file)
        XCTAssertEqual(MessageContentType.from("welcome"), .welcome)
        XCTAssertEqual(MessageContentType.from("close"), .close)
    }

    func testContentTypeUnknownFallsBackToUnknown() {
        XCTAssertEqual(MessageContentType.from("brand_new"), .unknown)
        XCTAssertEqual(MessageContentType.from(nil), .unknown)
        XCTAssertEqual(MessageContentType.from(""), .unknown)
    }

    func testSenderIsMineOnlyForVisitor() {
        XCTAssertTrue(MessageSenderType.from("visitor").isMine)
        XCTAssertFalse(MessageSenderType.from("agent").isMine)
        XCTAssertFalse(MessageSenderType.from("bot").isMine)
        XCTAssertFalse(MessageSenderType.from("system").isMine)
        // 未知发送方按「非本人」兜底，保证对方消息仍走 markdown。
        XCTAssertFalse(MessageSenderType.from("whoever").isMine)
        XCTAssertFalse(MessageSenderType.from(nil).isMine)
    }

    func testDisplayTextPrefersTextForTextLikeTypes() {
        XCTAssertEqual(MessageDisplayRules.displayText(contentType: "text", text: "你好", url: nil), "你好")
        XCTAssertEqual(MessageDisplayRules.displayText(contentType: "welcome", text: "欢迎", url: nil), "欢迎")
        XCTAssertEqual(MessageDisplayRules.displayText(contentType: "close", text: nil, url: nil), "")
    }

    func testDisplayTextUsesUrlForImage() {
        XCTAssertEqual(
            MessageDisplayRules.displayText(contentType: "image", text: nil, url: "https://x/y.png"),
            "https://x/y.png"
        )
        XCTAssertEqual(MessageDisplayRules.displayText(contentType: "image", text: nil, url: nil), "")
    }

    func testDisplayTextFallbackPlaceholderForOtherTypes() {
        XCTAssertEqual(MessageDisplayRules.displayText(contentType: "file", text: nil, url: nil), "[file]")
        XCTAssertEqual(MessageDisplayRules.displayText(contentType: "mystery", text: nil, url: nil), "[mystery]")
    }

    func testShouldRenderMarkdownOnlyForNonMine() {
        XCTAssertFalse(MessageDisplayRules.shouldRenderMarkdown(sender: .visitor))
        XCTAssertTrue(MessageDisplayRules.shouldRenderMarkdown(sender: .bot))
        XCTAssertTrue(MessageDisplayRules.shouldRenderMarkdown(sender: .agent))
        XCTAssertTrue(MessageDisplayRules.shouldRenderMarkdown(sender: .system))
    }
}

final class ChatLanguageTests: XCTestCase {
    func testFirstSupportedLocaleWins() {
        for tag in ["zh", "zh_CN", " ZH-hANs ", "zh_Hans_SG"] {
            XCTAssertEqual(ChatStrings.resolve(locale: tag, identityLocale: "es-MX").locale, "zh-CN")
        }
        XCTAssertEqual(ChatStrings.resolve(locale: " EN_gb ", identityLocale: "zh").locale, "en")
        XCTAssertEqual(ChatStrings.resolve(locale: "Es-419", identityLocale: "en").locale, "es")
        let unsupported: [String?] = [nil, "  ", "fr", "zh-TW", "zh-Hant-HK", "english"]
        for tag in unsupported {
            XCTAssertEqual(ChatStrings.resolve(locale: tag, identityLocale: " es_MX ").locale, "es")
        }
        XCTAssertEqual(ChatStrings.resolve(locale: nil, identityLocale: nil).locale, "en")
        XCTAssertEqual(ChatStrings.resolve(locale: "de", identityLocale: "fr").locale, "en")
    }

    @MainActor
    func testIndependentPageTitlesAndExplicitOverride() {
        let visitor = VisitorIdentity(locale: "es-MX")
        let spanish = HermesLiveChatViewController(identity: visitor)
        let chinese = HermesLiveChatViewController(identity: visitor, locale: "zh")
        let custom = HermesLiveChatViewController(identity: visitor, title: "在线客服", locale: "en")
        XCTAssertEqual(spanish.title, "Chat en vivo")
        XCTAssertEqual(chinese.title, "在线客服")
        XCTAssertEqual(custom.title, "在线客服")
        XCTAssertEqual(HermesLiveChatViewController(identity: VisitorIdentity()).title, "Live chat")
    }
}

/// [ConnectionStatusPresenter] 连接态映射的纯函数单测。
final class ConnectionStatusTests: XCTestCase {
    func testToneMapping() {
        XCTAssertEqual(ConnectionStatusPresenter.tone(for: .connected), .online)
        XCTAssertEqual(ConnectionStatusPresenter.tone(for: .connecting), .connecting)
        XCTAssertEqual(ConnectionStatusPresenter.tone(for: .idle), .offline)
        XCTAssertEqual(ConnectionStatusPresenter.tone(for: .disconnected), .offline)
    }

    func testLabelMapping() {
        XCTAssertEqual(ConnectionStatusPresenter.label(for: .connected, strings: .zhCN), "在线")
        XCTAssertEqual(ConnectionStatusPresenter.label(for: .connecting, strings: .zhCN), "连接中")
        XCTAssertEqual(ConnectionStatusPresenter.label(for: .idle, strings: .zhCN), "未连接")
        XCTAssertEqual(ConnectionStatusPresenter.label(for: .disconnected, strings: .zhCN), "连接已断开")
        XCTAssertEqual(ConnectionStatusPresenter.label(for: .connected, strings: .es), "En línea")
        XCTAssertEqual(ConnectionStatusPresenter.label(for: .disconnected, strings: .en), "Disconnected")
    }
}

final class SatisfactionModelTests: XCTestCase {
    func testConversationKeepsSatisfactionOptionalForLegacyPayloads() {
        let legacy = Conversation.from(["uuid": "c1", "status": "closed", "channel_type": "app", "channel_id": "a1"])
        XCTAssertNil(legacy.satisfaction)
    }

    func testConversationParsesLocalizedFormAndNullValuesSafely() {
        let conversation = Conversation.from([
            "uuid": "c1", "status": "closed", "channel_type": "app", "channel_id": "a1",
            "satisfaction": [
                "status": "pending", "expires_at": 4_000_000_000,
                "solved": NSNull(), "form_config": [
                    "modal_title": "请评价本次服务", "submit_button_text": "提交",
                    "solved_item": ["enabled": true, "prompt": "问题解决了吗？", "solved_label": "已解决", "unsolved_label": "未解决", "required": true]
                ]
            ]
        ])
        XCTAssertEqual(conversation.satisfaction?.status, "pending")
        XCTAssertNil(conversation.satisfaction?.solved)
        XCTAssertEqual(conversation.satisfaction?.formConfig?.modalTitle, "请评价本次服务")
        XCTAssertEqual(conversation.satisfaction?.formConfig?.solvedItem?.solvedLabel, "已解决")
    }

    func testPublicFallbackCopyIsEnglishButServerTextCanBeChinese() {
        let fallback = SatisfactionFormConfig()
        XCTAssertEqual(SatisfactionSolvedItem().solvedLabel, "Solved")
        XCTAssertEqual(SatisfactionSolvedItem().unsolvedLabel, "Not solved")
        XCTAssertEqual(fallback.modalTitle, "Rate this conversation")
        XCTAssertEqual(fallback.submitButtonText, "Submit")
        XCTAssertEqual(fallback.thankYouText, "Thank you for your feedback!")
        let localized = SatisfactionFormConfig(modalTitle: "请对本次服务进行评价", submitButtonText: "提交")
        XCTAssertEqual(localized.modalTitle, "请对本次服务进行评价")
        XCTAssertEqual(localized.submitButtonText, "提交")
    }

    func testDisplayedFallbacksForPartialWireFormInDifferentLanguages() {
        let form = SatisfactionFormConfig.from([
            "modal_title": NSNull(), "submit_button_text": " \n",
            "solved_item": ["enabled": true, "solved_label": ""],
            "rating_item": ["enabled": true, "labels": ["1": "  ", "2": NSNull(), "3": "Regular"]],
            "remark_item": ["enabled": true, "placeholder": " "]
        ])
        let zh = SatisfactionDisplay(config: form, strings: .zhCN)
        let es = SatisfactionDisplay(config: form, strings: .es)
        let en = SatisfactionDisplay(config: nil, strings: .en)
        XCTAssertEqual(zh.ratingLabel(nil), "点击星星评分")
        XCTAssertEqual(es.ratingLabel(nil), "Toca una estrella para calificar")
        XCTAssertEqual(en.ratingLabel(nil), "Tap a star to rate")
        XCTAssertEqual(zh.modalTitle, "请评价本次服务")
        XCTAssertEqual(zh.submitTitle, "提交评价")
        XCTAssertEqual(zh.thanks, "感谢您的评价！")
        XCTAssertEqual(zh.solvedPrompt, "本次问题是否已解决？")
        XCTAssertEqual(zh.solvedLabel(true), "已解决")
        XCTAssertEqual(es.solvedLabel(false), "No resuelto")
        XCTAssertEqual(es.ratingLabel(1), "1 estrella")
        XCTAssertEqual(es.ratingLabel(2), "2 estrellas")
        XCTAssertEqual(zh.ratingLabel(3), "Regular")
        XCTAssertEqual(en.ratingLabel(1), "1 star")
        XCTAssertEqual(es.remarkPrompt(required: true), "Comparte tus comentarios (obligatorio)")
        XCTAssertEqual(zh.remarkPrompt(required: false), "请输入评价内容")
    }

    func testConfiguredCopyIncludingEnglishDefaultsIsNotTranslated() {
        let form = SatisfactionFormConfig.from([
            "modal_title": "Rate this conversation", "submit_button_text": "Submit",
            "thank_you_text": "Thank you for your feedback!",
            "solved_item": ["enabled": true, "prompt": "  ¿Listo?  ", "solved_label": "Solved", "unsolved_label": "No"],
            "rating_item": ["enabled": true, "labels": ["5": "Perfecto"]],
            "remark_item": ["enabled": true, "placeholder": "Detalles"]
        ])
        let display = SatisfactionDisplay(config: form, strings: .zhCN)
        XCTAssertEqual(display.modalTitle, "Rate this conversation")
        XCTAssertEqual(display.submitTitle, "Submit")
        XCTAssertEqual(display.thanks, "Thank you for your feedback!")
        XCTAssertEqual(display.solvedPrompt, "  ¿Listo?  ")
        XCTAssertEqual(display.solvedLabel(true), "Solved")
        XCTAssertEqual(display.solvedLabel(false), "No")
        XCTAssertEqual(display.ratingLabel(nil), "点击星星评分")
        XCTAssertEqual(display.ratingLabel(5), "Perfecto")
        XCTAssertEqual(display.ratingLabel(5, resultLabel: "Excellent"), "Excellent")
        XCTAssertEqual(display.remarkPrompt(required: true), "Detalles（必填）")
    }

    @MainActor
    func testCardKeepsPageLanguageAcrossUpdates() {
        let pending = ConversationSatisfaction(status: "pending", expiresAt: 4_000_000_000,
                                               formConfig: SatisfactionFormConfig(modalTitle: "Custom"))
        let card = SatisfactionCardView(value: pending, strings: .zhCN)
        XCTAssertEqual(card.accessibilityLabel, "评价本次服务")
        card.update(ConversationSatisfaction(status: "expired"))
        XCTAssertEqual(card.accessibilityLabel, "评价已过期")
        card.update(ConversationSatisfaction(status: "evaluated"))
        XCTAssertEqual(card.accessibilityLabel, "感谢您的评价！")
        card.update(ConversationSatisfaction(status: "evaluated", formConfig: SatisfactionFormConfig(thankYouText: "Gracias")))
        XCTAssertEqual(card.accessibilityLabel, "Gracias")
    }
}
