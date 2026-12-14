package com.mobene.hermes.livechat.internal

import com.mobene.hermes.livechat.HermesLiveChatError
import com.mobene.hermes.livechat.HermesLiveChatException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 消息展示与聊天页语言的纯函数单元测试。
 *
 * 这些规则不依赖 Android 运行时（无 Context / 无 JSONObject / 无网络），可在本地 JVM 直接跑，
 */
class MessageContentTest {

    // ---- MessageContentType.fromRaw ----

    @Test
    fun `内容类型_已知字符串映射到对应枚举`() {
        assertEquals(MessageContentType.TEXT, MessageContentType.fromRaw("text"))
        assertEquals(MessageContentType.IMAGE, MessageContentType.fromRaw("image"))
        assertEquals(MessageContentType.FILE, MessageContentType.fromRaw("file"))
        assertEquals(MessageContentType.WELCOME, MessageContentType.fromRaw("welcome"))
        assertEquals(MessageContentType.CLOSE, MessageContentType.fromRaw("close"))
    }

    @Test
    fun `内容类型_未知或null回退到UNKNOWN`() {
        assertEquals(MessageContentType.UNKNOWN, MessageContentType.fromRaw("brand_new_type"))
        assertEquals(MessageContentType.UNKNOWN, MessageContentType.fromRaw(null))
        // 空串不应误命中 UNKNOWN.raw（约定空串语义仍是「未知」）
        assertEquals(MessageContentType.UNKNOWN, MessageContentType.fromRaw(""))
    }

    // ---- MessageSenderType.isMine ----

    @Test
    fun `发送方_访客判定为本人其余均非本人`() {
        assertTrue(MessageSenderType.fromRaw("visitor").isMine)
        assertFalse(MessageSenderType.fromRaw("agent").isMine)
        assertFalse(MessageSenderType.fromRaw("bot").isMine)
        assertFalse(MessageSenderType.fromRaw("system").isMine)
        // 未知发送方按「非本人」兜底，保证对方消息仍走 markdown 渲染
        assertFalse(MessageSenderType.fromRaw("anything_else").isMine)
        assertFalse(MessageSenderType.fromRaw(null).isMine)
    }

    // ---- MessageDisplayRules.displayText ----

    @Test
    fun `展示文案_有文本时优先展示并去除首尾空白`() {
        assertEquals("你好", MessageDisplayRules.displayText("text", "  你好  "))
        // 即便是图片类型，只要带了文案（如图片说明）也应展示
        assertEquals("配图说明", MessageDisplayRules.displayText("image", "配图说明"))
    }

    @Test
    fun `展示文案_图片无文案返回空串`() {
        assertEquals("", MessageDisplayRules.displayText("image", ""))
        assertEquals("", MessageDisplayRules.displayText("image", "   "))
    }

    @Test
    fun `展示文案_非图片无文案回退为原始类型占位`() {
        assertEquals("[file]", MessageDisplayRules.displayText("file", ""))
        assertEquals("[close]", MessageDisplayRules.displayText("close", "   "))
        // 未知类型保留真实原始字符串，便于线上排查
        assertEquals("[mystery]", MessageDisplayRules.displayText("mystery", ""))
    }

    // ---- MessageDisplayRules.shouldRenderMarkdown ----

    @Test
    fun `是否渲染markdown_仅非本人消息渲染`() {
        assertFalse(MessageDisplayRules.shouldRenderMarkdown(MessageSenderType.VISITOR))
        assertTrue(MessageDisplayRules.shouldRenderMarkdown(MessageSenderType.BOT))
        assertTrue(MessageDisplayRules.shouldRenderMarkdown(MessageSenderType.AGENT))
        assertTrue(MessageDisplayRules.shouldRenderMarkdown(MessageSenderType.SYSTEM))
    }

    @Test
    fun `聊天语言_页面优先且地区和大小写归一化`() {
        for (tag in listOf("zh", "zh-CN", " ZH_cn ", "zh-Hans", "zh_Hans_SG")) {
            val language = ChatLanguage.resolve(tag, "es")
            assertEquals("zh-CN", language.tag)
            assertEquals("点击星星评分", language.ratingCaption(null, null))
        }
        val spanish = ChatLanguage.resolve(" eS-MX ", "zh-CN")
        assertEquals("es", spanish.tag)
        assertEquals("Toca una estrella para calificar", spanish.ratingCaption(null, null))
        val english = ChatLanguage.resolve("EN_gb", "es")
        assertEquals("en", english.tag)
        assertEquals("Tap a star to rate", english.ratingCaption(null, null))
    }

    @Test
    fun `聊天语言_无效页面语言尝试访客语言再回退英文`() {
        for (tag in listOf(null, "  ", "fr-FR", "zh-Hant", "zh-TW", "english", "esp")) {
            val language = ChatLanguage.resolve(tag, " Es_419 ")
            assertEquals("Enviar", language.send)
            assertEquals("Seleccione una calificación", language.ratingRequired)
        }
        assertEquals("在线客服", ChatLanguage.resolve(null, "zh").title(""))
        assertEquals("Live chat", ChatLanguage.resolve(null, null).title(null))
        assertEquals("Please explain this rating", ChatLanguage.resolve("de", "fr").ratingRemarkRequired)
    }

    @Test
    fun `评价文案_保留自定义值且仅空白时使用界面语言`() {
        val language = ChatLanguage.resolve("es", "en")
        assertEquals("在线客服", language.title("在线客服"))
        assertEquals("  Solved  ", language.solvedLabel(true, "  Solved  "))
        assertEquals("No resuelto", language.solvedLabel(false, "  "))
        assertEquals("非常满意", language.ratingCaption(5, "Excellent", "非常满意"))
        assertEquals("Excellent", language.ratingCaption(5, "Excellent", " "))
        assertEquals("1 estrella", language.ratingCaption(1, " "))
        assertEquals("4 estrellas", language.ratingCaption(4, null))
        assertEquals("2 de 5 estrellas", language.starDescription(2))
        assertEquals("备注 (obligatorio)", language.remarkHint("备注", true))
        assertEquals("备注", language.remarkHint("备注", false))
        assertEquals("请输入评价内容（必填）", ChatLanguage.ZH_CN.remarkHint(" ", true))
    }

    @Test
    fun `聊天文案_结束占位与错误本地化但不翻译消息或显示异常详情`() {
        val language = ChatLanguage.resolve(null, "es-MX")
        assertEquals("Conversación cerrada", MessageDisplayRules.displayText("close", "", language))
        assertEquals("Conversation closed", MessageDisplayRules.displayText("close", "Conversation closed", language))
        assertEquals("[custom]", MessageDisplayRules.displayText("custom", "", language))
        val expired = HermesLiveChatException(HermesLiveChatError.SATISFACTION_EXPIRED, message = "expired")
        assertEquals("Evaluación caducada", language.errorMessage(expired, language.submitFailed))
        assertEquals("No se pudo enviar el mensaje", language.errorMessage(Exception("timeout"), language.sendFailed))
    }
}
