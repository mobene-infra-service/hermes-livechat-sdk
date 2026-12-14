import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../client.dart';
import '../errors.dart';
import '../internal/message_content.dart';
import '../models.dart';
import '../public_types.dart';
import 'chat_strings.dart';
import 'chat_theme.dart';

class HermesLiveChatLauncher extends StatelessWidget {
  const HermesLiveChatLauncher({
    super.key,
    required this.identity,
    String? title,
    this.locale,
    String? label,
    this.icon = const Icon(Icons.support_agent),
    this.startSessionOnOpen = false,
    this.onError,
  }) : _title = title, _label = label;

  final VisitorIdentity identity;
  final String? _title;
  String get title => _title ?? ChatStrings.resolve(locale, identity.locale).title;
  final String? locale;
  final String? _label;
  String get label => _label ?? ChatStrings.resolve(locale, identity.locale).launcher;
  final Widget icon;
  final bool startSessionOnOpen;
  final ValueChanged<HermesLiveChatException>? onError;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      icon: icon,
      label: Text(label),
      onPressed: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => HermesLiveChatPage(
              identity: identity,
              title: _title,
              locale: locale,
              startSessionOnOpen: startSessionOnOpen,
              onError: onError,
            ),
          ),
        );
      },
    );
  }
}

class HermesLiveChatPage extends StatefulWidget {
  const HermesLiveChatPage({
    super.key,
    required this.identity,
    String? title,
    this.locale,
    this.welcome,
    this.startSessionOnOpen = false,
    this.client,
    this.onError,
  }) : _title = title;

  final VisitorIdentity identity;
  final String? _title;
  ChatStrings get _strings => ChatStrings.resolve(locale, identity.locale);
  String get title => _title ?? _strings.title;
  final String? locale;
  final String? welcome;
  final bool startSessionOnOpen;
  final HermesLiveChat? client;
  final ValueChanged<HermesLiveChatException>? onError;

  @override
  State<HermesLiveChatPage> createState() => _HermesLiveChatPageState();
}

class _HermesLiveChatPageState extends State<HermesLiveChatPage> {
  late final HermesLiveChat _client;
  late final ChatStrings _strings;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _imagePicker = ImagePicker();
  final _messages = <Message>[];
  final _messageKeys = <String>{};
  final _readMarkedMessageIds = <String>{};

  StreamSubscription<HermesLiveChatEvent>? _events;
  ConnectionState _connectionState = ConnectionState.idle;
  String? _welcome;
  String? _errorText;
  bool _loadingWelcome = true;
  bool _starting = false;
  bool _sending = false;
  bool _uploadingImage = false;
  bool _hasSession = false;
  bool _conversationClosed = false;
  bool _sessionBlocked = false;
  // Closed-conversation ids whose messages can be pulled in as history on
  // demand. Populated when a session opens; the messages themselves are not
  // loaded until the visitor taps the toggle bar or scrolls to the top.
  List<String> _historyConversationIds = const [];
  // Session clears its active ID before broadcasting a close. Keep the thread
  // on screen distinct from the historical card the visitor is interacting with.
  String? _displayedConversationId;
  String? _restoredInviteId;
  final _satisfactions = <String, ConversationSatisfaction>{};
  ModalBottomSheetRoute<ConversationSatisfaction>? _satisfactionRoute;
  final Set<String> _satisfactionAutoShown = <String>{};
  bool _historyLoading = false;

  @override
  void initState() {
    super.initState();
    _strings = widget._strings;
    _client = widget.client ?? HermesLiveChat.instance;
    _displayedConversationId = _client.currentConversationId;
    _events = _client.events.listen(_handleEvent);
    _scroll.addListener(_onScroll);
    _bootstrap();
  }

  // The host can refresh identity data before the first send. Only pin the
  // UI language at open, not the credentials used when starting a session.
  VisitorIdentity get _identity {
    final visitor = widget.identity;
    if (visitor.locale == _strings.locale) return visitor;
    return VisitorIdentity(
      customerId: visitor.customerId,
      externalUserId: visitor.externalUserId,
      businessId: visitor.businessId,
      ticketId: visitor.ticketId,
      number: visitor.number,
      email: visitor.email,
      name: visitor.name,
      avatar: visitor.avatar,
      locale: _strings.locale,
      attrs: visitor.attrs,
      identityToken: visitor.identityToken,
    );
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    _input.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (widget.startSessionOnOpen && mounted) {
      await _ensureSession();
    }
    if (mounted && !_sessionBlocked) {
      await _loadWelcome();
    }
  }

