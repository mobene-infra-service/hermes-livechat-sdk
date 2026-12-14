package com.mobene.hermes.livechat.internal

import com.mobene.hermes.livechat.HermesLiveChatError
import com.mobene.hermes.livechat.HermesLiveChatException

/** Built-in copy only. The host and reception plan own their nonblank text. */
internal enum class ChatLanguage(val tag: String) {
    ZH_CN("zh-CN"), EN("en"), ES("es");

    companion object {
        fun resolve(locale: String?, identityLocale: String?): ChatLanguage =
            supported(locale) ?: supported(identityLocale) ?: EN

        private fun supported(locale: String?): ChatLanguage? {
            val tag = locale?.trim()?.lowercase()?.replace('_', '-') ?: return null
            return when {
                tag == "zh" || tag == "zh-cn" || tag == "zh-hans" || tag.startsWith("zh-hans-") -> ZH_CN
                tag == "en" || tag.startsWith("en-") -> EN
                tag == "es" || tag.startsWith("es-") -> ES
                else -> null
            }
        }
    }

    private fun text(zh: String, en: String, es: String) = when (this) {
        ZH_CN -> zh
        EN -> en
        ES -> es
    }

    fun title(custom: String?) = custom.orEmpty().ifBlank { text("在线客服", "Live chat", "Chat en vivo") }
    val back get() = text("返回", "Back", "Volver")
    val idle get() = text("未连接", "Not connected", "Sin conexión")
    val connecting get() = text("连接中", "Connecting", "Conectando")
    val connected get() = text("已连接", "Connected", "Conectado")
    val disconnected get() = text("已断开", "Disconnected", "Desconectado")
    val typeMessage get() = text("输入消息", "Type a message", "Escribe un mensaje")
    val attachImage get() = text("发送图片", "Attach image", "Adjuntar imagen")
    val image get() = text("图片", "Image", "Imagen")
    val file get() = text("[文件]", "[File]", "[Archivo]")
    val message get() = text("[消息]", "[Message]", "[Mensaje]")
    val welcome get() = text("[欢迎语]", "[Welcome message]", "[Mensaje de bienvenida]")
    val closed get() = text("会话已结束", "Conversation closed", "Conversación cerrada")
    val send get() = text("发送", "Send", "Enviar")
    val sending get() = text("发送中", "Sending", "Enviando")
    val uploading get() = text("上传中", "Uploading", "Subiendo")
    val unavailable get() = text("不可用", "Unavailable", "No disponible")
    val loading get() = text("加载中", "Loading", "Cargando")
    val loadingWelcome get() = text("正在加载欢迎语…", "Loading welcome message…", "Cargando mensaje de bienvenida…")
    val loadingChat get() = text("正在加载会话…", "Loading conversation…", "Cargando conversación…")
    val loadingHistory get() = text("正在加载更早消息…", "Loading earlier messages…", "Cargando mensajes anteriores…")
    val viewHistory get() = text("查看更早消息", "View earlier messages", "Ver mensajes anteriores")
    val welcomeFailed get() = text("加载欢迎语失败", "Could not load the welcome message", "No se pudo cargar el mensaje de bienvenida")
    val historyFailed get() = text("加载更早消息失败", "Could not load earlier messages", "No se pudieron cargar los mensajes anteriores")
    val sessionFailed get() = text("初始化会话失败", "Could not start the chat", "No se pudo iniciar el chat")
    val sendFailed get() = text("发送失败", "Could not send the message", "No se pudo enviar el mensaje")
    val sendImageFailed get() = text("图片发送失败", "Could not send the image", "No se pudo enviar la imagen")
    val readImageFailed get() = text("读取图片失败", "Could not read the image", "No se pudo leer la imagen")
    val identityFailed get() = text(
        "身份验证无效或已过期，请重新登录后重试",
        "Your session is invalid or expired. Sign in again and retry.",
        "Tu sesión no es válida o ha caducado. Vuelve a iniciar sesión e inténtalo de nuevo.",
    )

