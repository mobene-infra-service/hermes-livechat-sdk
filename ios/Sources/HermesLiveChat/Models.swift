import Foundation

public struct Conversation {
    public let uuid: String
    public let status: String
    public let channelType: String
    public let channelId: String
    public let satisfaction: ConversationSatisfaction?

    public init(uuid: String, status: String, channelType: String, channelId: String) {
        self.init(uuid: uuid, status: status, channelType: channelType, channelId: channelId, satisfaction: nil)
    }

    public init(uuid: String, status: String, channelType: String, channelId: String, satisfaction: ConversationSatisfaction?) {
        self.uuid = uuid
        self.status = status
        self.channelType = channelType
        self.channelId = channelId
        self.satisfaction = satisfaction
    }
}
public struct ConversationSatisfaction {
    public let status: String
    public let invitedAt: Int?
    public let expiresAt: Int?
    public let evaluatedAt: Int?
    public let solved: Bool?
    public let rating: Int?
    public let ratingLabel: String?
    public let remark: String?
    public let formConfig: SatisfactionFormConfig?

    public init(status: String, invitedAt: Int? = nil, expiresAt: Int? = nil, evaluatedAt: Int? = nil, solved: Bool? = nil, rating: Int? = nil, ratingLabel: String? = nil, remark: String? = nil, formConfig: SatisfactionFormConfig? = nil) {
        self.status = status; self.invitedAt = invitedAt; self.expiresAt = expiresAt; self.evaluatedAt = evaluatedAt
        self.solved = solved; self.rating = rating; self.ratingLabel = ratingLabel; self.remark = remark; self.formConfig = formConfig
    }

    public var isPendingAndValid: Bool {
        guard (status == "pending" || status == "skipped"), let expiresAt else { return false }
        return TimeInterval(expiresAt) > Date().timeIntervalSince1970
    }
}

public struct SatisfactionFormConfig {
    public let modalTitle: String
    public let solvedItem: SatisfactionSolvedItem?
    public let ratingItem: SatisfactionRatingItem?
    public let remarkItem: SatisfactionRemarkItem?
    public let submitButtonText: String
    public let thankYouText: String

    public init(modalTitle: String = "Rate this conversation", solvedItem: SatisfactionSolvedItem? = nil, ratingItem: SatisfactionRatingItem? = nil, remarkItem: SatisfactionRemarkItem? = nil, submitButtonText: String = "Submit", thankYouText: String = "Thank you for your feedback!") {
        self.modalTitle = modalTitle; self.solvedItem = solvedItem; self.ratingItem = ratingItem; self.remarkItem = remarkItem
        self.submitButtonText = submitButtonText; self.thankYouText = thankYouText
    }
}

public struct SatisfactionSolvedItem {
    public let enabled: Bool; public let prompt: String; public let solvedLabel: String; public let unsolvedLabel: String; public let required: Bool
    public init(enabled: Bool = false, prompt: String = "", solvedLabel: String = "Solved", unsolvedLabel: String = "Not solved", required: Bool = false) {
        self.enabled = enabled; self.prompt = prompt; self.solvedLabel = solvedLabel; self.unsolvedLabel = unsolvedLabel; self.required = required
    }
}

public struct SatisfactionRatingItem {
    public let enabled: Bool; public let labels: [String: String]; public let defaultSelect: String; public let required: Bool
    public init(enabled: Bool = false, labels: [String: String] = [:], defaultSelect: String = "none", required: Bool = false) {
        self.enabled = enabled; self.labels = labels; self.defaultSelect = defaultSelect; self.required = required
    }
}

public struct SatisfactionRemarkItem {
    public let enabled: Bool; public let placeholder: String; public let required: Bool; public let requireOnLowRating: Bool; public let requiredRatingLevels: [Int]
    public init(enabled: Bool = false, placeholder: String = "", required: Bool = false, requireOnLowRating: Bool = false, requiredRatingLevels: [Int] = []) {
        self.enabled = enabled; self.placeholder = placeholder; self.required = required; self.requireOnLowRating = requireOnLowRating; self.requiredRatingLevels = requiredRatingLevels
    }
}

public typealias SolvedItemConfig = SatisfactionSolvedItem
public typealias RatingItemConfig = SatisfactionRatingItem
public typealias RemarkItemConfig = SatisfactionRemarkItem

internal extension ConversationSatisfaction {
    static func from(_ json: [String: Any]) -> ConversationSatisfaction {
        ConversationSatisfaction(status: json["status"] as? String ?? "not_invited", invitedAt: integer(json["invited_at"]), expiresAt: integer(json["expires_at"]), evaluatedAt: integer(json["evaluated_at"]), solved: boolean(json["solved"]), rating: integer(json["rating"]), ratingLabel: json["rating_label"] as? String, remark: json["remark"] as? String, formConfig: (json["form_config"] as? [String: Any]).map(SatisfactionFormConfig.from))
    }
    private static func integer(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }; if let value = value as? NSNumber { return value.intValue }; if let value = value as? String { return Int(value) }; return nil
    }
    private static func boolean(_ value: Any?) -> Bool? {
        if value == nil || value is NSNull { return nil }; if let value = value as? Bool { return value }; if let value = value as? NSNumber { return value.boolValue }
        if let value = value as? String { if value == "true" || value == "1" { return true }; if value == "false" || value == "0" { return false } }; return nil
    }
}

