package com.mobene.hermes.livechat.ui

import android.animation.ValueAnimator
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.InsetDrawable
import android.graphics.drawable.RippleDrawable
import android.graphics.drawable.RotateDrawable
import android.graphics.drawable.StateListDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.Editable
import android.text.InputType
import android.text.SpannableString
import android.text.Spanned
import android.text.TextWatcher
import android.text.style.ForegroundColorSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowInsets
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.app.Dialog
import com.mobene.hermes.livechat.Conversation
import com.mobene.hermes.livechat.ConversationSatisfaction
import com.mobene.hermes.livechat.HermesLiveChat
import com.mobene.hermes.livechat.HermesLiveChatError
import com.mobene.hermes.livechat.HermesLiveChatException
import com.mobene.hermes.livechat.HermesLiveChatEvent
import com.mobene.hermes.livechat.LiveChatConnectionState
import com.mobene.hermes.livechat.Message
import com.mobene.hermes.livechat.R
import com.mobene.hermes.livechat.SatisfactionFormConfig
import com.mobene.hermes.livechat.SatisfactionSubmission
import com.mobene.hermes.livechat.VisitorIdentity
import com.mobene.hermes.livechat.internal.ChatLanguage
import com.mobene.hermes.livechat.internal.MessageContentType
import com.mobene.hermes.livechat.internal.MessageDisplayRules
import com.mobene.hermes.livechat.internal.MessageSenderType
import com.mobene.hermes.livechat.internal.optStringOrNull
import io.noties.markwon.AbstractMarkwonPlugin
import io.noties.markwon.Markwon
import io.noties.markwon.core.MarkwonTheme
import io.noties.markwon.image.ImagesPlugin
import io.noties.markwon.linkify.LinkifyPlugin
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.sin

class HermesLiveChatActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private lateinit var identity: VisitorIdentity
    private lateinit var strings: ChatLanguage
    private lateinit var messages: LinearLayout
    private lateinit var scroll: ScrollView
    private lateinit var input: EditText
    private lateinit var status: TextView
    private lateinit var errorBanner: TextView
    private lateinit var composer: LinearLayout
    private lateinit var attachButton: ImageButton
    private lateinit var sendButton: Button
    private lateinit var loadingOverlay: LinearLayout
    private lateinit var loadingDots: LoadingDotsView
    private lateinit var loadingLabel: TextView
    private var started = false
    private var loading = false
    private var sending = false
    private var uploadingImage = false
    private var sessionBlocked = false
    private var eventsJob: Job? = null
    private val messageKeys = mutableSetOf<String>()
    private val readMarkedMessageIds = mutableSetOf<String>()
    private var welcomePlaceholder: View? = null
    private var welcomePlaceholderText: String? = null
    private var hasPersistedWelcome = false
    private var pendingBubble: View? = null
    private var pendingText: String? = null
    private var suppressMessageScroll = false
    private var needsScrollAfterSuppressedUpdate = false
    // Keep the rating snapshots with collapsed history. Messages are fetched on demand.
    private var historyConversations: List<Conversation> = emptyList()
    private var historyLoading = false
    private var historyToggle: TextView? = null
    private var historyPullStartY: Float? = null
    private var historyPullTriggered = false
    private val satisfactionCards = mutableMapOf<String, View>()
    private val satisfactionAutoShown = mutableSetOf<String>()
    private var satisfactionDialog: Dialog? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val visitor = VisitorIdentity.fromJson(intent.getStringExtra(EXTRA_IDENTITY).orEmpty())
        strings = ChatLanguage.resolve(intent.getStringExtra(EXTRA_LOCALE), visitor.locale)
        identity = if (visitor.locale == strings.tag) visitor else visitor.copy(locale = strings.tag)
        title = strings.title(intent.getStringExtra(EXTRA_TITLE))
        configureWindow()
        buildUi()
        subscribeEvents()
        status.text = HermesLiveChat.connectionState.label()
        if (intent.getBooleanExtra(EXTRA_START_ON_OPEN, false)) {
            bootstrapSessionAndWelcome()
        } else {
            loadWelcome()
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_IMAGE && resultCode == RESULT_OK) {
            data?.data?.let(::sendImage)
        }
    }

    override fun onDestroy() {
        eventsJob?.cancel()
        scope.cancel()
        satisfactionDialog?.dismiss()
        satisfactionDialog = null
        super.onDestroy()
    }

    private fun configureWindow() {
        window.setSoftInputMode(
            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
                WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            window.statusBarColor = SCREEN_BACKGROUND
            window.navigationBarColor = SCREEN_BACKGROUND
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false)
        }
    }

    private fun buildUi() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(SCREEN_BACKGROUND)
        }
        root.addView(buildHeader(), LinearLayout.LayoutParams.MATCH_PARENT, dp(56))
        root.addView(buildErrorBanner(), LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        root.addView(buildScrollContainer(), LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        root.addView(buildComposer(), LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        setContentView(root)
        applyInsets(root)
        status.tag = "status"
    }

    private fun buildScrollContainer(): FrameLayout {
        val container = FrameLayout(this)
        scroll = ScrollView(this).apply {
            isFillViewport = true
            clipToPadding = false
            setPadding(0, dp(6), 0, dp(8))
            // Pulling to the very top reveals collapsed history, mirroring the
            // toggle bar tap. Guarded inside loadHistory so it fires at most once.
            setOnScrollChangeListener { _, _, scrollY, _, _ ->
                if (scrollY <= 0) loadHistory()
            }
            setOnTouchListener { _, event ->
                handleHistoryPull(event)
                false
            }
        }
        messages = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(8), 0, dp(8))
        }
        scroll.addView(
            messages,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
            ),
        )
        container.addView(
            scroll,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        loadingOverlay = buildLoadingOverlay()
        container.addView(
            loadingOverlay,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER,
            ),
        )
        return container
    }

    private fun buildComposer(): LinearLayout {
        composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.BOTTOM
            setPadding(dp(16), dp(10), dp(16), dp(10))
            setBackgroundColor(Color.WHITE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                elevation = dp(8).toFloat()
            }
        }
        input = buildInputField()
        attachButton = buildAttachButton()
        composer.addView(attachButton, LinearLayout.LayoutParams(dp(42), dp(42)).apply {
            marginEnd = dp(8)
        })
        composer.addView(
            input,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(10)
            },
        )
        sendButton = buildSendButton()
        composer.addView(sendButton, LinearLayout.LayoutParams(WRAP_CONTENT, dp(42)))
        updateSendButtonState()
        return composer
    }

    private fun buildLoadingOverlay(): LinearLayout {
        loadingLabel = TextView(this).apply {
            text = strings.loading
            textSize = 13f
            setTextColor(TEXT_SECONDARY)
        }
        return LinearLayout(this).apply {
            visibility = View.GONE
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(14), dp(10), dp(14), dp(10))
            background = rounded(Color.WHITE, BORDER, dp(1), dp(18).toFloat())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                elevation = dp(6).toFloat()
            }
            loadingDots = LoadingDotsView(this@HermesLiveChatActivity)
            addView(loadingDots, LinearLayout.LayoutParams(dp(46), dp(22)).apply {
                marginEnd = dp(8)
            })
            addView(loadingLabel)
        }
    }

    private fun buildInputField(): EditText = EditText(this).apply {
        hint = strings.typeMessage
        textSize = 15f
        setTextColor(TEXT_PRIMARY)
        setHintTextColor(TEXT_MUTED)
        background = rounded(
            color = Color.WHITE,
            strokeColor = BORDER,
            strokeWidth = dp(1),
            radius = dp(20).toFloat(),
        )
        setPadding(dp(16), dp(9), dp(16), dp(9))
        minHeight = dp(42)
        setSingleLine(false)
        maxLines = 4
        inputType = InputType.TYPE_CLASS_TEXT or
            InputType.TYPE_TEXT_FLAG_MULTI_LINE or
            InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
        imeOptions = EditorInfo.IME_ACTION_SEND or EditorInfo.IME_FLAG_NO_EXTRACT_UI
        setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEND) {
                sendText()
                true
            } else {
                false
            }
        }
        addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = updateSendButtonState()
            override fun afterTextChanged(s: Editable?) = Unit
        })
    }

    private fun buildAttachButton(): ImageButton = ImageButton(this).apply {
        contentDescription = strings.attachImage
        setImageResource(android.R.drawable.ic_menu_gallery)
        setColorFilter(TEXT_SECONDARY)
        background = rounded(
            color = Color.WHITE,
            strokeColor = BORDER,
            strokeWidth = dp(1),
            radius = dp(21).toFloat(),
        )
        setPadding(dp(9), dp(9), dp(9), dp(9))
        scaleType = ImageView.ScaleType.CENTER
        setOnClickListener {
            if (!loading && !sending && !uploadingImage) {
                startActivityForResult(
                    Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "image/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                    },
                    REQ_PICK_IMAGE,
                )
            }
        }
    }

    private fun buildSendButton(): Button = Button(this).apply {
        text = strings.send
        setAllCaps(false)
        setPadding(dp(12), 0, dp(12), 0)
        textSize = 14f
        setTextColor(Color.WHITE)
        isEnabled = false
        alpha = 0.5f
        minWidth = dp(72)
        minHeight = dp(42)
        minimumHeight = 0
        minimumWidth = 0
        background = rounded(PRIMARY, radius = dp(20).toFloat())
        setOnClickListener { sendText() }
    }

    private fun buildHeader(): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), 0, dp(16), 0)
            setBackgroundColor(Color.WHITE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                elevation = dp(2).toFloat()
            }

            addView(TextView(this@HermesLiveChatActivity).apply {
                text = "‹"
                contentDescription = strings.back
                textSize = 32f
                gravity = Gravity.CENTER
                setTextColor(TEXT_PRIMARY)
                setOnClickListener { finish() }
            }, LinearLayout.LayoutParams(dp(44), LinearLayout.LayoutParams.MATCH_PARENT))

            addView(TextView(this@HermesLiveChatActivity).apply {
                text = this@HermesLiveChatActivity.title
                textSize = 17f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(TEXT_PRIMARY)
                gravity = Gravity.CENTER_VERTICAL
                maxLines = 1
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f))

            status = TextView(this@HermesLiveChatActivity).apply {
                text = strings.idle
                textSize = 12f
                setTextColor(TEXT_SECONDARY)
                setPadding(dp(10), dp(4), dp(10), dp(4))
                background = rounded(SURFACE_MUTED, radius = dp(14).toFloat())
                gravity = Gravity.CENTER
            }
            addView(status, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(28)))
        }
    }

    private fun buildErrorBanner(): TextView =
        TextView(this).apply {
            visibility = View.GONE
            textSize = 13f
            setTextColor(ERROR_TEXT)
            setPadding(dp(16), dp(8), dp(16), dp(8))
            setBackgroundColor(ERROR_BACKGROUND)
            maxLines = 3
        }

    private fun applyInsets(root: LinearLayout) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return

        val baseComposerLeft = composer.paddingLeft
        val baseComposerTop = composer.paddingTop
        val baseComposerRight = composer.paddingRight
        val baseComposerBottom = composer.paddingBottom

        root.setOnApplyWindowInsetsListener { _, insets ->
            val bars = insets.getInsets(WindowInsets.Type.systemBars())
            val ime = insets.getInsets(WindowInsets.Type.ime())
            root.setPadding(bars.left, bars.top, bars.right, 0)
            composer.setPadding(
                baseComposerLeft,
                baseComposerTop,
                baseComposerRight,
                baseComposerBottom + max(bars.bottom, ime.bottom),
            )
            scroll.post { scroll.fullScroll(ScrollView.FOCUS_DOWN) }
            insets
        }
        root.requestApplyInsets()
    }

    private fun subscribeEvents() {
        eventsJob = scope.launch {
            HermesLiveChat.events.collect { event ->
                when (event) {
                    is HermesLiveChatEvent.ConnectionStateChanged -> status.text = event.state.label()
                    is HermesLiveChatEvent.MessageReceived -> addMessage(event.message)
                    is HermesLiveChatEvent.ConversationUpdated -> {
                        if (event.conversation.status == "closed") started = false
                        event.conversation.satisfaction?.let { renderSatisfaction(event.conversation, it, true) }
                    }
                    is HermesLiveChatEvent.MessageRead -> Unit
                    is HermesLiveChatEvent.Error -> handleSessionError(event.error)
                }
            }
        }
    }

    private fun satisfactionExpired(sat: ConversationSatisfaction): Boolean {
        if (sat.status == "expired") return true
        if (sat.status != "pending" && sat.status != "skipped") return false
        val expiresAt = sat.expiresAt ?: return false
        return System.currentTimeMillis() / 1000 >= expiresAt
    }

    private fun SatisfactionFormConfig?.solvedLabel(solved: Boolean): String {
        val key = if (solved) "solved_label" else "unsolved_label"
        return strings.solvedLabel(solved, this?.solvedItem?.optStringOrNull(key))
    }

    private fun satisfactionResultCard(sat: ConversationSatisfaction): LinearLayout {
        val config = sat.formConfig
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(Color.WHITE, BORDER, dp(1), dp(12).toFloat())
            setPadding(dp(14), dp(12), dp(14), dp(12))
            val width = minOf(dp(224), resources.displayMetrics.widthPixels - dp(28))
            layoutParams = LinearLayout.LayoutParams(width, WRAP_CONTENT).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                topMargin = dp(8)
                bottomMargin = dp(8)
            }
        }
        fun label(value: String, color: Int) = TextView(this).apply {
            text = value
            textSize = 12f
            includeFontPadding = false
            minHeight = dp(17)
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            setTextColor(color)
        }
        fun addRow(view: View) {
            card.addView(view, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply {
                if (card.childCount > 0) topMargin = dp(6)
            })
        }

        val thanks = config?.thankYouText?.takeIf { it.isNotBlank() } ?: strings.thanks
        addRow(label(thanks, TEXT_PRIMARY).apply { setTypeface(typeface, Typeface.BOLD) })
        // Old snapshots may lack form_config. Only an explicit disable hides a saved answer.
        val rating = sat.rating
        if (rating != null && config?.ratingItem?.optBoolean("enabled", true) != false) {
            val row = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
            for (star in 1..5) {
                row.addView(ImageView(this).apply {
                    setImageResource(android.R.drawable.btn_star_big_on)
                    setColorFilter(if (star <= rating) 0xfff59e0b.toInt() else BORDER)
                    if (star == 1) contentDescription = strings.starDescription(rating)
                }, dp(16), dp(16))
            }
            val configured = config?.ratingItem?.optJSONObject("labels")?.optStringOrNull(rating.toString())
            val caption = strings.ratingCaption(rating, configured, sat.ratingLabel)
            row.addView(label(caption, 0xffd97706.toInt()).apply {
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                setPadding(dp(4), 0, 0, 0)
            }, LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
            addRow(row)
        }
        if (sat.solved != null && config?.solvedItem?.optBoolean("enabled", true) != false) {
            addRow(label(config.solvedLabel(sat.solved), TEXT_SECONDARY))
        }
        if (!sat.remark.isNullOrBlank() && config?.remarkItem?.optBoolean("enabled", true) != false) {
            addRow(label("“${sat.remark}”", 0xff64748b.toInt()))
        }
        return card
    }

    private fun renderSatisfaction(conversation: Conversation, sat: ConversationSatisfaction, auto: Boolean) {
        if (sat.status == "not_invited") {
            satisfactionCards.remove(conversation.uuid)?.let(messages::removeView)
            return
        }
        val card = if (sat.status == "evaluated") satisfactionResultCard(sat) else {
            val expired = satisfactionExpired(sat)
            val invitation = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(16), dp(10), dp(16), dp(10))
                setBackgroundColor(SURFACE_MUTED)
            }
            invitation.addView(TextView(this).apply {
                text = if (expired) strings.ratingExpired else strings.ratingTitle
                textSize = 15f
            })
            if (!expired) {
                invitation.addView(Button(this).apply {
                    setAllCaps(false)
                    text = strings.rateNow
                    setOnClickListener { showSatisfactionDialog(conversation, sat) }
                })
                if (auto && sat.status == "pending" && satisfactionAutoShown.add(conversation.uuid)) {
                    invitation.post { showSatisfactionDialog(conversation, sat) }
                }
            }
            invitation
        }
        // Submission and the event echo must update the same conversation in place.
        val previous = satisfactionCards.put(conversation.uuid, card)
        if (previous != null) replaceMessageRow(previous, card) else messages.addView(card)
        if (messages.getChildAt(messages.childCount - 1) === card) requestScrollToBottom()
    }

    // Keep the touch target taller than the visible pill, without host button insets.
    private fun satisfactionButton(label: String, surface: Drawable, inset: Int) = Button(this, null, 0).apply {
        val ripple = RippleDrawable(ColorStateList.valueOf(0x20000000), surface, null)
        background = InsetDrawable(ripple, 0, dp(inset), 0, dp(inset))
        text = label
        textSize = 14f
        setAllCaps(false)
        isFocusable = true
        includeFontPadding = false
        gravity = Gravity.CENTER
        minWidth = 0
        minHeight = dp(48)
        stateListAnimator = null
        setPadding(dp(14), dp(10), dp(14), dp(10))
    }

    private fun satisfactionChoice(label: String, solved: Boolean): Button {
        val selected = intArrayOf(android.R.attr.state_selected)
        val normal = intArrayOf()
        val tint = ColorStateList(arrayOf(selected, normal), intArrayOf(PRIMARY, TEXT_SECONDARY))
        val thumb = requireNotNull(getDrawable(R.drawable.hermes_livechat_ic_thumb_up)).mutate()
        thumb.setTintList(tint)
        val icon = if (solved) thumb else RotateDrawable().apply {
            drawable = thumb
            toDegrees = 180f
            setLevel(10000)
        }
        val pill = StateListDrawable().apply {
            addState(selected, rounded(0xffeff6ff.toInt(), PRIMARY, dp(1), dp(32).toFloat()))
            addState(normal, rounded(Color.WHITE, BORDER, dp(1), dp(32).toFloat()))
        }
        return satisfactionButton(label, pill, inset = 6).apply {
            setTextColor(tint)
            compoundDrawablePadding = dp(6)
            setCompoundDrawablesRelativeWithIntrinsicBounds(icon, null, null, null)
        }
    }

    private fun showSatisfactionDialog(conversation: Conversation, sat: ConversationSatisfaction) {
        if (satisfactionExpired(sat)) { renderSatisfaction(conversation, sat, false); return }
        satisfactionDialog?.dismiss()
        val dialog = Dialog(this, android.R.style.Theme_Material_Light_Dialog_NoActionBar)
        satisfactionDialog = dialog
        val config = sat.formConfig
        // JSONObject? 在 lambda / && 链中不会被智能转换为非空，这里一次性取出开关与文案。
        val solvedItem = config?.solvedItem
        val ratingItem = config?.ratingItem
        val remarkItem = config?.remarkItem
        val solvedEnabled = solvedItem?.optBoolean("enabled") == true
        val solvedRequired = solvedItem?.optBoolean("required") == true
        val ratingEnabled = ratingItem?.optBoolean("enabled") == true
        val ratingRequired = ratingItem?.optBoolean("required") == true
        val remarkEnabled = remarkItem?.optBoolean("enabled") == true
        val remarkRequired = remarkItem?.optBoolean("required") == true
        val requireOnLowRating = remarkItem?.optBoolean("require_on_low_rating") == true
        val remarkPlaceholder = remarkItem?.optStringOrNull("placeholder")
        fun row(top: Int = 0) = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply {
            topMargin = dp(top)
        }
        fun divider() = View(this).apply { setBackgroundColor(BORDER) }
        val iconRipple = ColorStateList.valueOf(0x20000000)
        val skip = Button(this, null, 0).apply {
            text = "×"
            isFocusable = true
            gravity = Gravity.CENTER
            includeFontPadding = false
            contentDescription = strings.skip
            textSize = 24f
            setTextColor(TEXT_SECONDARY)
            setPadding(0, 0, 0, 0)
            background = RippleDrawable(iconRipple, null, rounded(Color.WHITE, radius = dp(24).toFloat()))
        }
        val header = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), 0, dp(4), 0)
            addView(TextView(context).apply {
                text = config?.modalTitle?.takeIf { it.isNotBlank() } ?: strings.ratingTitle
                textSize = 14f
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                setTextColor(TEXT_PRIMARY)
                setPadding(0, dp(10), 0, dp(10))
            }, LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
            addView(skip, dp(48), dp(48))
        }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(16), dp(14), dp(16), dp(12))
        }
        val error = TextView(this).apply {
            visibility = View.GONE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_ASSERTIVE
            gravity = Gravity.CENTER
            textSize = 13f
            setTextColor(ERROR_TEXT)
        }

        var solvedValue: Boolean? = null
        if (solvedEnabled) {
            val prompt = solvedItem?.optStringOrNull("prompt")?.takeIf { it.isNotBlank() } ?: strings.solvedPrompt
            box.addView(TextView(this).apply {
                text = if (solvedRequired) SpannableString("* $prompt").apply {
                    setSpan(ForegroundColorSpan(ERROR_TEXT), 0, 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                } else prompt
                gravity = Gravity.CENTER
                textSize = 14f
                setTextColor(TEXT_PRIMARY)
            }, row())
            val yes = satisfactionChoice(config.solvedLabel(true), true)
            val no = satisfactionChoice(config.solvedLabel(false), false)
            fun select(value: Boolean) {
                solvedValue = if (solvedValue == value) null else value
                yes.isSelected = solvedValue == true
                no.isSelected = solvedValue == false
                error.visibility = View.GONE
            }
            yes.setOnClickListener { select(true) }
            no.setOnClickListener { select(false) }
            box.addView(LinearLayout(this).apply {
                isBaselineAligned = false
                addView(yes, LinearLayout.LayoutParams(WRAP_CONTENT, MATCH_PARENT, 1f))
                addView(no, LinearLayout.LayoutParams(WRAP_CONTENT, MATCH_PARENT, 1f).apply { marginStart = dp(12) })
            }, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { topMargin = dp(6) })
            if (ratingEnabled) box.addView(divider(), row(10).apply { height = dp(1) })
        }

        var ratingValue: Int? = if (ratingItem?.optString("default_select") == "five_stars") 5 else null
        val remark = if (remarkEnabled) EditText(this).apply {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
            imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI
            gravity = Gravity.TOP or Gravity.START
            textSize = 14f
            setTextColor(TEXT_PRIMARY)
            setHintTextColor(TEXT_MUTED)
            background = rounded(Color.WHITE, BORDER, dp(1), dp(10).toFloat())
            setPadding(dp(12), dp(10), dp(12), dp(10))
            minHeight = dp(72)
            maxLines = 4
            filters = arrayOf(android.text.InputFilter.LengthFilter(500))
        } else null
        val levelsJson = remarkItem?.optJSONArray("required_rating_levels")
        val lowRatingLevels = (0 until (levelsJson?.length() ?: 0)).mapNotNull { levelsJson?.optInt(it) }
        val remarkRequiredNow = {
            val selected = ratingValue
            remarkEnabled &&
                (remarkRequired ||
                    (ratingEnabled && requireOnLowRating && selected != null && lowRatingLevels.contains(selected)))
        }
        fun refreshRemarkHint() {
            remark?.hint = strings.remarkHint(remarkPlaceholder, remarkRequiredNow())
        }
        if (ratingEnabled) {
            val ratingLabels = ratingItem?.optJSONObject("labels")
            val caption = TextView(this).apply {
                gravity = Gravity.CENTER
                setTextColor(TEXT_SECONDARY)
                textSize = 13f
            }
            val stars = LinearLayout(this).apply { gravity = Gravity.CENTER }
            val buttons = (1..5).map { value ->
                ImageButton(this, null, 0).apply {
                    contentDescription = strings.starDescription(value)
                    isFocusable = true
                    background = RippleDrawable(iconRipple, null, rounded(Color.WHITE, radius = dp(20).toFloat()))
                    setImageResource(android.R.drawable.btn_star_big_on)
                    scaleType = ImageView.ScaleType.FIT_CENTER
                    setPadding(dp(6), dp(10), dp(6), dp(10))
                    stars.addView(this, LinearLayout.LayoutParams(dp(40), dp(48), 1f))
                }
            }
            fun refreshStars() {
                buttons.forEachIndexed { index, button ->
                    button.isSelected = ratingValue == index + 1
                    button.setColorFilter(if (index < (ratingValue ?: 0)) 0xfffbbf24.toInt() else 0xffcbd5e1.toInt())
                }
                val label = ratingValue?.let { ratingLabels?.optStringOrNull(it.toString()) }
                caption.text = strings.ratingCaption(ratingValue, label)
            }
            buttons.forEachIndexed { index, button ->
                val value = index + 1
                button.setOnClickListener {
                    ratingValue = if (ratingValue == value) null else value
                    refreshStars()
                    refreshRemarkHint()
                    error.visibility = View.GONE
                }
            }
            refreshStars()
            box.addView(stars, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply {
                if (solvedEnabled) topMargin = dp(4)
            })
            box.addView(caption, row())
        }
        if (remark != null) {
            refreshRemarkHint()
            val counter = TextView(this).apply {
                text = "0/500"
                gravity = Gravity.END
                textSize = 12f
                setTextColor(TEXT_SECONDARY)
            }
            remark.addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(s: Editable?) {
                    counter.text = "${s?.length ?: 0}/500"
                    error.visibility = View.GONE
                }
            })
            box.addView(remark, row(if (solvedEnabled || ratingEnabled) 14 else 0))
            box.addView(counter, row(4))
        }

        val submitLabel = config?.submitButtonText?.takeIf { it.isNotBlank() } ?: strings.submit
        val submit = satisfactionButton(submitLabel, rounded(PRIMARY, radius = dp(32).toFloat()), inset = 4).apply {
            setTextColor(Color.WHITE)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }
        box.addView(error, row(8))
        box.addView(submit, row(10))
        val sheet = ScrollView(this).apply {
            background = rounded(Color.WHITE, radius = dp(14).toFloat())
            clipToOutline = true
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                addView(header, row())
                addView(divider(), MATCH_PARENT, dp(1))
                addView(box, row())
            }, MATCH_PARENT, WRAP_CONTENT)
        }
        fun showError(message: String) {
            error.text = message
            error.visibility = View.VISIBLE
            sheet.post { sheet.smoothScrollTo(0, box.top + submit.top - error.height) }
        }

        submit.setOnClickListener {
            val text = remark?.text?.toString()?.trim().orEmpty()
            if (solvedEnabled && solvedRequired && solvedValue == null) {
                showError(strings.solvedRequired); return@setOnClickListener
            }
            if (ratingEnabled && ratingRequired && ratingValue == null) {
                showError(strings.ratingRequired); return@setOnClickListener
            }
            if (remarkEnabled && remarkRequired && text.isEmpty()) {
                showError(strings.remarkRequired); return@setOnClickListener
            }
            if (remarkRequiredNow() && text.isEmpty()) {
                showError(strings.ratingRemarkRequired); return@setOnClickListener
            }
            submit.isEnabled = false
            submit.text = strings.submitting
            submit.alpha = 0.6f
            error.visibility = View.GONE
            scope.launch {
                runCatching {
                    HermesLiveChat.submitSatisfaction(
                        conversation.uuid,
                        SatisfactionSubmission(solvedValue, ratingValue, text.takeIf { it.isNotEmpty() }),
                    )
                }.onSuccess { result ->
                    dialog.dismiss()
                    renderSatisfaction(conversation, result, false)
                }.onFailure { failure ->
                    submit.isEnabled = true
                    submit.alpha = 1f
                    submit.text = submitLabel
                    showError(strings.errorMessage(failure, strings.submitFailed))
                }
            }
        }
        skip.setOnClickListener {
            skip.isEnabled = false
            scope.launch {
                runCatching { HermesLiveChat.skipSatisfaction(conversation.uuid) }
                    .onSuccess { result -> dialog.dismiss(); renderSatisfaction(conversation, result, false) }
                    .onFailure { failure ->
                        skip.isEnabled = true
                        showError(strings.errorMessage(failure, strings.skipFailed))
                    }
            }
        }
        dialog.setContentView(FrameLayout(this).apply {
            setPadding(dp(10), dp(10), dp(10), dp(10))
            addView(sheet, MATCH_PARENT, WRAP_CONTENT)
        })
        dialog.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            setGravity(Gravity.BOTTOM)
            addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            setDimAmount(0.45f)
            setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN)
        }
        dialog.show()
        dialog.window?.setLayout(MATCH_PARENT, WRAP_CONTENT)
    }

    private fun loadWelcome() {
        scope.launch {
            setLoading(strings.loadingWelcome)
            try {
                loadWelcomeOnce()
            } finally {
                setLoading(null)
            }
        }
    }

    private suspend fun loadWelcomeOnce() {
        runCatching {
            HermesLiveChat.prefetchWelcome(strings.tag)
        }.onSuccess {
            clearErrorBanner()
            if (it.isNotBlank()) showWelcomePlaceholder(it)
        }.onFailure {
            showErrorBanner(strings.errorMessage(it, strings.welcomeFailed))
        }
    }

    private fun bootstrapSessionAndWelcome() {
        if (started) return
        scope.launch {
            setLoading(strings.loadingChat)
            try {
                runCatching {
                    startSessionAndLoadHistory()
                }.onFailure {
                    handleSessionError(it)
                }
                if (!started && !sessionBlocked) loadWelcomeOnce()
            } finally {
                setLoading(null)
            }
        }
    }

    private fun ensureSession() {
        if (started) return
        scope.launch {
            runCatching {
                startSessionAndLoadHistory()
            }.onFailure {
                handleSessionError(it)
            }
        }
    }

    private fun sendText() {
        val text = input.text.toString().trim()
        if (text.isEmpty() || sending || uploadingImage || sessionBlocked) return
        input.setText("")
        setSending(true)
        showPendingBubble(text)
        scope.launch {
            runCatching {
                if (!started) {
                    startSessionAndLoadHistory()
                }
                HermesLiveChat.sendTextMessages(text)
            }.onSuccess {
                performMessageUpdatesWithoutAnimation {
                    clearErrorBanner()
                    it.forEach(::addMessage)
                    removePendingBubble()
                }
            }.onFailure {
                performMessageUpdatesWithoutAnimation {
                    removePendingBubble()
                    input.setText(text)
                    handleSessionError(it, fallback = strings.sendFailed)
                }
            }.also {
                setSending(false)
            }
        }
    }

    private fun sendImage(uri: Uri) {
        if (sending || uploadingImage || sessionBlocked) return
        setUploadingImage(true)
        scope.launch {
            val attachment = runCatching { readImageAttachment(uri) }.getOrElse {
                handleSessionError(it, fallback = strings.readImageFailed)
                setUploadingImage(false)
                return@launch
            }
            runCatching {
                if (!started) {
                    startSessionAndLoadHistory()
                }
                HermesLiveChat.sendImageMessages(
                    bytes = attachment.bytes,
                    mimeType = attachment.mimeType,
                    filename = attachment.filename,
                )
            }.onSuccess {
                clearErrorBanner()
                it.forEach(::addMessage)
            }.onFailure {
                handleSessionError(it, fallback = strings.sendImageFailed)
            }.also {
                setUploadingImage(false)
            }
        }
    }

    private fun setLoading(text: String?) {
        loading = !text.isNullOrBlank()
        if (text.isNullOrBlank()) {
            loadingOverlay.visibility = View.GONE
            loadingDots.stopAnimating()
            input.isEnabled = !sending && !uploadingImage && !sessionBlocked
            updateSendButtonState()
            return
        }
        loadingLabel.text = text
        loadingOverlay.visibility = View.VISIBLE
        loadingDots.startAnimating()
        input.isEnabled = false
        updateSendButtonState()
    }

    private fun setSending(value: Boolean) {
        sending = value
        input.isEnabled = !value && !loading && !uploadingImage && !sessionBlocked
        updateSendButtonState()
    }

    private fun setUploadingImage(value: Boolean) {
        uploadingImage = value
        input.isEnabled = !value && !loading && !sending && !sessionBlocked
        updateSendButtonState()
    }

    private fun updateSendButtonState() {
        if (!::sendButton.isInitialized) return
        val hasText = input.text.toString().trim().isNotEmpty()
        val busy = loading || sending || uploadingImage || sessionBlocked
        if (::attachButton.isInitialized) {
            attachButton.isEnabled = !busy
            attachButton.alpha = if (busy) 0.5f else 1f
        }
        sendButton.isEnabled = !busy && hasText
        sendButton.text = when {
            sessionBlocked -> strings.unavailable
            loading -> strings.loading
            uploadingImage -> strings.uploading
            sending -> strings.sending
            else -> strings.send
        }
        sendButton.alpha = if (busy) {
            0.68f
        } else if (hasText) {
            1f
        } else {
            0.5f
        }
    }

    private fun handleSessionError(error: Throwable, fallback: String = strings.sessionFailed) {
        val livechatError = error as? HermesLiveChatException
        if (livechatError?.error == HermesLiveChatError.APP_INIT_TOKEN_INVALID ||
            livechatError?.error == HermesLiveChatError.APP_INIT_TOKEN_EXPIRED
        ) {
            blockSession(strings.identityFailed)
            return
        }
        if (sessionBlocked) return
        showErrorBanner(strings.errorMessage(error, fallback))
    }

    private fun blockSession(message: String) {
        if (!sessionBlocked) {
            sessionBlocked = true
            performMessageUpdatesWithoutAnimation {
                removePendingBubble()
                removeWelcomePlaceholder()
            }
            showErrorBanner(message)
        }
        started = false
        input.isEnabled = false
        if (::attachButton.isInitialized) {
            attachButton.isEnabled = false
        }
        updateSendButtonState()
    }

    private suspend fun startSessionAndLoadHistory() {
        HermesLiveChat.startSession(identity)
        started = true
        clearErrorBanner()
        val activeId = HermesLiveChat.currentConversationId
        val listedConversations = runCatching { HermesLiveChat.conversations() }.getOrDefault(emptyList())
        historyConversations = listedConversations.asSequence()
            .filter { it.status == "closed" && it.uuid.isNotEmpty() && it.uuid != activeId }
            .distinctBy { it.uuid }
            .take(3)
            .toList()
        // 重开页面时按服务端持久化的 pending 状态补弹；skipped/evaluated/expired 绝不打扰。
        listedConversations
            .filter { it.status == "closed" && it.satisfaction?.status == "pending" }
            .forEach { conversation -> conversation.satisfaction?.let { renderSatisfaction(conversation, it, true) } }
        activeId?.let { conversationId ->
            HermesLiveChat.history(conversationId).forEach { addMessage(it, allowPendingClaim = false) }
        }
        // Render the prefetched welcome whenever there is no active
        // conversation — first visit, or the previous one is closed.
        // Closed-conversation history is collapsed behind the toggle; the new
        // chat starts with its greeting on top.
        if (activeId == null) {
            loadWelcomeOnce()
        }
        refreshHistoryToggle()
    }

    // refreshHistoryToggle shows or hides the "view earlier messages" bar at the
    // top of the list. It appears only while there is unloaded closed history.
    private fun refreshHistoryToggle() {
        val shouldShow = historyConversations.isNotEmpty()
        if (!shouldShow) {
            historyToggle?.let(messages::removeView)
            historyToggle = null
            return
        }
        val toggle = historyToggle ?: buildHistoryToggle().also {
            historyToggle = it
            messages.addView(it, 0)
        }
        if (messages.indexOfChild(toggle) != 0) {
            messages.removeView(toggle)
            messages.addView(toggle, 0)
        }
        toggle.text = if (historyLoading) strings.loadingHistory else strings.viewHistory
        toggle.isEnabled = !historyLoading
    }

    private fun buildHistoryToggle(): TextView = TextView(this).apply {
        textSize = 13f
        setTextColor(TEXT_SECONDARY)
        gravity = Gravity.CENTER
        setPadding(dp(16), dp(10), dp(16), dp(10))
        setOnClickListener { loadHistory() }
    }

    // loadHistory pulls in one closed conversation at a time, newest first, and
    // reveals it while keeping the visitor's view anchored. If more history is
    // available the toggle remains so the visitor can keep paging upward.
    private fun loadHistory() {
        if (historyLoading) return
        val conversation = historyConversations.firstOrNull() ?: return
        historyLoading = true
        refreshHistoryToggle()
        scope.launch {
            runCatching {
                HermesLiveChat.conversationMessages(conversation.uuid)
            }.onSuccess { loaded ->
                clearErrorBanner()
                historyConversations = historyConversations.filterNot { it.uuid == conversation.uuid }
                prependHistory(conversation, loaded)
            }.onFailure {
                handleSessionError(it, fallback = strings.historyFailed)
            }.also {
                historyLoading = false
                refreshHistoryToggle()
            }
        }
    }

    private fun handleHistoryPull(event: MotionEvent) {
        if (historyLoading || historyConversations.isEmpty()) {
            resetHistoryPull()
            return
        }

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                historyPullStartY = if (scroll.scrollY <= 0) event.rawY else null
                historyPullTriggered = false
            }
            MotionEvent.ACTION_MOVE -> {
                if (scroll.scrollY > 0) {
                    resetHistoryPull()
                    return
                }
                val startY = historyPullStartY ?: event.rawY.also {
                    historyPullStartY = it
                }
                if (!historyPullTriggered && event.rawY - startY >= dp(historyPullThresholdDp)) {
                    historyPullTriggered = true
                    loadHistory()
                }
            }
            MotionEvent.ACTION_UP,
            MotionEvent.ACTION_CANCEL -> resetHistoryPull()
        }
    }

    private fun resetHistoryPull() {
        historyPullStartY = null
        historyPullTriggered = false
    }

    // prependHistory inserts older messages above the current chat, below the
    // toggle bar, and keeps the visitor anchored on what they were reading by
    // offsetting the scroll by the height the inserted rows added.
    private fun prependHistory(conversation: Conversation, history: List<Message>) {
        val previousHeight = messages.height
        val previousScroll = scroll.scrollY
        val firstRow = if (historyToggle != null) 1 else 0
        var insertAt = firstRow
        for (message in history) {
            if (hasMessageIdentity(message)) continue
            rememberMessageKeys(message)
            val row = buildMessageRow(message, mine = message.isMine())
            messages.addView(row, insertAt)
            insertAt += 1
            markMessageReadIfNeeded(message)
        }
        // A result submitted on this page is newer than the collapsed history snapshot.
        if (insertAt > firstRow) {
            val existing = satisfactionCards[conversation.uuid]
            val snapshot = conversation.satisfaction
            if (existing != null) {
                messages.removeView(existing)
                messages.addView(existing, insertAt)
            } else if (snapshot?.status == "evaluated") {
                val card = satisfactionResultCard(snapshot)
                satisfactionCards[conversation.uuid] = card
                messages.addView(card, insertAt)
            }
        }
        // Hide the toggle now that history is loaded, then restore the reading
        // position once layout settles with the new rows measured.
        refreshHistoryToggle()
        scroll.post {
            scroll.scrollTo(0, previousScroll + (messages.height - previousHeight))
        }
    }

    private fun showErrorBanner(text: String) {
        if (!::errorBanner.isInitialized) return
        errorBanner.text = text
        errorBanner.visibility = View.VISIBLE
    }

    private fun clearErrorBanner() {
        if (!::errorBanner.isInitialized || sessionBlocked) return
        errorBanner.text = ""
        errorBanner.visibility = View.GONE
    }

    private fun showWelcomePlaceholder(text: String) {
        // Skip the "already rendered a welcome / messages exist" guards when
        // there is no active conversation — closed history from a prior chat
        // should not suppress the greeting for the new one.
        val hasActive = HermesLiveChat.currentConversationId != null
        if (hasActive) {
            if (hasPersistedWelcome) return
            if (messageKeys.isNotEmpty()) return
        }
        if (welcomePlaceholder != null) return
        val row = buildTextRow(text, mine = false, createdAt = nowSeconds())
        val pendingIndex = pendingBubble?.let(messages::indexOfChild)?.takeIf { it >= 0 }
        if (pendingIndex != null) {
            messages.addView(row, pendingIndex)
        } else {
            messages.addView(row)
        }
        welcomePlaceholder = row
        welcomePlaceholderText = text
        requestScrollToBottom()
    }

    private fun removeWelcomePlaceholder() {
        welcomePlaceholder?.let(messages::removeView)
        welcomePlaceholder = null
        welcomePlaceholderText = null
    }

    // showPendingBubble renders the visitor's outgoing text optimistically while
    // the send is in flight. Server-confirmed text messages claim this row so
    // the UI does not remove and re-add the bubble when the response arrives.
    private fun showPendingBubble(text: String) {
        removePendingBubble()
        pendingText = text
        pendingBubble = addBubble(text, mine = true, createdAt = nowSeconds())
    }

    private fun removePendingBubble() {
        pendingBubble?.let(messages::removeView)
        pendingBubble = null
        pendingText = null
    }

    private fun addMessage(message: Message, allowPendingClaim: Boolean = true) {
        if (hasMessageIdentity(message)) {
            return
        }
        rememberMessageKeys(message)
        if (MessageContentType.fromRaw(message.contentType) == MessageContentType.WELCOME) {
            hasPersistedWelcome = true
            if (claimWelcomePlaceholder(message)) {
                markMessageReadIfNeeded(message)
                requestScrollToBottom()
                return
            }
            if (insertWelcomeBeforePendingIfNeeded(message)) {
                markMessageReadIfNeeded(message)
                requestScrollToBottom()
                return
            }
        }
        if (allowPendingClaim && claimPendingBubble(message)) {
            requestScrollToBottom()
            return
        }

        addBubble(message, mine = message.isMine())
        markMessageReadIfNeeded(message)
    }

    private fun claimWelcomePlaceholder(message: Message): Boolean {
        val placeholder = welcomePlaceholder ?: return false
        if (MessageContentType.fromRaw(message.contentType) != MessageContentType.WELCOME) return false

        val incoming = messageDisplayText(message).trim()
        val existing = welcomePlaceholderText?.trim()
        if (incoming.isNotEmpty() && existing != null && incoming != existing) {
            replaceMessageRow(placeholder, buildMessageRow(message, mine = message.isMine()))
        } else {
            val welcomeIndex = messages.indexOfChild(placeholder)
            val pendingIndex = pendingBubble?.let(messages::indexOfChild) ?: -1
            if (welcomeIndex >= 0 && pendingIndex >= 0 && welcomeIndex > pendingIndex) {
                messages.removeView(placeholder)
                messages.addView(placeholder, pendingIndex)
            }
        }
        welcomePlaceholder = null
        welcomePlaceholderText = null
        return true
    }

    private fun insertWelcomeBeforePendingIfNeeded(message: Message): Boolean {
        if (MessageContentType.fromRaw(message.contentType) != MessageContentType.WELCOME) return false
        val pending = pendingBubble ?: return false
        val row = buildMessageRow(message, mine = message.isMine())
        val index = messages.indexOfChild(pending)
        if (index >= 0) {
            messages.addView(row, index)
        } else {
            messages.addView(row)
        }
        return true
    }

    private fun claimPendingBubble(message: Message): Boolean {
        val pending = pendingBubble ?: return false
        if (!matchesPending(message)) return false

        val incoming = messageDisplayText(message).trim()
        val expected = pendingText?.trim()
        if (expected != null && incoming != expected) {
            replaceMessageRow(pending, buildMessageRow(message, mine = true))
        }
        pendingBubble = null
        pendingText = null
        return true
    }

    private fun replaceMessageRow(oldView: View, newView: View) {
        val index = messages.indexOfChild(oldView)
        messages.removeView(oldView)
        if (index >= 0) {
            messages.addView(newView, index)
        } else {
            messages.addView(newView)
        }
    }

    private fun markMessageReadIfNeeded(message: Message) {
        val messageId = message.uuid.trim()
        val conversationId = message.conversationId.trim()
        if (message.isMine()) return
        if (message.readAt != null) return
        if (messageId.isBlank() || conversationId.isBlank()) return
        if (!readMarkedMessageIds.add(messageId)) return

        scope.launch {
            runCatching {
                HermesLiveChat.markRead(conversationId, messageId)
            }.onFailure {
                readMarkedMessageIds.remove(messageId)
            }
        }
    }

    private fun messageDisplayText(message: Message): String =
        MessageDisplayRules.displayText(message.contentType, message.content.optStringOrNull("text").orEmpty(), strings)

    /** 是否为本地访客自己发出的消息（决定左右对齐与是否纯文本展示）。 */
    private fun Message.isMine(): Boolean = MessageSenderType.fromRaw(senderType).isMine

    private fun hasMessageIdentity(message: Message): Boolean =
        message.uuid.takeIf { it.isNotBlank() }?.let(messageKeys::contains) == true ||
            message.clientMsgId.takeIf { it.isNotBlank() }?.let(messageKeys::contains) == true

    private fun rememberMessageKeys(message: Message) {
        message.uuid.takeIf { it.isNotBlank() }?.let(messageKeys::add)
        message.clientMsgId.takeIf { it.isNotBlank() }?.let(messageKeys::add)
    }

    private fun matchesPending(message: Message): Boolean {
        val text = pendingText ?: return false
        return message.isMine() &&
            MessageContentType.fromRaw(message.contentType) == MessageContentType.TEXT &&
            message.content.optString("text").trim() == text
    }

    private fun addBubble(text: String, mine: Boolean, createdAt: Long? = null): View {
        val row = buildTextRow(text, mine, createdAt)
        messages.addView(row)
        requestScrollToBottom()
        return row
    }

    private fun buildTextRow(text: String, mine: Boolean, createdAt: Long? = null): View {
        val row = bubbleRow(mine)
        val column = bubbleColumn(mine).apply {
            addView(bubbleLabel(text, mine))
            if (createdAt != null && createdAt > 0) addView(bubbleTimestamp(createdAt))
        }
        row.addView(column)
        return row
    }

    private fun addBubble(message: Message, mine: Boolean): View {
        val row = buildMessageRow(message, mine)
        messages.addView(row)
        requestScrollToBottom()
        return row
    }

    private fun requestScrollToBottom() {
        if (suppressMessageScroll) {
            needsScrollAfterSuppressedUpdate = true
            return
        }
        scroll.post { scroll.fullScroll(ScrollView.FOCUS_DOWN) }
    }

    private fun performMessageUpdatesWithoutAnimation(updates: () -> Unit) {
        val wasSuppressing = suppressMessageScroll
        suppressMessageScroll = true
        messages.suppressLayout(true)
        try {
            updates()
        } finally {
            messages.suppressLayout(false)
            suppressMessageScroll = wasSuppressing
        }
        if (!wasSuppressing && needsScrollAfterSuppressedUpdate) {
            needsScrollAfterSuppressedUpdate = false
            scroll.post { scroll.fullScroll(ScrollView.FOCUS_DOWN) }
        }
    }

    private fun buildMessageRow(message: Message, mine: Boolean): View {
        val row = bubbleRow(mine)
        val column = bubbleColumn(mine).apply {
            val imageUrl = if (MessageContentType.fromRaw(message.contentType) == MessageContentType.IMAGE) {
                message.content.optString("url").trim()
            } else {
                ""
            }
            if (imageUrl.isNotEmpty()) {
                addView(imageBubble(imageUrl, mine))
            }
            val text = messageDisplayText(message)
            if (text.isNotEmpty() || imageUrl.isEmpty()) {
                addView(bubbleLabel(text.ifEmpty { "[${strings.image}]" }, mine))
            }
            if (message.createdAt > 0) addView(bubbleTimestamp(message.createdAt))
        }
        row.addView(column)
        return row
    }

    private fun imageBubble(url: String, mine: Boolean): ImageView =
        ImageView(this).apply {
            contentDescription = strings.image
            background = rounded(
                color = if (mine) PRIMARY else Color.WHITE,
                strokeColor = if (mine) PRIMARY else BORDER,
                strokeWidth = if (mine) 0 else dp(1),
                radius = dp(16).toFloat(),
            )
            setPadding(dp(4), dp(4), dp(4), dp(4))
            scaleType = ImageView.ScaleType.FIT_CENTER
            adjustViewBounds = true
            minimumHeight = dp(96)
            maxHeight = dp(320)
            layoutParams = LinearLayout.LayoutParams(
                (resources.displayMetrics.widthPixels * 0.58f).toInt(),
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            ImageLoader.load(this, url)
        }

    private fun bubbleRow(mine: Boolean) = LinearLayout(this).apply {
        gravity = if (mine) Gravity.END else Gravity.START
        setPadding(dp(16), dp(4), dp(16), dp(4))
    }

    private fun bubbleColumn(mine: Boolean) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = if (mine) Gravity.END else Gravity.START
    }

    /**
     * Markwon 渲染器（懒加载，依赖 Activity Context）。
     *
     * 用正式 Markdown 库替代原手写 inline 解析器：
     * - [LinkifyPlugin] 把裸 URL 自动识别为可点击链接；
     * - [ImagesPlugin] 渲染正文内联 `![](url)` 网络图片；
     * - 自定义主题把链接、行内 code、列表 bullet 的配色对齐 widget 调色板。
     *
     * `setMarkdown` 会自动为 TextView 挂上 LinkMovementMethod，无需额外处理点击跳转。
     */
    private val markwon: Markwon by lazy {
        Markwon.builder(this)
            .usePlugin(LinkifyPlugin.create())
            .usePlugin(ImagesPlugin.create())
            .usePlugin(object : AbstractMarkwonPlugin() {
                override fun configureTheme(builder: MarkwonTheme.Builder) {
                    builder
                        .linkColor(PRIMARY)                 // 链接色对齐 widget 主蓝
                        .codeTextColor(TEXT_PRIMARY)        // 行内 code 文字色
                        .codeBackgroundColor(SURFACE_MUTED) // 行内 code 底色 = 弱面色
                        .bulletWidth(dp(5))                 // 无序列表 bullet 直径
                }
            })
            .build()
    }

    private fun bubbleLabel(text: String, mine: Boolean) = TextView(this).apply {
        textSize = 15f
        setTextColor(if (mine) Color.WHITE else TEXT_PRIMARY)
        setLineSpacing(dp(2).toFloat(), 1.0f)
        setPadding(dp(14), dp(10), dp(14), dp(10))
        maxWidth = (resources.displayMetrics.widthPixels * 0.78f).toInt()
        background = rounded(
            color = if (mine) PRIMARY else Color.WHITE,
            strokeColor = if (mine) PRIMARY else BORDER,
            strokeWidth = if (mine) 0 else dp(1),
            radius = dp(16).toFloat(),
        )
        // 本人消息保持纯文本（避免用户输入的 * _ 被误当 markdown 标记）；
        // 对方（bot / 客服 / 系统）消息走 Markwon 渲染，与 widget 一致。
        if (mine) {
            this.text = text
        } else {
            markwon.setMarkdown(this, text)
        }
    }

    private fun bubbleTimestamp(createdAt: Long) = TextView(this).apply {
        text = formatTime(createdAt)
        textSize = 11f
        setTextColor(TEXT_MUTED)
        setPadding(dp(4), dp(4), dp(4), 0)
    }

    private fun nowSeconds(): Long =
        System.currentTimeMillis() / 1000

    private fun formatTime(seconds: Long): String =
        timeFormatter.format(Date(seconds * 1000))

    private suspend fun readImageAttachment(uri: Uri): ImageAttachment = withContext(Dispatchers.IO) {
        val mimeType = contentResolver.getType(uri)?.takeIf { it.startsWith("image/") } ?: "image/jpeg"
        if (mimeType !in allowedImageMimeTypes) {
            throw HermesLiveChatException(HermesLiveChatError.ATTACHMENT_TYPE_INVALID)
        }
        val bytes = contentResolver.openInputStream(uri)?.use { input ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            var total = 0
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                total += read
                if (total > maxImageBytes) {
                    throw HermesLiveChatException(HermesLiveChatError.ATTACHMENT_TOO_LARGE)
                }
                output.write(buffer, 0, read)
            }
            output.toByteArray()
        }
        require(bytes != null && bytes.isNotEmpty())
        ImageAttachment(
            bytes = bytes,
            mimeType = mimeType,
            filename = "image_${System.currentTimeMillis()}.${imageExtension(mimeType)}",
        )
    }

    private fun imageExtension(mimeType: String): String = when (mimeType.lowercase(Locale.US)) {
        "image/png" -> "png"
        "image/gif" -> "gif"
        else -> "jpg"
    }

    private fun LiveChatConnectionState.label(): String = when (this) {
        LiveChatConnectionState.IDLE -> strings.idle
        LiveChatConnectionState.CONNECTING -> strings.connecting
        LiveChatConnectionState.CONNECTED -> strings.connected
        LiveChatConnectionState.DISCONNECTED -> strings.disconnected
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density + 0.5f).toInt()

    private fun rounded(
        color: Int,
        strokeColor: Int? = null,
        strokeWidth: Int = 0,
        radius: Float,
    ): GradientDrawable = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        setColor(color)
        cornerRadius = radius
        if (strokeColor != null && strokeWidth > 0) {
            setStroke(strokeWidth, strokeColor)
        }
    }

    companion object {
        private val SCREEN_BACKGROUND = Color.parseColor("#F5F7FB")
        private val SURFACE_MUTED = Color.parseColor("#F1F5F9")
        private val BORDER = Color.parseColor("#E2E8F0")
        private val PRIMARY = Color.parseColor("#2563EB")
        private val ERROR_BACKGROUND = Color.parseColor("#FEF2F2")
        private val ERROR_TEXT = Color.parseColor("#B91C1C")
        private val TEXT_PRIMARY = Color.parseColor("#111827")
        private val TEXT_SECONDARY = Color.parseColor("#475569")
        private val TEXT_MUTED = Color.parseColor("#94A3B8")

        private const val maxImageBytes = 10 * 1024 * 1024
        private const val historyPullThresholdDp = 48
        private val allowedImageMimeTypes = setOf("image/jpeg", "image/png", "image/gif")
        private val timeFormatter = SimpleDateFormat("MM-dd HH:mm", Locale.US)

        private const val EXTRA_IDENTITY = "identity"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_LOCALE = "locale"
        private const val EXTRA_START_ON_OPEN = "start_on_open"
        private const val REQ_PICK_IMAGE = 9011

        fun open(
            context: Context,
            identity: VisitorIdentity,
            title: String = "",
            locale: String? = null,
            startSessionOnOpen: Boolean = false,
        ) {
            context.startActivity(
                Intent(context, HermesLiveChatActivity::class.java)
                    .putExtra(EXTRA_IDENTITY, identity.toJson().toString())
                    .putExtra(EXTRA_TITLE, title)
                    .putExtra(EXTRA_LOCALE, locale)
                    .putExtra(EXTRA_START_ON_OPEN, startSessionOnOpen),
            )
        }
    }
}