    val ratingTitle get() = text("评价本次服务", "Rate this service", "Califique este servicio")
    val rateNow get() = text("去评价", "Rate now", "Calificar ahora")
    val ratingExpired get() = text("评价已过期", "Rating expired", "Evaluación caducada")
    val thanks get() = text("感谢您的评价！", "Thank you for your feedback!", "¡Gracias por tu comentario!")
    val skip get() = text("暂不评价", "Not now", "Ahora no")
    val solvedPrompt get() = text("本次问题是否已解决？", "Was your issue resolved?", "¿Se resolvió su problema?")
    val submit get() = text("提交评价", "Submit", "Enviar")
    val submitting get() = text("提交中…", "Submitting…", "Enviando…")
    val solvedRequired get() = text("请选择问题是否已解决", "Please tell us whether your issue was resolved", "Indique si se resolvió su problema")
    val ratingRequired get() = text("请选择星级", "Please select a star rating", "Seleccione una calificación")
    val remarkRequired get() = text("请填写评价内容", "Please enter a comment", "Escriba un comentario")
    val ratingRemarkRequired get() = text("该星级评价请填写原因", "Please explain this rating", "Explique esta calificación")
    val submitFailed get() = text("提交评价失败，请重试", "Failed to submit rating, please try again", "No se pudo enviar la evaluación, inténtelo de nuevo")
    val skipFailed get() = text("跳过评价失败，请重试", "Could not skip rating, please try again", "No se pudo omitir la evaluación, inténtelo de nuevo")

    fun solvedLabel(solved: Boolean, configured: String?) = configured.orEmpty().ifBlank {
        if (solved) text("已解决", "Resolved", "Resuelto") else text("未解决", "Not resolved", "No resuelto")
    }

    fun remarkHint(configured: String?, required: Boolean): String {
        val hint = configured.orEmpty().ifBlank { text("请输入评价内容", "Share your comments", "Comparte tus comentarios") }
        return if (required) hint + text("（必填）", " (required)", " (obligatorio)") else hint
    }

    fun ratingCaption(value: Int?, configured: String?, result: String? = null): String {
        if (value == null) return text("点击星星评分", "Tap a star to rate", "Toca una estrella para calificar")
        if (!result.isNullOrBlank()) return result
        if (!configured.isNullOrBlank()) return configured
        return when (this) {
            ZH_CN -> "$value 星"
            EN -> if (value == 1) "1 star" else "$value stars"
            ES -> if (value == 1) "1 estrella" else "$value estrellas"
        }
    }

    fun starDescription(value: Int) = when (this) {
        ZH_CN -> "$value 星，满分 5 星"
        EN -> "$value out of 5 stars"
        ES -> "$value de 5 estrellas"
    }

    // Backend diagnostics and transport exceptions are not visitor-facing copy.
    fun errorMessage(failure: Throwable, fallback: String): String = when ((failure as? HermesLiveChatException)?.error) {
        HermesLiveChatError.SATISFACTION_EXPIRED -> ratingExpired
        HermesLiveChatError.SATISFACTION_ALREADY_EVALUATED -> text("已提交评价", "Rating already submitted", "Evaluación ya enviada")
        HermesLiveChatError.SATISFACTION_UNAVAILABLE -> text("评价不可用", "Rating unavailable", "Evaluación no disponible")
        HermesLiveChatError.ATTACHMENT_TOO_LARGE -> text("图片不能超过 10MB", "Image exceeds 10MB", "La imagen supera 10 MB")
        HermesLiveChatError.ATTACHMENT_TYPE_INVALID -> text("仅支持 JPG、PNG、GIF 图片", "Only JPG, PNG, or GIF images are supported", "Solo se admiten imágenes JPG, PNG o GIF")
        HermesLiveChatError.APP_INIT_TOKEN_INVALID, HermesLiveChatError.APP_INIT_TOKEN_EXPIRED -> identityFailed
        HermesLiveChatError.CONVERSATION_CLOSED -> closed
        HermesLiveChatError.MESSAGE_RATE_LIMITED -> text("发送过于频繁，请稍后重试", "Too many messages. Try again later.", "Demasiados mensajes. Inténtalo más tarde.")
        HermesLiveChatError.NOT_CONFIGURED -> text("LiveChat 未配置", "Live chat is not configured", "El chat no está configurado")
        HermesLiveChatError.REALTIME_CONNECT_UNAUTHORIZED, HermesLiveChatError.REALTIME_PROVIDER_UNAVAILABLE ->
            text("暂时无法连接客服，请稍后重试", "Unable to connect to support. Try again later.", "No se pudo conectar con soporte. Inténtalo más tarde.")
        else -> fallback
    }
}