  Future<void> _loadWelcome() async {
    try {
      final welcome = widget.welcome ??
          await _client.prefetchWelcome(locale: _strings.locale);
      if (!mounted) return;
      setState(() {
        _welcome = welcome.trim().isEmpty ? null : welcome;
        _errorText = null;
      });
    } on HermesLiveChatException catch (error) {
      _handleError(error);
    } catch (error) {
      _handleError(
        HermesLiveChatException(
          HermesLiveChatError.unknown,
          message: error.toString(),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _loadingWelcome = false;
        });
      }
    }
  }

  Future<void> _ensureSession() async {
    if (_hasSession || _starting) return;
    setState(() {
      _starting = true;
      _errorText = null;
    });
    try {
      await _client.startSession(_identity);
      if (!mounted) return;
      _hasSession = true;
      _sessionBlocked = false;
      _displayedConversationId = _client.currentConversationId;
      // Closed conversations are not loaded eagerly: record their ids so the
      // toggle bar knows there is earlier history to pull in on demand.
      try {
        final conversations = await _client.conversations();
        if (!mounted) return;
        _historyConversationIds = _closedConversationIds(
          conversations,
          _client.currentConversationId,
        );
        for (final conversation in conversations) {
          _receiveSatisfaction(conversation);
        }
        final activeId = _client.currentConversationId;
        if (activeId != null) {
          _displayActiveThread(activeId);
        } else if (!_conversationClosed) {
          _displayedConversationId = null;
          _restoredInviteId = _historyConversationIds.firstOrNull;
        }
        _maybeAutoOpenSatisfaction();
      } catch (_) {
        // History discovery is best-effort; the active thread and sending still
        // work without it.
      }
      final conversationId = _client.currentConversationId;
      if (conversationId != null && conversationId.isNotEmpty) {
        final history = await _client.conversationMessages(conversationId: conversationId);
        if (!mounted) return;
        _mergeMessages(history);
      }
    } on HermesLiveChatException catch (error) {
      _handleError(error);
    } catch (error) {
      _handleError(
        HermesLiveChatException(
          HermesLiveChatError.unknown,
          message: error.toString(),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _starting = false;
        });
      }
    }
  }

  Future<void> _sendText() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending || _uploadingImage || _sessionBlocked) {
      return;
    }

    _input.clear();
    setState(() {
      _sending = true;
      _errorText = null;
    });

    try {
      await _ensureSession();
      if (!mounted || !_hasSession) {
        if (mounted) _input.text = text;
        return;
      }
      final messages = await _client.sendTextMessages(text);
      if (!mounted) return;
      _rememberSentThread();
      _mergeMessages(messages);
    } on HermesLiveChatException catch (error) {
      if (mounted) _input.text = text;
      _handleError(error);
    } catch (error) {
      if (mounted) _input.text = text;
      _handleError(
        HermesLiveChatException(
          HermesLiveChatError.unknown,
          message: error.toString(),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Future<void> _pickAndSendImage() async {
    if (_uploadingImage || _sending || _sessionBlocked) return;
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
        _handleError(
          HermesLiveChatException(
            HermesLiveChatError.attachmentTooLarge,
            message: _strings.imageTooLarge,
          ),
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _uploadingImage = true;
        _errorText = null;
      });
      await _ensureSession();
      if (!mounted || !_hasSession) return;
      final mimeType = _mimeTypeForImage(image.name);
      final messages = await _client.sendImageMessages(
        bytes: bytes,
        mimeType: mimeType,
        filename: image.name.isEmpty ? null : image.name,
      );
      if (!mounted) return;
      _rememberSentThread();
      _mergeMessages(messages);
    } on HermesLiveChatException catch (error) {
      _handleError(error);
    } catch (error) {
      _handleError(
        HermesLiveChatException(
          HermesLiveChatError.unknown,
          message: error.toString(),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _uploadingImage = false;
        });
      }
    }
  }

  void _handleEvent(HermesLiveChatEvent event) {
    if (!mounted) return;
    switch (event) {
      case ConnectionStateChanged(:final state):
        setState(() {
          _connectionState = state;
        });
      case MessageReceived(:final message, :final conversation):
        _observeConversation(conversation);
        _mergeMessages([message]);
      case ConversationUpdated(:final conversation):
        _observeConversation(conversation);
      case MessageRead():
        break;
      case HermesError(:final error):
        _handleError(error);
    }
  }

  void _rememberSentThread() {
    final id = _client.currentConversationId;
    if (id != null) _displayActiveThread(id);
  }

  void _displayActiveThread(String id) {
    if (id != _displayedConversationId) _dismissSheet();
    _restoredInviteId = null;
    _displayedConversationId = id;
    _conversationClosed = false;
    _hasSession = true;
  }

  void _observeConversation(Conversation conversation) {
    final id = conversation.uuid;
    final activeId = _client.currentConversationId;
    setState(() {
      _receiveSatisfaction(conversation);
      if (conversation.status == 'closed') {
        if (id == (activeId ?? _displayedConversationId)) {
          _displayedConversationId = id;
          _conversationClosed = true;
          _hasSession = false;
        }
      } else if (activeId == null || activeId == id) {
        _displayActiveThread(id);
      }
    });
    _maybeAutoOpenSatisfaction();
  }

  void _receiveSatisfaction(Conversation conversation) {
    final sat = conversation.satisfaction;
    if (sat == null) return;
    final id = conversation.uuid;
    final previous = _satisfactions[id]?.status;
    // A delayed list response or invite must not undo a newer action echo.
    if ((sat.status == 'pending' || sat.status == 'skipped') && previous != null &&
        previous != 'pending' && previous != sat.status) {
      return;
    }
    _satisfactions[id] = sat;
    if (_satisfactionRoute?.settings.name == id && sat.status != 'pending' &&
        (sat.status != 'skipped' || previous == 'pending')) {
      _dismissSheet();
    }
  }

  void _mergeMessages(Iterable<Message> items, {bool scrollToBottom = true}) {
    var changed = false;
    for (final message in items) {
      final hasIdentity =
          message.uuid.isNotEmpty || message.clientMsgId.isNotEmpty;
      if (!hasIdentity || _hasMessageIdentity(message)) continue;
      _rememberMessageKeys(message);
      _messages.add(message);
      changed = true;
    }
    if (changed) {
      _messages.sort(_compareMessages);
      setState(() {});
      if (scrollToBottom) _scrollToBottom();
    }
    _markVisibleMessagesRead();
  }

  bool _hasMessageIdentity(Message message) {
    return (message.uuid.isNotEmpty && _messageKeys.contains(message.uuid)) ||
        (message.clientMsgId.isNotEmpty &&
            _messageKeys.contains(message.clientMsgId));
  }

  void _rememberMessageKeys(Message message) {
    if (message.uuid.isNotEmpty) _messageKeys.add(message.uuid);
    if (message.clientMsgId.isNotEmpty) _messageKeys.add(message.clientMsgId);
  }

  // _closedConversationIds lists the most recent closed conversations whose
  // messages can be pulled in as history, newest first and capped to keep the
  // on-demand fetch bounded. The active conversation (if any) is excluded — it
  // is the live thread, not history.
  List<String> _closedConversationIds(
    List<Conversation> conversations,
    String? activeId,
  ) {
    final ids = <String>[];
    for (final item in conversations) {
      if (ids.length >= 3) break;
      if (item.uuid.isEmpty || item.uuid == activeId) continue;
      if (item.status != 'closed') continue;
      if (!ids.contains(item.uuid)) ids.add(item.uuid);
    }
    return ids;
  }

  // _onScroll pulls in collapsed history when the visitor reaches the very top,
  // mirroring the toggle bar tap. Guarded inside _loadHistory so it fires once.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels <= _scroll.position.minScrollExtent) {
      unawaited(_loadHistory());
    }
  }

  // _loadHistory pulls in one closed conversation at a time, newest first, and
  // reveals it while keeping the visitor anchored. If more history is available
  // the toggle remains so the visitor can keep paging upward.
  Future<void> _loadHistory() async {
    if (_historyLoading || _historyConversationIds.isEmpty) {
      return;
    }
    setState(() => _historyLoading = true);
    final beforeMax =
        _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    final beforePixels = _scroll.hasClients ? _scroll.position.pixels : 0.0;
    try {
      final conversationId = _historyConversationIds.first;
      final loaded = await _client.conversationMessages(
        conversationId: conversationId,
      );
      if (!mounted) return;
      _historyConversationIds = _historyConversationIds.skip(1).toList();
      _mergeMessages(loaded, scrollToBottom: false);
      _anchorAfterPrepend(beforeMax, beforePixels);
    } on HermesLiveChatException catch (error) {
      _handleError(error);
    } catch (error) {
      _handleError(
        HermesLiveChatException(
          HermesLiveChatError.unknown,
          message: error.toString(),
        ),
      );
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  // _anchorAfterPrepend keeps the reading position fixed once the prepended
  // history has laid out: the scrollable grew by (afterMax - beforeMax) above
  // the viewport, so we push the offset down by the same amount.
  void _anchorAfterPrepend(double beforeMax, double beforePixels) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final afterMax = _scroll.position.maxScrollExtent;
      final delta = afterMax - beforeMax;
      if (delta <= 0) return;
      _scroll.jumpTo(
        (beforePixels + delta).clamp(
          _scroll.position.minScrollExtent,
          afterMax,
        ),
      );
    });
  }

  void _markVisibleMessagesRead() {
    for (final message in _messages) {
      if (MessageSenderType.fromRaw(message.senderType).isMine) continue;
      if (message.readAt != null) continue;
      if (message.uuid.isEmpty || message.conversationId.isEmpty) continue;
      if (!_readMarkedMessageIds.add(message.uuid)) continue;

      unawaited(
        _client
            .markRead(
          conversationId: message.conversationId,
          messageId: message.uuid,
        )
            .catchError((_) {
          _readMarkedMessageIds.remove(message.uuid);
        }),
      );
    }
  }

  void _handleError(HermesLiveChatException error, {String? fallback}) {
    if (!mounted) return;
    final blocking = _isBlockingIdentityError(error);
    if (blocking && _sessionBlocked) return;
    widget.onError?.call(error);
    setState(() {
      _errorText = _strings.failure(error.error, fallback: fallback);
      if (blocking) {
        _sessionBlocked = true;
        _loadingWelcome = false;
        _hasSession = false;
        _welcome = null;
      }
    });
  }

  bool _isBlockingIdentityError(HermesLiveChatException error) {
    return error.error == HermesLiveChatError.appInitTokenInvalid ||
        error.error == HermesLiveChatError.appInitTokenExpired;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // 注入固定 Theme：让本页所有 `Theme.of(context).colorScheme` 取色都落到 widget 风格，
    // 不受宿主 App 主题影响。Builder 确保下方 colorScheme 读取到的是注入后的新 Theme。
    return Theme(
      data: hermesChatTheme(),
      child: Builder(
        builder: (context) {
          final colorScheme = Theme.of(context).colorScheme;
          final route = ModalRoute.of(context);
          final dialog = route is PageRoute && route.fullscreenDialog;
          return Scaffold(
            appBar: AppBar(
              leading: route?.impliesAppBarDismissal == true
                  ? IconButton(
                      tooltip: dialog ? _strings.close : _strings.back,
                      icon: dialog ? const Icon(Icons.close) : const BackButtonIcon(),
                      onPressed: () => Navigator.maybePop(context),
                    )
                  : null,
              title: Text(widget._title ?? _strings.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(28),
                child: _ConnectionBar(state: _connectionState, strings: _strings),
              ),
            ),
            body: SafeArea(
              child: Column(
                children: [
                  if (_errorText != null)
                    _ErrorBanner(
                      strings: _strings,
                      message: _errorText!,
                      onClose: () {
                        if (_sessionBlocked) return;
                        setState(() {
                          _errorText = null;
                        });
                      },
                    ),
                  Expanded(
                    child: _buildMessageList(colorScheme),
                  ),
                  _Composer(
                    strings: _strings,
                    controller: _input,
                    enabled: !_conversationClosed && !_sessionBlocked,
                    busy: _starting || _sending || _uploadingImage,
                    uploadingImage: _uploadingImage,
                    onSend: _sendText,
                    onAttachImage: _pickAndSendImage,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMessageList(ColorScheme colorScheme) {
    if (_sessionBlocked && _messages.isEmpty) return const SizedBox.shrink();
    if (_loadingWelcome && _messages.isEmpty) {
      return Center(child: _TypingLoader(label: _strings.loading));
    }

    // Show the prefetched welcome whenever there is no active conversation —
    // first visit, or the previous one is closed. Closed-conversation history
    // may sit above it, but the new chat starts with its own greeting.
    final showWelcome = _welcome != null && !_hasActiveConversation();
    final visible = <Message>[..._messages];
    if (showWelcome) {
      visible.add(_welcomeMessage());
      visible.sort(_compareMessages);
    }

    // On a fresh chat earlier closed-conversation history is not loaded yet.
    // While it is unloaded, a "view earlier messages" bar sits at the top;
    // tapping it (or scrolling to the top) pulls the messages in.
    final showHistoryToggle = _historyConversationIds.isNotEmpty;

    // Keep each card in its own thread, even when later conversations have
    // been appended. A plan without a close phrase uses its last message.
    final anchors = <String, int>{};
    for (var i = 0; i < visible.length; i++) {
      final id = visible[i].conversationId;
      if (!_satisfactions.containsKey(id)) continue;
      final previous = anchors[id];
      if (previous == null || visible[previous].contentType != 'close') anchors[id] = i;
    }
    final displayedId = _displayedConversationId ?? _restoredInviteId;
    final trailingCard = displayedId != null && !anchors.containsKey(displayedId)
        ? _satisfactionCard(displayedId)
        : null;
    if (visible.isEmpty && !showHistoryToggle && trailingCard == null) {
      return Center(
        child: Text(
          _strings.startTyping,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }

    final headerCount = showHistoryToggle ? 1 : 0;
    return RefreshIndicator(
      semanticsLabel: _strings.loadingHistory,
      onRefresh: _loadHistory,
      notificationPredicate: (_) => showHistoryToggle && !_historyLoading,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        itemCount: visible.length + headerCount + (trailingCard == null ? 0 : 1),
        itemBuilder: (context, index) {
          if (showHistoryToggle && index == 0) {
            return _HistoryToggle(
              strings: _strings,
              loading: _historyLoading,
              onTap: _historyLoading ? null : () => unawaited(_loadHistory()),
            );
          }
          final messageIndex = index - headerCount;
          if (messageIndex == visible.length) return trailingCard!;
          final message = visible[messageIndex];
          final bubble = _MessageBubble.fromMessage(message, _strings);
          if (anchors[message.conversationId] != messageIndex) return bubble;
          final card = _satisfactionCard(message.conversationId);
          return card == null ? bubble : Column(children: [bubble, card]);
        },
      ),
    );
  }

  bool _hasActiveConversation() {
    final id = _client.currentConversationId;
    return id != null && id.isNotEmpty;
  }


  bool _satisfactionExpired(ConversationSatisfaction value) =>
      (value.status == 'pending' || value.status == 'skipped') &&
      value.expiresAt != null &&
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >= value.expiresAt!;

  // 客户端过期投影与后端读接口一致，避免展示仍可提交的评价入口。
  ConversationSatisfaction? _visibleSatisfaction(String id) {
    final value = _satisfactions[id];
    if (value == null || value.status == 'not_invited') return null;
    if (_satisfactionExpired(value)) {
      return ConversationSatisfaction(
        status: 'expired',
        invitedAt: value.invitedAt,
        expiresAt: value.expiresAt,
        evaluatedAt: value.evaluatedAt,
        formConfig: value.formConfig,
      );
    }
    return value;
  }

  Widget? _satisfactionCard(String id) {
    final sat = _visibleSatisfaction(id);
    return sat == null ? null : _SatisfactionCard(
      strings: _strings,
      satisfaction: sat,
      onTap: () => _openSatisfaction(id),
    );
  }

  // Remove only the route we own. In particular, a late A response must
  // never pop a newly opened B sheet or the chat page itself.
  void _dismissSheet() {
    final route = _satisfactionRoute;
    _satisfactionRoute = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  Future<void> _openSatisfaction(String id) async {
    final sat = _satisfactions[id];
    if (sat == null || _satisfactionRoute != null) return;
    if (sat.status != 'pending' && sat.status != 'skipped') return;
    if (_satisfactionExpired(sat)) {
      setState(() {});
      return;
    }
    final navigator = Navigator.of(context);
    final route = ModalBottomSheetRoute<ConversationSatisfaction>(
      settings: RouteSettings(name: id),
      capturedThemes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierLabel: _strings.notNow,
      modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor ?? Colors.black54,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      elevation: 0,
      // The navigator is above the chat page's local Theme.
      builder: (_) => Theme(
        data: hermesChatTheme(),
        child: _SatisfactionSheet(
          strings: _strings,
          client: _client,
          conversationId: id,
          satisfaction: sat,
        ),
      ),
    );
    _satisfactionRoute = route;
    final result = await navigator.push(route);
    if (!mounted || _satisfactionRoute != route) return;
    _satisfactionRoute = null;
    if (result != null) {
      setState(() => _satisfactions[id] = result);
    } else if (_visibleSatisfaction(id)?.status == 'pending') {
      // User dismissed via the scrim, back or a drag (not a thread switch).
      try {
        await _client.skipSatisfaction(conversationId: id);
      } on Exception catch (error) {
        if (mounted && id == _inviteThreadId) {
          _handleError(_satisfactionError(error), fallback: _strings.skipFailed);
        }
      }
    }
    if (mounted) _maybeAutoOpenSatisfaction();
  }

  String? get _inviteThreadId => _client.currentConversationId ?? _displayedConversationId ?? _restoredInviteId;

  // 仅 pending 且未过期时自动弹出；每个会话每个页面周期只自动弹一次。
  void _maybeAutoOpenSatisfaction() {
    final id = _inviteThreadId;
    if (id == null || _satisfactionRoute != null || _satisfactionAutoShown.contains(id) ||
        _visibleSatisfaction(id)?.status != 'pending') {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _inviteThreadId != id || _satisfactionRoute != null ||
          _visibleSatisfaction(id)?.status != 'pending' || !_satisfactionAutoShown.add(id)) {
        return;
      }
      _openSatisfaction(id);
    });
  }

  // _welcomeMessage builds the synthetic greeting bubble. Its createdAt is
  // anchored one second before the forming chat's earliest message so it lands
  // after any closed-conversation history and above the visitor's first message;
  // it falls back to "now" when shown on its own. Re-stamping "now" each render
  // would let the greeting drift below an already-sent message.
  Message _welcomeMessage() {
    return Message(
      uuid: 'welcome',
      conversationId: '',
      clientMsgId: 'welcome',
      senderType: 'system',
      senderId: 'system',
      contentType: MessageContentType.welcome.raw,
      content: {'text': _welcome},
      createdAt: _welcomeCreatedAt(),
    );
  }

  int _welcomeCreatedAt() {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final historyIds = _historyConversationIds.toSet();
    var earliest = -1;
    for (final message in _messages) {
      // Closed-conversation history is older and stays above the welcome.
      if (historyIds.contains(message.conversationId)) continue;
      if (earliest < 0 || message.createdAt < earliest) {
        earliest = message.createdAt;
      }
    }
    if (earliest < 0) return now;
    final anchored = earliest - 1;
    return anchored < now ? anchored : now;
  }
}

// Request timeouts and transport exceptions can arrive without an SDK code.
HermesLiveChatException _satisfactionError(Exception error) =>
    error is HermesLiveChatException
        ? error
        : HermesLiveChatException(HermesLiveChatError.unknown, message: error.toString());

// Treat blank wire fields as absent without trimming configured content.
String _configured(Object? value, String fallback) =>
    value is String && value.trim().isNotEmpty ? value : fallback;

String _solvedLabel(Map<String, Object?>? item, bool solved, ChatStrings strings) =>
    solved
        ? _configured(item?['solved_label'], strings.solved)
        : _configured(item?['unsolved_label'], strings.unsolved);

String _ratingLabel(Map<String, Object?>? item, int rating, String fallback) {
  final labels = item?['labels'];
  if (labels is! Map) return fallback;
  return _configured(labels['$rating'] ?? labels[rating], fallback);
}

class _SatisfactionCard extends StatelessWidget {
  const _SatisfactionCard({required this.strings, required this.satisfaction, required this.onTap});
  final ChatStrings strings;
  final ConversationSatisfaction satisfaction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = satisfaction.status == 'pending' || satisfaction.status == 'skipped';
    final config = satisfaction.formConfig;
    final title = switch (satisfaction.status) {
      'evaluated' => _configured(config?.thankYouText, strings.thanks),
      'expired' => strings.expired,
      // 流内卡片标题固定为“评价本次服务”，不复用弹窗标题。
      _ => strings.rate,
    };
    final details = <String>[];
    if (satisfaction.solved != null) {
      details.add(_solvedLabel(config?.solvedItem, satisfaction.solved!, strings));
    }
    final rating = satisfaction.rating;
    if (rating != null) {
      details.add('★' * rating.clamp(0, 5));
      final label = _configured(satisfaction.ratingLabel, _ratingLabel(config?.ratingItem, rating, ''));
      if (label.isNotEmpty) details.add(label);
    }
    final remark = satisfaction.remark;
    if (remark != null && remark.trim().isNotEmpty) details.add('“$remark”');
    return Card(
      child: ListTile(
        title: Text(title),
        subtitle: satisfaction.status == 'evaluated' && details.isNotEmpty ? Text(details.join(' · ')) : null,
        trailing: active ? const Icon(Icons.chevron_right) : null,
        onTap: active ? onTap : null,
      ),
    );
  }
}

class _SatisfactionSheet extends StatefulWidget {
  const _SatisfactionSheet({
    required this.strings,
    required this.client,
    required this.conversationId,
    required this.satisfaction,
  });

  final ChatStrings strings;
  final HermesLiveChat client;
  final String conversationId;
  final ConversationSatisfaction satisfaction;

  @override
  State<_SatisfactionSheet> createState() => _SatisfactionSheetState();
}

class _SatisfactionSheetState extends State<_SatisfactionSheet> {
  ChatStrings get strings => widget.strings;
  bool? solved;
  int? rating;
  final remark = TextEditingController();
  bool submitting = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final ratingItem = widget.satisfaction.formConfig?.ratingItem;
    if (ratingItem?['enabled'] == true && ratingItem?['default_select'] == 'five_stars') {
      rating = 5;
    }
  }

  @override
  void dispose() {
    remark.dispose();
    super.dispose();
  }

  bool get _ratingRequiresRemark {
    final config = widget.satisfaction.formConfig;
    final item = config?.remarkItem;
    if (rating == null || config?.ratingItem?['enabled'] != true ||
        item?['enabled'] != true || item?['required'] == true ||
        item?['require_on_low_rating'] != true) {
      return false;
    }
    final levels = item?['required_rating_levels'] as List?;
    return levels?.any(
      (value) => (value is num ? value.toInt() : int.tryParse('$value')) == rating,
    ) ?? false;
  }

  Future<void> _submit() async {
    final config = widget.satisfaction.formConfig;
    final solvedItem = config?.solvedItem;
    final ratingItem = config?.ratingItem;
    final remarkItem = config?.remarkItem;
    if (solvedItem?['enabled'] == true && solvedItem?['required'] == true && solved == null) {
      setState(() => error = strings.solvedRequired);
      return;
    }
    if (ratingItem?['enabled'] == true && ratingItem?['required'] == true && rating == null) {
      setState(() => error = strings.ratingRequired);
      return;
    }
    final text = remark.text.trim();
    if (remarkItem?['enabled'] == true && remarkItem?['required'] == true && text.isEmpty) {
      setState(() => error = strings.remarkRequired);
      return;
    }
    if (text.isEmpty && _ratingRequiresRemark) {
      setState(() => error = strings.ratingRemarkRequired);
      return;
    }
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      final result = await widget.client.submitSatisfaction(
        conversationId: widget.conversationId,
        solved: solved,
        rating: rating,
        remark: text.isEmpty ? null : text,
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pop(context, result);
    } on Exception catch (exception) {
      if (!mounted) return;
      setState(() {
        submitting = false;
        error = strings.failure(_satisfactionError(exception).error, fallback: strings.submitFailed);
      });
    }
  }

  Future<void> _skip() async {
    if (widget.satisfaction.status == 'skipped') {
      Navigator.pop(context, widget.satisfaction);
      return;
    }
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      final result = await widget.client.skipSatisfaction(conversationId: widget.conversationId);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pop(context, result);
    } on Exception catch (exception) {
      if (!mounted) return;
      setState(() {
        submitting = false;
        error = strings.failure(_satisfactionError(exception).error, fallback: strings.skipFailed);
      });
    }
  }

  Widget _solvedOption(bool value, String label) {
    final colors = Theme.of(context).colorScheme;
    final selected = solved == value;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: submitting ? null : () => setState(() => solved = selected ? null : value),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(92, 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          shape: const StadiumBorder(),
          side: BorderSide(color: selected ? colors.primary : HermesChatPalette.botBubbleBorder),
          foregroundColor: selected ? colors.primary : colors.onSurface,
          backgroundColor: selected ? colors.primary.withValues(alpha: 0.08) : colors.surface,
          textStyle: Theme.of(context).textTheme.labelLarge,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(value ? Icons.thumb_up_outlined : Icons.thumb_down_outlined, size: 16),
            const SizedBox(width: 8),
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    );
  }

  Widget _stars(Map<String, Object?> item) {
    final colors = Theme.of(context).colorScheme;
    final selected = rating;
    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 190),
          child: Row(
            children: [
              for (var star = 1; star <= 5; star++)
                Expanded(
                  child: IconButton(
                    tooltip: strings.stars(star),
                    isSelected: rating == star,
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.star_rounded),
                    iconSize: 26,
                    color: star <= (rating ?? 0)
                        ? colors.tertiary
                        : colors.onSurfaceVariant.withValues(alpha: 0.35),
                    onPressed: submitting ? null : () => setState(() => rating = rating == star ? null : star),
                  ),
                ),
            ],
          ),
        ),
        Text(
          selected == null
              ? strings.tapToRate
              : _ratingLabel(item, selected, strings.stars(selected)),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _remarkField(Map<String, Object?> item) {
    final theme = Theme.of(context);
    final placeholder = _configured(item['placeholder'], strings.remark);
    final required = item['required'] == true || _ratingRequiresRemark;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: HermesChatPalette.botBubbleBorder),
    );
    return TextField(
      controller: remark,
      enabled: !submitting,
      maxLength: 500,
      maxLines: 3,
      style: theme.textTheme.bodyMedium,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        hintText: required ? '$placeholder${strings.requiredSuffix}' : placeholder,
        hintMaxLines: 8,
        hintStyle: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: BorderSide(color: theme.colorScheme.primary)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final config = widget.satisfaction.formConfig;
    final solvedItem = config?.solvedItem;
    final ratingItem = config?.ratingItem;
    final remarkItem = config?.remarkItem;
    final showSolved = solvedItem?['enabled'] == true;
    final showRating = ratingItem?['enabled'] == true;
    final showRemark = remarkItem?['enabled'] == true;
    final form = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSolved) ...[
          Text.rich(
            TextSpan(
              children: [
                if (solvedItem?['required'] == true)
                  TextSpan(text: '* ', style: TextStyle(color: colors.error)),
                TextSpan(text: _configured(solvedItem?['prompt'], strings.solvedPrompt)),
              ],
            ),
            style: theme.textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              _solvedOption(true, _solvedLabel(solvedItem, true, strings)),
              _solvedOption(false, _solvedLabel(solvedItem, false, strings)),
            ],
          ),
        ],
        if (showSolved && showRating)
          const Divider(height: 16, color: HermesChatPalette.botBubbleBorder),
        if (showRating) _stars(ratingItem!),
        if (showRemark) ...[
          if (showSolved || showRating) const SizedBox(height: 14),
          _remarkField(remarkItem!),
        ],
        if (showSolved || showRating || showRemark) const SizedBox(height: 10),
        if (error != null) ...[
          Text(error!, style: theme.textTheme.bodyMedium?.copyWith(color: colors.error)),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: submitting ? null : _submit,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 40),
            shape: const StadiumBorder(),
          ),
          child: Text(
            submitting ? strings.submitting : _configured(config?.submitButtonText, strings.submit),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
    return PopScope(
      canPop: !submitting,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          minimum: const EdgeInsets.all(10),
          child: Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 16, right: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _configured(config?.modalTitle, strings.rate),
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        IconButton(
                          tooltip: strings.notNow,
                          icon: const Icon(Icons.close, size: 20),
                          color: colors.onSurfaceVariant,
                          onPressed: submitting ? null : _skip,
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: HermesChatPalette.botBubbleBorder),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: form,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryToggle extends StatelessWidget {
  const _HistoryToggle({required this.strings, required this.loading, this.onTap});

  final ChatStrings strings;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = loading ? strings.loadingHistory : strings.history;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: TextButton(
          onPressed: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading) ...[
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(label, style: TextStyle(color: colorScheme.onSurfaceVariant)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionBar extends StatelessWidget {
  const _ConnectionBar({required this.strings, required this.state});
  final ChatStrings strings;
  final ConnectionState state;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final text = strings.connection(state);
    final color = switch (state) {
      ConnectionState.connected => colorScheme.primary,
      ConnectionState.connecting => colorScheme.tertiary,
      ConnectionState.disconnected => colorScheme.error,
      ConnectionState.idle => colorScheme.onSurfaceVariant,
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.strings, required this.message, required this.onClose});

  final ChatStrings strings;
  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: colorScheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colorScheme.onErrorContainer),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: strings.close,
              icon: Icon(Icons.close, color: colorScheme.onErrorContainer),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.strings,
    required this.text,
    required this.mine,
    required this.senderType,
    required this.createdAt,
    this.imageUrl,
  });

  factory _MessageBubble.fromMessage(Message message, ChatStrings strings) {
    final content = message.content;
    final imageUrl =
        MessageContentType.fromRaw(message.contentType) == MessageContentType.image
            ? content['url']?.toString()
            : null;
    return _MessageBubble(
      strings: strings,
      text: _textForMessage(message, strings),
      imageUrl: imageUrl,
      mine: MessageSenderType.fromRaw(message.senderType).isMine,
      senderType: message.senderType,
      createdAt: message.createdAt,
    );
  }

  final ChatStrings strings;
  final String text;
  final bool mine;
  final String senderType;
  final int createdAt;
  final String? imageUrl;

  static const _imageMaxWidth = 220.0;
  static const _imageMaxHeight = 320.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // 访客气泡 = 主色实底；bot 气泡 = 白底 + 描边（与 widget 卡片化风格一致）。
    final background = mine ? colorScheme.primary : HermesChatPalette.surface;
    final foreground = mine ? colorScheme.onPrimary : colorScheme.onSurface;
    final alignment = mine ? Alignment.centerRight : Alignment.centerLeft;
    final columnAlignment =
        mine ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    // 圆角 16，贴近发送方的一角收成小尾角。
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(HermesChatPalette.bubbleRadius),
      topRight: const Radius.circular(HermesChatPalette.bubbleRadius),
      bottomLeft: Radius.circular(
        mine ? HermesChatPalette.bubbleRadius : HermesChatPalette.bubbleTailRadius,
      ),
      bottomRight: Radius.circular(
        mine ? HermesChatPalette.bubbleTailRadius : HermesChatPalette.bubbleRadius,
      ),
    );

    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            crossAxisAlignment: columnAlignment,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: radius,
                  // bot 气泡描边；访客气泡为实底无描边。
                  border: mine
                      ? null
                      : Border.all(color: HermesChatPalette.botBubbleBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (imageUrl != null)
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: _imageMaxWidth,
                            maxHeight: _imageMaxHeight,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: ColoredBox(
                              color: colorScheme.surfaceContainerHighest,
                              child: Image.network(
                                imageUrl!,
                                semanticLabel: strings.image,
                                width: _imageMaxWidth,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text(
                                    strings.imageFailed,
                                    style: TextStyle(color: foreground),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (text.isNotEmpty)
                        // 本人消息纯文本展示；对方消息走 flutter_markdown_plus 渲染，
                        // 链接 / 内联图片 / 列表 / 粗斜体均与 widget 对齐。
                        mine
                            ? Text(
                                text,
                                style: DefaultTextStyle.of(context)
                                    .style
                                    .copyWith(color: foreground),
                              )
                            : MarkdownBody(
                                data: text,
                                selectable: false,
                                styleSheet:
                                    _markdownStyleSheet(context, foreground),
                                onTapLink: (_, href, __) =>
                                    unawaited(_openMarkdownLink(href)),
                                imageBuilder: (uri, _, alt) =>
                                    _buildMarkdownImage(uri, alt, strings),
                              ),
                    ],
                  ),
                ),
              ),
              if (createdAt > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 3, 4, 0),
                  child: Text(
                    _formatMessageTime(createdAt),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 构造 bot 气泡的 Markdown 样式表，对齐 widget `.md-body`。
///
/// [foreground] 正文主色（bot 气泡为 `#111827`）；链接、行内 code、列表 bullet 的
/// 视觉均与 widget 同源。
MarkdownStyleSheet _markdownStyleSheet(BuildContext context, Color foreground) {
  final base = MarkdownStyleSheet.fromTheme(Theme.of(context));
  return base.copyWith(
    p: TextStyle(color: foreground, fontSize: 15, height: 1.4),
    a: const TextStyle(
      color: HermesChatPalette.primary,
      decoration: TextDecoration.underline,
    ),
    code: TextStyle(
      color: foreground,
      fontSize: 13,
      fontFamily: 'monospace',
      backgroundColor: HermesChatPalette.surfaceMuted,
    ),
    listBullet: TextStyle(color: foreground, fontSize: 15),
    blockSpacing: 6,
    listIndent: 18,
  );
}

/// 点击 markdown 链接时用外部浏览器打开；空链接 / 解析失败 / 启动失败均静默不打断聊天。
Future<void> _openMarkdownLink(String? href) async {
  if (href == null || href.isEmpty) return;
  final uri = Uri.tryParse(href);
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication)
      .catchError((_) => false);
}

/// 渲染 markdown 正文里的内联图片 `![](url)`：限制最大尺寸、弱面色占位、失败兜底文案。
Widget _buildMarkdownImage(Uri uri, String? alt, ChatStrings strings) {
  return ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 240, maxHeight: 320),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: ColoredBox(
        color: HermesChatPalette.surfaceMuted,
        child: Image.network(
          uri.toString(),
          semanticLabel: _configured(alt, strings.image),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              strings.imageFailed,
              style: const TextStyle(color: HermesChatPalette.textMuted),
            ),
          ),
        ),
      ),
    ),
  );
}

