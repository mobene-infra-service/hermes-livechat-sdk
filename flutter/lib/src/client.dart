import 'dart:async';

import 'config.dart';
import 'errors.dart';
import 'internal/session.dart';
import 'models.dart';
import 'public_types.dart';

/// Singleton facade for visitor-side LiveChat operations.
///
/// Usage:
/// ```dart
/// HermesLiveChat.instance.configure(HermesLiveChatConfig(...));
/// final welcome = await HermesLiveChat.instance.prefetchWelcome();
/// final session = await HermesLiveChat.instance.startSession(VisitorIdentity(...));
/// await HermesLiveChat.instance.sendText('hello');
/// HermesLiveChat.instance.events.listen(handle);
/// ```
class HermesLiveChat {
  HermesLiveChat._();

  static final HermesLiveChat instance = HermesLiveChat._();

  Session? _session;

  /// Initialise the SDK. Call once during app startup.
  void configure(HermesLiveChatConfig config) {
    _session?.destroy();
    _session = Session(config: config)..bindLifecycle();
  }

  Stream<HermesLiveChatEvent> get events => _require().events;

  String? get currentConversationId => _require().currentConversationId;

  Future<String> prefetchWelcome({String? locale}) =>
      _require().prefetchWelcome(locale: locale);

  Future<VisitorSession> startSession(VisitorIdentity identity) =>
      _require().startSession(identity);

  Future<Message> sendText(String text, {String? conversationId}) =>
      _require().sendText(text, conversationId: conversationId);

  Future<List<Message>> sendTextMessages(
    String text, {
    String? conversationId,
  }) =>
      _require().sendTextMessages(text, conversationId: conversationId);

  Future<Message> sendImage({
    required List<int> bytes,
    required String mimeType,
    String? filename,
    String? conversationId,
  }) =>
      _require().sendImage(
        bytes: bytes,
        mimeType: mimeType,
        filename: filename,
        conversationId: conversationId,
      );

  Future<List<Message>> sendImageMessages({
    required List<int> bytes,
    required String mimeType,
    String? filename,
    String? conversationId,
  }) =>
      _require().sendImageMessages(
        bytes: bytes,
        mimeType: mimeType,
        filename: filename,
        conversationId: conversationId,
      );

  Future<void> markRead({
    required String messageId,
    required String conversationId,
  }) =>
      _require().markRead(messageId: messageId, conversationId: conversationId);

  Future<List<Message>> history({
    required String conversationId,
    String? afterId,
    int limit = 80,
  }) =>
      _require().history(
        conversationId: conversationId,
        afterId: afterId,
        limit: limit,
      );

  /// Lists the visitor's recent conversations (active + closed), newest first.
  Future<List<Conversation>> conversations() => _require().conversations();

  /// Fetches a conversation's messages without marking it as the current
  /// conversation. Use this to pull in closed-conversation history on demand;
  /// [history] is for the active thread and moves the conversation pointer.
  Future<List<Message>> conversationMessages({
    required String conversationId,
    String? afterId,
    int limit = 80,
  }) =>
      _require().conversationMessages(
        conversationId: conversationId,
        afterId: afterId,
        limit: limit,
      );

  Future<ConversationSatisfaction> submitSatisfaction({required String conversationId, bool? solved, int? rating, String? remark}) => _require().submitSatisfaction(conversationId: conversationId, solved: solved, rating: rating, remark: remark);

  Future<ConversationSatisfaction> skipSatisfaction({required String conversationId}) => _require().skipSatisfaction(conversationId: conversationId);

  Future<void> disconnect() => _require().disconnect();

  Future<void> destroy() async {
    final session = _session;
    _session = null;
    await session?.destroy();
  }

  Session _require() {
    final session = _session;
    if (session == null) {
      throw const HermesLiveChatException(
        HermesLiveChatError.notConfigured,
        message: 'HermesLiveChat.configure() must be called before use',
      );
    }
    return session;
  }
}