private data class ImageAttachment(
    val bytes: ByteArray,
    val mimeType: String,
    val filename: String,
)

private object ImageLoader {
    fun load(target: ImageView, url: String) {
        Thread {
            runCatching {
                URL(url).openStream().use(BitmapFactory::decodeStream)
            }.onSuccess { bitmap ->
                target.post {
                    if (bitmap == null) {
                        target.setImageResource(android.R.drawable.ic_menu_report_image)
                        return@post
                    }
                    target.setImageBitmap(bitmap)
                    updateImageBounds(target, bitmap.width, bitmap.height)
                }
            }.onFailure {
                target.post {
                    target.setImageResource(android.R.drawable.ic_menu_report_image)
                }
            }
        }.start()
    }

    private fun updateImageBounds(target: ImageView, imageWidth: Int, imageHeight: Int) {
        val params = target.layoutParams ?: return
        val width = if (params.width > 0) {
            params.width
        } else {
            (target.resources.displayMetrics.widthPixels * 0.58f).toInt()
        }
        val contentWidth = max(1, width - target.paddingLeft - target.paddingRight)
        val density = target.resources.displayMetrics.density
        fun dp(value: Int): Int = (value * density + 0.5f).toInt()
        val contentHeight = if (imageWidth > 0 && imageHeight > 0) {
            (contentWidth * imageHeight / imageWidth.toFloat()).toInt()
        } else {
            dp(180)
        }
        params.height = (contentHeight + target.paddingTop + target.paddingBottom)
            .coerceIn(dp(96), dp(320))
        target.layoutParams = params
    }
}

private class LoadingDotsView(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.parseColor("#64748B")
    }
    private val animator = ValueAnimator.ofFloat(0f, 1f).apply {
        duration = 1050L
        repeatCount = ValueAnimator.INFINITE
        addUpdateListener {
            phase = it.animatedValue as Float
            invalidate()
        }
    }
    private var phase = 0f

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val density = resources.displayMetrics.density
        val baseRadius = 3.5f * density
        val spacing = 13f * density
        val centerY = height / 2f
        val startX = width / 2f - spacing

        repeat(3) { index ->
            val wave = ((sin((phase + index * 0.16f) * 2f * PI) + 1f) / 2f).toFloat()
            val scale = 0.72f + wave * 0.36f
            paint.alpha = (90 + wave * 165).toInt()
            canvas.drawCircle(startX + spacing * index, centerY, baseRadius * scale, paint)
        }
    }

    override fun onDetachedFromWindow() {
        stopAnimating()
        super.onDetachedFromWindow()
    }

    fun startAnimating() {
        if (!animator.isStarted) animator.start()
    }

    fun stopAnimating() {
        if (animator.isStarted) animator.cancel()
    }
}