String _formatMessageTime(int seconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  return '${_twoDigits(date.month)}-${_twoDigits(date.day)} '
      '${_twoDigits(date.hour)}:${_twoDigits(date.minute)}';
}

String _twoDigits(int value) {
  return value.toString().padLeft(2, '0');
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.strings,
    required this.controller,
    required this.enabled,
    required this.busy,
    required this.uploadingImage,
    required this.onSend,
    required this.onAttachImage,
  });

  final ChatStrings strings;
  final TextEditingController controller;
  final bool enabled;
  final bool busy;
  final bool uploadingImage;
  final VoidCallback onSend;
  final VoidCallback onAttachImage;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: strings.sendImage,
              icon: const Icon(Icons.image_outlined),
              onPressed: enabled && !busy ? onAttachImage : null,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: TextField(
                controller: controller,
                enabled: enabled && !busy,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: enabled ? strings.typeMessage : strings.closed,
                  hintMaxLines: 2,
                  filled: true,
                  fillColor: colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.45),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: busy ? (uploadingImage ? strings.uploading : strings.sending) : strings.send,
              icon: busy
                  ? _ButtonTypingDots(
                      color: colorScheme.onPrimary,
                      icon: uploadingImage ? Icons.image_outlined : null,
                    )
                  : const Icon(Icons.send),
              onPressed: enabled && !busy ? onSend : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _TypingLoader extends StatelessWidget {
  const _TypingLoader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: colorScheme.shadow.withValues(alpha: 0.08),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  child: const Icon(Icons.support_agent, size: 18),
                ),
                const SizedBox(width: 10),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(18),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(6),
                      bottomRight: Radius.circular(18),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    child: _TypingDots(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _ButtonTypingDots extends StatelessWidget {
  const _ButtonTypingDots({required this.color, this.icon});

  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 18,
      child: Center(
        child: icon == null
            ? _TypingDots(
                color: color,
                dotSize: 5,
                spacing: 3,
              )
            : Icon(
                icon,
                size: 18,
                color: color,
              ),
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots({
    required this.color,
    this.dotSize = 6,
    this.spacing = 4,
  });

  final Color color;
  final double dotSize;
  final double spacing;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1050),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (index) {
            final wave =
                (math.sin((_controller.value + index * 0.16) * math.pi * 2) +
                        1) /
                    2;
            final scale = 0.72 + wave * 0.36;
            final opacity = 0.35 + wave * 0.65;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.spacing / 2),
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(
                  scale: scale,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(dimension: widget.dotSize),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

/// 取消息要展示的文案。IO 薄层：从 content 取出原始字段，规则委托给纯函数 [MessageDisplayRules.displayText]。
String _textForMessage(Message message, ChatStrings strings) {
  return MessageDisplayRules.displayText(
    rawContentType: message.contentType,
    text: message.content['text']?.toString() ??
        (message.contentType == MessageContentType.file.raw ? strings.file : null),
    caption: message.content['caption']?.toString(),
  );
}

int _compareMessages(Message a, Message b) {
  final byTime = a.createdAt.compareTo(b.createdAt);
  if (byTime != 0) return byTime;
  final byRank =
      MessageDisplayRules.sortRank(a.contentType).compareTo(
    MessageDisplayRules.sortRank(b.contentType),
  );
  if (byRank != 0) return byRank;
  return a.uuid.compareTo(b.uuid);
}

String _mimeTypeForImage(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}
