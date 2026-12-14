import 'dart:async';

import 'package:flutter/material.dart' show MaterialApp, Size, SizedBox, TextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_livechat/hermes_livechat.dart';
import 'package:hermes_livechat/src/internal/api_client.dart';
import 'package:hermes_livechat/src/internal/realtime.dart';
import 'package:hermes_livechat/src/internal/session.dart';
import 'package:hermes_livechat/src/internal/storage.dart';
import 'package:hermes_livechat/src/models.dart'
    show ConversationSatisfaction, SatisfactionFormConfig, SendMessageResult;

/// In-memory [SessionStore] that never touches platform secure storage.
class _MemoryStore extends SessionStore {
  _MemoryStore();

  StoredSession? _stored;

  @override
  Future<StoredSession?> load(String appKey) async => _stored;

  @override
  Future<void> save(StoredSession session) async {
    _stored = session;
  }

  @override
  Future<void> clear(String appKey) async {
    _stored = null;
  }
}

class _FakeTransport implements RealtimeTransport {
  final _state = StreamController<ConnectionState>.broadcast();
  final _publications = StreamController<Publication>.broadcast();

  bool connectCalled = false;
  int connectCalls = 0;
  int disconnectCalls = 0;
  String? lastUrl;
  String? lastToken;

  @override
  Stream<ConnectionState> get stateStream => _state.stream;

  @override
  Stream<Publication> get publicationStream => _publications.stream;

  @override
  Future<void> connect({required String url, required String token}) async {
    connectCalled = true;
    connectCalls += 1;
    lastUrl = url;
    lastToken = token;
    _state.add(ConnectionState.connecting);
    _state.add(ConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls += 1;
    _state.add(ConnectionState.idle);
  }

  @override
  Future<void> setToken(String token) async {
    lastToken = token;
  }

  void emit(Publication pub) => _publications.add(pub);
}

class _FakeApi extends ApiClient {
  _FakeApi(super.config);

  int initCalls = 0;
  String? lastOldVisitorToken;
  String tokenValue = 'visitor_token_value';
  int tokenExp = 1778755200;
  int closedFailures = 0;
  HermesLiveChatException? initError;
  String responseConversationId = 'conv_1';
  String responseRealtimeUrl = 'wss://chat.example.com/connection/websocket';
  List<Conversation> conversations = const [];
  List<Message> listedMessages = const [];
  final sentConversationIds = <String?>[];
  final satisfactionActions = <String>[];
  final readIds = <String>[];

  @override
  Future<void> markRead({required String visitorToken, required String messageId}) async {
    readIds.add(messageId);
  }

  @override
  Future<ConversationSatisfaction> skipSatisfaction({required String visitorToken, required String conversationId}) async {
    satisfactionActions.add('skip:$conversationId');
    return _rating(conversationId, 'skipped');
  }

  @override
  Future<ConversationSatisfaction> submitSatisfaction({required String visitorToken, required String conversationId,
    bool? solved, int? rating, String? remark,}) async {
    satisfactionActions.add('submit:$conversationId');
    return _rating(conversationId, 'evaluated');
  }

  @override
  Future<Map<String, Object?>> init({
    required VisitorIdentity identity,
    String? oldVisitorToken,
  }) async {
    initCalls += 1;
    lastOldVisitorToken = oldVisitorToken;
    final error = initError;
    if (error != null) throw error;
    return {
      'visitor_id': 'v_1',
      'contact_id': 12345,
      'token': tokenValue,
      'token_exp': tokenExp,
      'realtime': {'url': responseRealtimeUrl},
    };
  }

  @override
  Future<SendMessageResult> sendText({
    required String visitorToken,
    String? conversationId,
    required String text,
    required String clientMsgId,
  }) async {
    sentConversationIds.add(conversationId);
    if (closedFailures > 0) {
      closedFailures -= 1;
      throw const HermesLiveChatException(
        HermesLiveChatError.conversationClosed,
        code: 'LC_CONV_CLOSED',
        status: 409,
        message: 'conversation is closed',
      );
    }
    final message = Message(
      uuid: 'msg_${sentConversationIds.length}',
      conversationId: responseConversationId,
      clientMsgId: clientMsgId,
      senderType: 'visitor',
      senderId: 'v_1',
      contentType: 'text',
      content: {'text': text},
      createdAt: 1778668800 + sentConversationIds.length,
    );
    return SendMessageResult(message: message, messages: [message]);
  }

