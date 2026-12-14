import Foundation

/// Each chat page resolves one set of strings, independently of device language and other pages.
struct ChatStrings {
    static func resolve(locale: String?, identityLocale: String?) -> ChatStrings {
        supported(locale) ?? supported(identityLocale) ?? .en
    }

    private static func supported(_ locale: String?) -> ChatStrings? {
        guard let tag = locale?.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased().replacingOccurrences(of: "_", with: "-") else { return nil }
        if tag == "zh" || tag == "zh-cn" || tag == "zh-hans" || tag.hasPrefix("zh-hans-") { return .zhCN }
        if tag == "en" || tag.hasPrefix("en-") { return .en }
        if tag == "es" || tag.hasPrefix("es-") { return .es }
        return nil
    }

    let locale: String
    let title, online, connecting, idle, disconnected: String
    let typeMessage, sendImage, send, sessionUnavailable: String
    let loadingConversation, viewHistory, loadingHistory: String
    let welcomeFailed, sessionFailed, historyFailed, sendFailed: String
    let imageReadFailed, imageTooLarge, imageSendFailed: String
    let identityInvalid, connectionFailed, sessionExpired, chatUnavailable: String

    let rateService, rateNow, ratingExpired, thanks: String
    let modalTitle, close, solvedPrompt, solved, notSolved: String
    let tapToRate, starSuffix, starsSuffix: String
    let remarkPlaceholder, requiredSuffix, submit, submitting, submitFailed: String
    let solvedRequired, ratingRequired, remarkRequired, ratingRemarkRequired: String

    static let zhCN = ChatStrings(
        locale: "zh-CN", title: "在线客服", online: "在线", connecting: "连接中", idle: "未连接", disconnected: "连接已断开",
        typeMessage: "输入消息", sendImage: "发送图片", send: "发送", sessionUnavailable: "会话不可用",
        loadingConversation: "正在加载会话…", viewHistory: "查看更早消息", loadingHistory: "正在加载更早消息…",
        welcomeFailed: "加载欢迎语失败", sessionFailed: "初始化会话失败", historyFailed: "加载更早消息失败", sendFailed: "发送失败",
        imageReadFailed: "读取图片失败", imageTooLarge: "图片不能超过 10MB", imageSendFailed: "图片发送失败",
        identityInvalid: "App 身份 token 无效，请刷新身份后重试", connectionFailed: "连接暂时异常，请稍后再试。",
        sessionExpired: "会话已过期，请重新进入客服。", chatUnavailable: "客服暂不可用，请稍后再试。",
        rateService: "评价本次服务", rateNow: "去评价", ratingExpired: "评价已过期", thanks: "感谢您的评价！",
        modalTitle: "请评价本次服务", close: "关闭", solvedPrompt: "本次问题是否已解决？", solved: "已解决", notSolved: "未解决",
        tapToRate: "点击星星评分", starSuffix: " 星", starsSuffix: " 星",
        remarkPlaceholder: "请输入评价内容", requiredSuffix: "（必填）", submit: "提交评价", submitting: "提交中…",
        submitFailed: "提交评价失败，请重试", solvedRequired: "请选择问题是否已解决", ratingRequired: "请选择星级",
        remarkRequired: "请填写评价内容", ratingRemarkRequired: "该星级评价请填写原因"
    )

    static let en = ChatStrings(
        locale: "en", title: "Live chat", online: "Online", connecting: "Connecting", idle: "Not connected", disconnected: "Disconnected",
        typeMessage: "Type a message", sendImage: "Send image", send: "Send", sessionUnavailable: "Conversation unavailable",
        loadingConversation: "Loading conversation…", viewHistory: "View earlier messages", loadingHistory: "Loading earlier messages…",
        welcomeFailed: "Failed to load the welcome message", sessionFailed: "Failed to start the conversation",
        historyFailed: "Failed to load earlier messages", sendFailed: "Failed to send",
        imageReadFailed: "Failed to read the image", imageTooLarge: "Image exceeds 10MB", imageSendFailed: "Failed to send the image",
        identityInvalid: "Your sign-in has expired. Sign in again and retry.", connectionFailed: "Connection problem. Please try again later.",
        sessionExpired: "Session expired. Please reopen the chat.", chatUnavailable: "Live chat is temporarily unavailable. Please try again later.",
        rateService: "Rate this service", rateNow: "Rate now", ratingExpired: "Rating expired", thanks: "Thank you for your feedback!",
        modalTitle: "Rate this conversation", close: "Close", solvedPrompt: "Was your issue resolved?", solved: "Solved", notSolved: "Not solved",
        tapToRate: "Tap a star to rate", starSuffix: " star", starsSuffix: " stars",
        remarkPlaceholder: "Share your comments", requiredSuffix: " (required)", submit: "Submit", submitting: "Submitting…",
        submitFailed: "Failed to submit rating, please try again", solvedRequired: "Please tell us whether your issue was resolved",
        ratingRequired: "Please select a star rating", remarkRequired: "Please enter a comment", ratingRemarkRequired: "Please explain this rating"
    )

    static let es = ChatStrings(
        locale: "es", title: "Chat en vivo", online: "En línea", connecting: "Conectando", idle: "Sin conexión", disconnected: "Desconectado",
        typeMessage: "Escribe un mensaje", sendImage: "Enviar imagen", send: "Enviar", sessionUnavailable: "Conversación no disponible",
        loadingConversation: "Cargando conversación…", viewHistory: "Ver mensajes anteriores", loadingHistory: "Cargando mensajes anteriores…",
        welcomeFailed: "No se pudo cargar el mensaje de bienvenida", sessionFailed: "No se pudo iniciar la conversación",
        historyFailed: "No se pudieron cargar los mensajes anteriores", sendFailed: "No se pudo enviar",
        imageReadFailed: "No se pudo leer la imagen", imageTooLarge: "La imagen supera 10 MB", imageSendFailed: "No se pudo enviar la imagen",
        identityInvalid: "Tu sesión ha caducado. Vuelve a iniciar sesión e inténtalo de nuevo.", connectionFailed: "Error de conexión. Inténtalo más tarde.",
        sessionExpired: "La sesión ha caducado. Vuelve a abrir el chat.", chatUnavailable: "El chat en vivo no está disponible. Inténtalo más tarde.",
        rateService: "Califique este servicio", rateNow: "Calificar ahora", ratingExpired: "Evaluación caducada", thanks: "¡Gracias por tu comentario!",
        modalTitle: "Califica esta conversación", close: "Cerrar", solvedPrompt: "¿Se resolvió su problema?", solved: "Resuelto", notSolved: "No resuelto",
        tapToRate: "Toca una estrella para calificar", starSuffix: " estrella", starsSuffix: " estrellas",
        remarkPlaceholder: "Comparte tus comentarios", requiredSuffix: " (obligatorio)", submit: "Enviar", submitting: "Enviando…",
        submitFailed: "No se pudo enviar la evaluación, inténtelo de nuevo", solvedRequired: "Indique si se resolvió su problema",
        ratingRequired: "Seleccione una calificación", remarkRequired: "Escriba un comentario", ratingRemarkRequired: "Explique esta calificación"
    )
}