internal extension SatisfactionFormConfig {
    static func from(_ json: [String: Any]) -> SatisfactionFormConfig {
        // Missing wire copy must stay distinguishable from explicitly configured English text.
        SatisfactionFormConfig(
            modalTitle: json["modal_title"] as? String ?? "",
            solvedItem: (json["solved_item"] as? [String: Any]).map(SatisfactionSolvedItem.from),
            ratingItem: (json["rating_item"] as? [String: Any]).map(SatisfactionRatingItem.from),
            remarkItem: (json["remark_item"] as? [String: Any]).map(SatisfactionRemarkItem.from),
            submitButtonText: json["submit_button_text"] as? String ?? "",
            thankYouText: json["thank_you_text"] as? String ?? ""
        )
    }
}
private extension SatisfactionSolvedItem {
    static func from(_ j: [String: Any]) -> SatisfactionSolvedItem {
        SatisfactionSolvedItem(
            enabled: j["enabled"] as? Bool ?? false, prompt: j["prompt"] as? String ?? "",
            solvedLabel: j["solved_label"] as? String ?? "", unsolvedLabel: j["unsolved_label"] as? String ?? "",
            required: j["required"] as? Bool ?? false
        )
    }
}
private extension SatisfactionRatingItem {
    static func from(_ j: [String: Any]) -> SatisfactionRatingItem {
        var labels: [String: String] = [:]
        for (key, value) in j["labels"] as? [String: Any] ?? [:] {
            labels[key] = value as? String
        }
        return SatisfactionRatingItem(enabled: j["enabled"] as? Bool ?? false, labels: labels,
                                      defaultSelect: j["default_select"] as? String ?? "none", required: j["required"] as? Bool ?? false)
    }
}
private extension SatisfactionRemarkItem {
    static func from(_ j: [String: Any]) -> SatisfactionRemarkItem {
        SatisfactionRemarkItem(enabled: j["enabled"] as? Bool ?? false, placeholder: j["placeholder"] as? String ?? "", required: j["required"] as? Bool ?? false, requireOnLowRating: j["require_on_low_rating"] as? Bool ?? false, requiredRatingLevels: (j["required_rating_levels"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue ?? Int($0 as? String ?? "") })
    }
}


internal extension Conversation {
    static func from(_ json: [String: Any]) -> Conversation {
        Conversation(uuid: json["uuid"] as? String ?? "", status: json["status"] as? String ?? "", channelType: json["channel_type"] as? String ?? "", channelId: json["channel_id"] as? String ?? "", satisfaction: (json["satisfaction"] as? [String: Any]).map(ConversationSatisfaction.from))
    }
}

public struct Message: Identifiable {
    public var id: String { uuid }
    public let uuid: String
    public let conversationId: String
    public let clientMsgId: String
    public let senderType: String
    public let senderId: String
    public let contentType: String
    public let content: [String: Any]
    public let readAt: Int?
    public let createdAt: Int

    /// 气泡展示文案。规则委托纯函数 [MessageDisplayRules.displayText]，此处仅做 IO 取值。
    public var displayText: String {
        MessageDisplayRules.displayText(
            contentType: contentType,
            text: content["text"] as? String,
            url: content["url"] as? String
        )
    }
}

internal extension Message {
    static func from(_ json: [String: Any]) -> Message {
        Message(
            uuid: json["uuid"] as? String ?? "",
            conversationId: json["conversation_id"] as? String ?? "",
            clientMsgId: json["client_msg_id"] as? String ?? "",
            senderType: json["sender_type"] as? String ?? "",
            senderId: json["sender_id"] as? String ?? "",
            contentType: json["content_type"] as? String ?? "",
            content: json["content"] as? [String: Any] ?? [:],
            readAt: json["read_at"] as? Int,
            createdAt: json["created_at"] as? Int ?? 0
        )
    }
}

internal struct SendMessageResult {
    let conversation: Conversation?
    let message: Message
    let messages: [Message]

    static func from(_ json: [String: Any]) -> SendMessageResult {
        let conversation = (json["conversation"] as? [String: Any]).map(Conversation.from)
        // The server may envelope the primary message under "message" or emit
        // it at the top level alongside its conversation context.
        let envelope = (json["message"] as? [String: Any]) ?? json
        let message = Message.from(envelope)
        let messages = (json["messages"] as? [[String: Any]] ?? []).map(Message.from)
        return SendMessageResult(
            conversation: conversation,
            message: message,
            messages: messages.isEmpty ? [message] : messages
        )
    }
}