  @override
  Future<List<Conversation>> listConversations({
    required String visitorToken,
    int limit = 20,
  }) async {
    return conversations;
  }

  @override
  Future<List<Message>> listMessages({
    required String visitorToken,
    required String conversationId,
    String? afterId,
    String? cursor,
    int limit = 80,
  }) async {
    return listedMessages.where((item) => item.conversationId == conversationId).toList();
  }
}

ConversationSatisfaction _rating(String id, String status) => ConversationSatisfaction(
  status: status,
  formConfig: SatisfactionFormConfig(modalTitle: 'Review $id', thankYouText: 'Thanks for rating $id',
    ratingItem: const {'enabled': true, 'default_select': 'five_stars'},),
  rating: status == 'evaluated' ? 5 : null,
);

Conversation _thread(String id, {String? ratingStatus}) => Conversation(
  uuid: id, status: ratingStatus == null ? 'assigned' : 'closed', channelType: 'app', channelId: 'app_xxx',
  satisfaction: ratingStatus == null ? null : _rating(id, ratingStatus),
);

// Exercise the real Session for both the local action echo and transport echo;
// only the network/storage boundaries are faked.
class _PageClient extends Fake implements HermesLiveChat {
  _PageClient(this.session);
  final Session session;
  @override
  String? get currentConversationId => session.currentConversationId;
  @override
  Stream<HermesLiveChatEvent> get events => session.events;
  @override
  Future<VisitorSession> startSession(VisitorIdentity identity) => session.startSession(identity);
  @override
  Future<List<Conversation>> conversations() => session.conversations();
  @override
  Future<List<Message>> history({required String conversationId, String? afterId, int limit = 80}) =>
      session.history(conversationId: conversationId, afterId: afterId, limit: limit);
  @override
  Future<List<Message>> conversationMessages({required String conversationId, String? afterId, int limit = 80}) =>
      session.conversationMessages(conversationId: conversationId, afterId: afterId, limit: limit);
  @override
  Future<void> markRead({required String messageId, required String conversationId}) =>
      session.markRead(messageId: messageId, conversationId: conversationId);
  @override
  Future<List<Message>> sendTextMessages(String text, {String? conversationId}) =>
      session.sendTextMessages(text, conversationId: conversationId);
  @override
  Future<ConversationSatisfaction> skipSatisfaction({required String conversationId}) =>
      session.skipSatisfaction(conversationId: conversationId);
  @override
  Future<ConversationSatisfaction> submitSatisfaction({required String conversationId, bool? solved, int? rating, String? remark}) =>
      session.submitSatisfaction(conversationId: conversationId, solved: solved, rating: rating, remark: remark);
}

HermesLiveChatConfig _baseConfig() => HermesLiveChatConfig(
      baseUrl: 'https://chat.example.com',
      appKey: 'app_xxx',
    );

void main() {
  group('Session.startSession', () {
    test('starts with app_key only and connects realtime', () async {
      final config = _baseConfig();
      final api = _FakeApi(config);
      final transport = _FakeTransport();
      final session = Session(
        config: config,
        api: api,
        transport: transport,
        store: _MemoryStore(),
      );

      final result = await session.startSession(
        const VisitorIdentity(customerId: 'cust_1'),
      );

      expect(api.lastOldVisitorToken, isNull);
      expect(transport.connectCalled, isTrue);
      expect(transport.lastToken, 'visitor_token_value');
      expect(result.visitorId, 'v_1');
      expect(result.contactId, 12345);

      await session.destroy();
    });

    test('reuses cached visitor token without init when not expired', () async {
      final config = _baseConfig();
      final store = _MemoryStore();
      final future = DateTime.now()
              .add(const Duration(hours: 12))
              .millisecondsSinceEpoch ~/
          1000;
      await store.save(
        StoredSession(
          appKey: 'app_xxx',
          visitorId: 'v_1',
          contactId: 12345,
          token: 'cached_token',
          tokenExp: future,
          realtimeUrl: 'wss://cached.example.com/connection/websocket',
          lastConversationId: 'conv_cached',
        ),
      );
      final api = _FakeApi(config);
      final transport = _FakeTransport();
      final session = Session(
        config: config,
        api: api,
        transport: transport,
        store: store,
      );

      final result = await session.startSession(const VisitorIdentity());
      await session.startSession(const VisitorIdentity());

      expect(api.initCalls, 0);
      expect(api.lastOldVisitorToken, isNull);
      expect(session.currentConversationId, 'conv_cached');
      expect(result.visitorId, 'v_1');
      expect(result.contactId, 12345);
      expect(
        result.realtimeUrl,
        'wss://cached.example.com/connection/websocket',
      );
      expect(transport.connectCalls, 1);
      expect(transport.lastToken, 'cached_token');

      await session.destroy();
    });

    test('does not reuse cached session for a different customerId', () async {
      final config = _baseConfig();
      final store = _MemoryStore();
      final future = DateTime.now()
              .add(const Duration(hours: 12))
              .millisecondsSinceEpoch ~/
          1000;
      await store.save(
        StoredSession(
          appKey: 'app_xxx',
          visitorId: 'v_old',
          contactId: 111,
          token: 'cached_token',
          tokenExp: future,
          lastConversationId: 'conv_cached',
          identityKey: 'cust_old',
        ),
      );
      final api = _FakeApi(config);
      final transport = _FakeTransport();
      final session = Session(
        config: config,
        api: api,
        transport: transport,
        store: store,
      );

      final result = await session.startSession(
        const VisitorIdentity(customerId: 'cust_new'),
      );

      expect(api.initCalls, 1);
      expect(api.lastOldVisitorToken, isNull);
      expect(session.currentConversationId, isNull);
      expect(result.visitorId, 'v_1');
      expect(store._stored?.identityKey, 'cust_new');

      await session.destroy();
    });

    test('clears cached session and emits error on app identity init failure',
        () async {
      final config = _baseConfig();
      final store = _MemoryStore();
      await store.save(
        StoredSession(
          appKey: 'app_xxx',
          visitorId: 'v_old',
          contactId: 111,
          token: 'expired_token',
          tokenExp: 1,
          lastConversationId: 'conv_cached',
          identityKey: 'cust_1',
        ),
      );
      final api = _FakeApi(config)
        ..initError = const HermesLiveChatException(
          HermesLiveChatError.appInitTokenInvalid,
          code: 'LC_APP_INIT_TOKEN_INVALID',
          message: 'App 身份 token 无效',
        );
      final transport = _FakeTransport();
      final session = Session(
        config: config,
        api: api,
        transport: transport,
        store: store,
      );
      final eventFuture = session.events.firstWhere((event) {
        return event is HermesError &&
            event.error.error == HermesLiveChatError.appInitTokenInvalid;
      });

      await expectLater(
        session.startSession(
          const VisitorIdentity(
            customerId: 'cust_1',
            identityToken: 'bad.jwt',
          ),
        ),
        throwsA(
          isA<HermesLiveChatException>().having(
            (error) => error.error,
            'error',
            HermesLiveChatError.appInitTokenInvalid,
          ),
        ),
      );

      expect(store._stored, isNull);
      expect(session.currentConversationId, isNull);
      expect(transport.disconnectCalls, 1);
      expect(
        await eventFuture.timeout(const Duration(seconds: 1)),
        isA<HermesError>(),
      );

      await session.destroy();
    });
  });

  group('Session.history', () {
    test('returns messages in chronological order', () async {
      final config = _baseConfig();
      final api = _FakeApi(config)
        ..listedMessages = [
          const Message(
            uuid: 'msg_2',
            conversationId: 'conv_1',
            clientMsgId: 'c_2',
            senderType: 'visitor',
            senderId: 'v_1',
            contentType: 'text',
            content: {'text': 'hi'},
            createdAt: 1778668800,
          ),
          const Message(
            uuid: 'msg_1',
            conversationId: 'conv_1',
            clientMsgId: 'c_1',
            senderType: 'system',
            senderId: 'system',
            contentType: 'welcome',
            content: {'text': 'welcome'},
            createdAt: 1778668800,
          ),
        ];
      final session = Session(
        config: config,
        api: api,
        transport: _FakeTransport(),
        store: _MemoryStore(),
      );

      await session.startSession(const VisitorIdentity());
      final messages = await session.history(conversationId: 'conv_1');

      expect(messages.map((message) => message.uuid), ['msg_1', 'msg_2']);
      expect(messages.first.contentType, 'welcome');

      await session.destroy();
    });
  });

  group('Session.sendText', () {
    test(
      'retries implicit cached conversation once when it is closed',
      () async {
        final future = DateTime.now()
                .add(const Duration(hours: 12))
                .millisecondsSinceEpoch ~/
            1000;
        final store = _MemoryStore();
        await store.save(
          StoredSession(
            appKey: 'app_xxx',
            visitorId: 'v_1',
            contactId: 12345,
            token: 'cached_token',
            tokenExp: future,
            lastConversationId: 'conv_old',
          ),
        );
        final config = _baseConfig();
        final api = _FakeApi(config)
          ..closedFailures = 1
          ..responseConversationId = 'conv_new';
        final session = Session(
          config: config,
          api: api,
          transport: _FakeTransport(),
          store: store,
        );
        await session.startSession(const VisitorIdentity());

        final message = await session.sendText('hello');

        expect(api.sentConversationIds, ['conv_old', null]);
        expect(message.conversationId, 'conv_new');
        expect(session.currentConversationId, 'conv_new');
        expect(store._stored?.lastConversationId, 'conv_new');

        await session.destroy();
      },
    );

    test('does not retry an explicit closed conversation', () async {
      final config = _baseConfig();
      final api = _FakeApi(config)..closedFailures = 1;
      final session = Session(
        config: config,
        api: api,
        transport: _FakeTransport(),
        store: _MemoryStore(),
      );
      await session.startSession(const VisitorIdentity());

      await expectLater(
        session.sendText('hello', conversationId: 'conv_closed'),
        throwsA(
          isA<HermesLiveChatException>().having(
            (error) => error.error,
            'error',
            HermesLiveChatError.conversationClosed,
          ),
        ),
      );
      expect(api.sentConversationIds, ['conv_closed']);

      await session.destroy();
    });

    test('reconnects realtime with renewed URL and token', () async {
      final past = DateTime.now()
              .subtract(const Duration(hours: 1))
              .millisecondsSinceEpoch ~/
          1000;
      final future = DateTime.now()
              .add(const Duration(hours: 12))
              .millisecondsSinceEpoch ~/
          1000;
      final store = _MemoryStore();
      await store.save(
        StoredSession(
          appKey: 'app_xxx',
          visitorId: 'v_1',
          contactId: 12345,
          token: 'old_token',
          tokenExp: past,
          realtimeUrl: 'wss://old.example.com/connection/websocket',
        ),
      );
      final config = _baseConfig();
      final api = _FakeApi(config)
        ..tokenValue = 'renewed_token'
        ..tokenExp = future
        ..responseRealtimeUrl = 'wss://new.example.com/connection/websocket'
        ..conversations = const [
          Conversation(
            uuid: 'conv_1',
            status: 'assigned',
            channelType: 'app',
            channelId: 'app_xxx',
          ),
        ];
      final transport = _FakeTransport();
      final session = Session(
        config: config,
        api: api,
        transport: transport,
        store: store,
      );

      await session.sendText('hello');

      expect(api.lastOldVisitorToken, 'old_token');
      expect(
        store._stored?.realtimeUrl,
        'wss://new.example.com/connection/websocket',
      );
      expect(transport.connectCalls, 1);
      expect(transport.lastUrl, 'wss://new.example.com/connection/websocket');
      expect(transport.lastToken, 'renewed_token');

      await session.destroy();
    });

    test('disconnects idle realtime and reconnects before send', () async {
      final config = HermesLiveChatConfig(
        baseUrl: 'https://chat.example.com',
        appKey: 'app_xxx',
        realtimeIdleDisconnectDelay: const Duration(milliseconds: 20),
      );
      final future = DateTime.now()
              .add(const Duration(hours: 12))
              .millisecondsSinceEpoch ~/
          1000;
      final api = _FakeApi(config)
        ..tokenExp = future
        ..conversations = const [
          Conversation(
            uuid: 'conv_1',
            status: 'assigned',
            channelType: 'app',
            channelId: 'app_xxx',
          ),
        ];
      final transport = _FakeTransport();
      final session = Session(
        config: config,
        api: api,
        transport: transport,
        store: _MemoryStore(),
      );

      await session.startSession(const VisitorIdentity());
      expect(transport.connectCalls, 1);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(transport.disconnectCalls, 1);

      await session.sendText('hello');

      expect(transport.connectCalls, 2);
      expect(api.sentConversationIds, ['conv_1']);

      await session.destroy();
    });
  });

  group('Historical satisfaction on the chat page', () {
    late Session session;
    late _FakeApi api;
    late _FakeTransport transport;
    late _MemoryStore store;

    Future<void> open(WidgetTester tester, List<Conversation> conversations) async {
      final config = _baseConfig();
      api = _FakeApi(config)
        ..tokenExp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600
        ..responseConversationId = 'B'
        ..conversations = conversations
        ..listedMessages = [
          if (conversations.any((item) => item.uuid == 'A' && item.status == 'closed'))
            const Message(uuid: 'close-a', conversationId: 'A', clientMsgId: 'close-a', senderType: 'system',
                senderId: 'system', contentType: 'close', content: {'text': 'A ended'}, createdAt: 10,),
          const Message(uuid: 'first-b', conversationId: 'B', clientMsgId: 'first-b', senderType: 'visitor',
              senderId: 'visitor', contentType: 'text', content: {'text': 'B before'}, createdAt: 20,),
        ];
      transport = _FakeTransport();
      store = _MemoryStore();
      session = Session(config: config, api: api, transport: transport, store: store);
      await tester.pumpWidget(MaterialApp(home: HermesLiveChatPage(
        client: _PageClient(session), identity: const VisitorIdentity(customerId: 'visitor'),
        welcome: '', startSessionOnOpen: true,
      ),),);
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      // Stream teardown must run on the real event loop, not the widget test clock.
      await tester.runAsync(session.destroy);
    }

    void publish(Conversation conversation) => transport.emit(Publication(
      type: 'livechat.conversation.updated', conversation: conversation,
    ),);

    testWidgets('skip and submit update only A, including read receipts and realtime echoes', (tester) async {
      await open(tester, [_thread('B'), _thread('A', ratingStatus: 'pending')]);
      try {
        final historyToggle = find.text('查看更早消息');
        if (historyToggle.evaluate().isNotEmpty) {
          await tester.tap(historyToggle);
          await tester.pumpAndSettle();
        }
        expect(api.readIds, contains('close-a'));
        expect(find.text('Review A'), findsNothing);

        for (final status in ['skipped', 'evaluated']) {
          await tester.tap(find.text('Rate this service'));
          await tester.pumpAndSettle();
          expect(find.text('Review A'), findsOneWidget);
          await tester.tap(status == 'skipped' ? find.byTooltip('Not now') : find.text('Submit'));
          await tester.pumpAndSettle();
          publish(_thread('A', ratingStatus: status));
          await tester.pumpAndSettle();

          final card = find.text(status == 'skipped' ? 'Rate this service' : 'Thanks for rating A');
          expect(tester.getCenter(card).dy, lessThan(tester.getCenter(find.text('B before')).dy));
          expect(find.text('Review A'), findsNothing);
          expect(find.text('已连接'), findsOneWidget);
          expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
          expect(session.currentConversationId, 'B');
          expect(store._stored?.lastConversationId, 'B');
          await tester.enterText(find.byType(TextField), 'B after $status');
          await tester.tap(find.byTooltip('发送'));
          await tester.pumpAndSettle();
          expect(api.sentConversationIds.last, 'B');
          expect(find.text('B after $status'), findsOneWidget);
        }
        expect(api.satisfactionActions, ['skip:A', 'submit:A']);

        publish(_thread('B', ratingStatus: 'pending'));
        await tester.pumpAndSettle();
        expect(find.text('Review B'), findsOneWidget);
        publish(_thread('A', ratingStatus: 'evaluated'));
        await tester.pumpAndSettle();
        expect(find.text('Review B'), findsOneWidget);
        await tester.tap(find.byTooltip('Not now'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
        expect(store._stored?.lastConversationId, isNull);
      } finally {
        await close(tester);
      }
    });

    testWidgets('long options and a rating-dependent remark remain usable on narrow screens', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await open(tester, [_thread('B')]);
      try {
        publish(const Conversation(
          uuid: 'B', status: 'closed', channelType: 'app', channelId: 'app_xxx',
          satisfaction: ConversationSatisfaction(
            status: 'pending',
            formConfig: SatisfactionFormConfig(
              modalTitle: '请对本次服务进行评价',
              solvedItem: {
                'enabled': true, 'required': true, 'prompt': '您的问题是否已解决？',
                'solved_label': '问题已经完全解决了', 'unsolved_label': '问题仍然没有解决',
              },
              ratingItem: {'enabled': true, 'default_select': 'five_stars', 'labels': {'5': '非常满意'}},
              remarkItem: {
                'enabled': true, 'placeholder': '请输入建议',
                'require_on_low_rating': true, 'required_rating_levels': [5],
              },
              submitButtonText: '提交',
            ),
          ),
        ),);
        await tester.pumpAndSettle();
        await tester.tap(find.text('问题已经完全解决了'));
        await tester.pumpAndSettle();
        final remark = find.byWidgetPredicate((widget) => widget is TextField && widget.maxLength == 500);
        expect(tester.getCenter(find.text('非常满意')).dy, lessThan(tester.getTopLeft(remark).dy));
        expect(tester.widget<TextField>(remark).decoration?.hintText, contains('required'));
        await tester.tap(find.text('提交'));
        await tester.pumpAndSettle();
        expect(api.satisfactionActions, isEmpty);
        await tester.enterText(remark, '非常感谢');
        await tester.pumpAndSettle();
        expect(find.text('4/500'), findsOneWidget);
        await tester.ensureVisible(find.text('提交'));
        await tester.tap(find.text('提交'));
        await tester.pumpAndSettle();
        expect(api.satisfactionActions, ['submit:B']);
      } finally {
        await close(tester);
      }
    });

    testWidgets('switching to B cancels a queued or visible A invitation without skipping either', (tester) async {
      await open(tester, [_thread('A')]);
      try {
        publish(_thread('A', ratingStatus: 'pending'));
        publish(_thread('B'));
        await tester.pumpAndSettle();
        expect(find.text('Review A'), findsNothing);
        publish(_thread('B', ratingStatus: 'pending'));
        await tester.pumpAndSettle();
        expect(find.text('Review B'), findsOneWidget);
        publish(_thread('C'));
        await tester.pumpAndSettle();
        expect(find.text('Review B'), findsNothing);
        expect(api.satisfactionActions, isEmpty);
        expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      } finally {
        await close(tester);
      }
    });
  });

  group('Session realtime publications', () {
    late HermesLiveChatConfig config;
    late _FakeApi api;
    late _FakeTransport transport;
    late _MemoryStore store;
    late Session session;

    setUp(() async {
      config = _baseConfig();
      api = _FakeApi(config);
      transport = _FakeTransport();
      store = _MemoryStore();
      session = Session(
        config: config,
        api: api,
        transport: transport,
        store: store,
      );
      await session.startSession(const VisitorIdentity(customerId: 'cust_1'));
    });

    tearDown(() async {
      await session.destroy();
    });

    test('emits MessageReceived for livechat.message.created', () async {
      final completer = Completer<HermesLiveChatEvent>();
      session.events
          .firstWhere((e) => e is MessageReceived)
          .then(completer.complete);

      transport.emit(
        Publication.fromJson({
          'v': 1,
          'type': 'livechat.message.created',
          'event_id': 'evt_1',
          'conversation': {
            'uuid': 'conv_1',
            'status': 'assigned',
            'assignee_type': 'bot',
            'channel_type': 'app',
            'channel_id': 'app_xxx',
          },
          'message': {
            'uuid': 'msg_1',
            'conversation_id': 'conv_1',
            'client_msg_id': 'c_1',
            'sender_type': 'bot',
            'sender_id': 'bot_x',
            'content_type': 'text',
            'content': {'text': 'hi'},
            'created_at': 1778668800,
          },
        }),
      );

      final event = await completer.future.timeout(const Duration(seconds: 1))
          as MessageReceived;
      expect(event.message.uuid, 'msg_1');
      expect(event.conversation.uuid, 'conv_1');
      expect(session.currentConversationId, 'conv_1');
    });

    test('drops duplicate event_id', () async {
      final received = <HermesLiveChatEvent>[];
      final sub = session.events
          .where((e) => e is MessageReceived)
          .listen(received.add);

      Publication build() => Publication.fromJson({
            'v': 1,
            'type': 'livechat.message.created',
            'event_id': 'evt_dup',
            'conversation': {
              'uuid': 'conv_1',
              'status': 'assigned',
              'channel_type': 'app',
              'channel_id': 'app_xxx',
            },
            'message': {
              'uuid': 'msg_dup',
              'conversation_id': 'conv_1',
              'client_msg_id': 'c_dup',
              'sender_type': 'bot',
              'sender_id': 'bot_x',
              'content_type': 'text',
              'content': {'text': 'hi'},
              'created_at': 1778668800,
            },
          });

      transport.emit(build());
      transport.emit(build());
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(received, hasLength(1));
      await sub.cancel();
    });

    test(
      'emits ConversationUpdated for livechat.conversation.updated',
      () async {
        final completer = Completer<HermesLiveChatEvent>();
        session.events
            .firstWhere((e) => e is ConversationUpdated)
            .then(completer.complete);

        transport.emit(
          Publication.fromJson({
            'v': 1,
            'type': 'livechat.message.created',
            'event_id': 'evt_seed',
            'conversation': {
              'uuid': 'conv_1',
              'status': 'assigned',
              'channel_type': 'app',
              'channel_id': 'app_xxx',
            },
            'message': {
              'uuid': 'msg_seed',
              'conversation_id': 'conv_1',
              'client_msg_id': 'c_seed',
              'sender_type': 'bot',
              'sender_id': 'bot_x',
              'content_type': 'text',
              'content': {'text': 'hi'},
              'created_at': 1778668800,
            },
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(session.currentConversationId, 'conv_1');

        transport.emit(
          Publication.fromJson({
            'v': 1,
            'type': 'livechat.conversation.updated',
            'event_id': 'evt_close',
            'conversation': {
              'uuid': 'conv_1',
              'status': 'closed',
              'channel_type': 'app',
              'channel_id': 'app_xxx',
              'closed_by': 'bot',
            },
            'event': {
              'event_type': 'closed',
              'actor_type': 'bot',
              'actor_id': 'bot_x',
              'created_at': 1778668900,
            },
          }),
        );

        final event = await completer.future.timeout(const Duration(seconds: 1))
            as ConversationUpdated;
        expect(event.conversation.status, 'closed');
        expect(event.event?.eventType, 'closed');
        expect(session.currentConversationId, isNull);
        expect(store._stored?.lastConversationId, isNull);
      },
    );
  });
}
