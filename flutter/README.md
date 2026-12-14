# Hermes LiveChat Flutter SDK 接入

Hermes LiveChat Flutter SDK 用于客户 App 内接入在线咨询。提供基础聊天 UI，也保留能力层 API 供业务 App 自定义聊天页。

接入方式：App 用公开 `app_key` 初始化；业务用户 ID 作为弱绑定字段传给 LiveChat，用来复用联系人和历史会话，不作为强认证凭据。

## 接入前准备

需要后端或运营先提供：

| 参数 | 示例 | 说明 |
|---|---|---|
| `baseUrl` | `https://chat.example.com` | LiveChat 访客 REST API 公网地址 |
| `appKey` | `019e6335c04478838ef4f9418263d279` | 管理后台 App 渠道生成的公开 key |
| `realtimeUrl` | `wss://chat.example.com/connection/websocket` | 可选；不传时 SDK 从 `baseUrl` 自动推导 |
| `customerId` | `u_8f3a...` | 可选；业务侧稳定、不可枚举的用户标识 |

后台编辑 App 渠道时，开关名称是「Secret 验证」。App Secret 只在管理后台和客户 App Backend 使用，不是 Flutter SDK 参数：

| 配置项 | 配置位置 | 说明 |
|---|---|---|
| `Secret 验证` (`is_auth`) | LiveChat 管理后台 App 渠道 | 关闭表示弱绑定模式；开启表示强身份签名校验 |
| `Secret Key` / `App Secret` | LiveChat 管理后台 App 渠道 | 创建或编辑 App 渠道时生成/配置，客户 App Backend 保存，不能写进 Flutter App |
| `identity_token` | 客户 App Backend 签发 | 使用 App Secret 以 HS256 签发，Flutter App 通过 `VisitorIdentity(identityToken: ...)` 传给 SDK |

默认「Secret 验证」关闭时，SDK 不需要客户 App Backend 签 token，不需要 App secret，也不需要 `X-Arke-Service-Token`。

如果管理端开启「Secret 验证」，客户 App Backend 必须用该 App 的 `Secret Key` 签发短期 HS256 `identity_token`，App 再通过 `VisitorIdentity(identityToken: ...)` 传给 SDK。不要把 `Secret Key` 放进客户端。

## 安装

使用 path 方式接入：

```yaml
dependencies:
  hermes_livechat:
    path: ../hermes-arke/sdk/flutter
```

要求：

- Dart `>=3.0.0 <4.0.0`
- Flutter `>=3.10.0`

默认聊天页使用 `image_picker` 选择图片。iOS 宿主 App 需要在 `Info.plist` 配置 `NSPhotoLibraryUsageDescription`；Android 通常通过系统选择器授权，不需要额外存储权限。

## 三端 SDK 说明

当前 `sdk/flutter/` 是 Flutter package，适用于 Flutter App。纯 Android 或纯 iOS App 不能直接 import 这个包，需要独立 native SDK。

SDK 能力按三端对齐：

| SDK | 语言 / 包形态 | UI |
|---|---|---|
| Flutter SDK | Dart package，`sdk/flutter/` | 基础聊天页 + 能力层 API |
| Android SDK | Kotlin 优先，Java 兼容；`sdk/android/` | 基础聊天页 + 能力层 API |
| iOS SDK | Swift Package；`sdk/ios/` | 基础聊天页 + 能力层 API |

三端 API 语义保持一致：

- `configure(baseUrl, appKey, realtimeUrl?)`
- `prefetchWelcome(locale?)`
- `startSession(identity)`
- `sendText(text, conversationId?)`
- `sendTextMessages(text, conversationId?)`
- `sendImage(...)`
- `sendImageMessages(...)`
- `history(conversationId, afterId?, limit?)`
- `markRead(conversationId, messageId)`
- `events`
- 默认聊天页和入口按钮
- `startSessionOnOpen` 默认 `false`

协议是跨平台的，核心流程不变：用 `baseUrl + appKey` 初始化；打开入口先拉 `/public-config`；首次发送前 `/init` 换 visitor token；后续 REST 和 Centrifugo realtime 使用同一个 visitor token。

Android / iOS 实时通道使用 Centrifugo 官方维护的 native client：`centrifuge-java` 用于 Android / Java，`centrifuge-swift` 用于 iOS。

## 快速接入基础 UI

### 1. App 启动时配置

```dart
import 'package:flutter/foundation.dart';
import 'package:hermes_livechat/hermes_livechat.dart';

void initLiveChat() {
  HermesLiveChat.instance.configure(
    HermesLiveChatConfig(
      baseUrl: 'https://chat.example.com',
      appKey: '019e6335c04478838ef4f9418263d279',
      logger: debugPrint,
    ),
  );
}
```

`configure()` 调一次即可。切换租户、切换账号或需要完全重置 SDK 时，先调用 `destroy()` 再重新 `configure()`。

### 2. 打开默认聊天页

`HermesLiveChatLauncher` 和 `HermesLiveChatPage` 的 `locale` 控制内置聊天和评价界面，未指定时使用 `VisitorIdentity.locale`。支持 `zh-CN`、`en`、`es`，默认英文。自定义标题及接待方案文案保持原样。

入口按钮：

```dart
HermesLiveChatLauncher(
  identity: VisitorIdentity(
    customerId: currentUser.stableLivechatId,
    name: currentUser.name,
    email: currentUser.email,
    locale: 'zh-CN',
  ),
);
```

或从业务入口手动 push：

```dart
Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => HermesLiveChatPage(
      identity: VisitorIdentity(
        customerId: currentUser.stableLivechatId,
        name: currentUser.name,
        email: currentUser.email,
        locale: 'zh-CN',
      ),
      title: '在线客服',
      locale: 'zh-CN',
      // 默认 false：打开页面只拉欢迎语，首次发送前才创建 visitor。
      // 如果业务希望进入页面就恢复历史，可设为 true。
      startSessionOnOpen: false,
    ),
  ),
);
```

默认聊天页会处理：

- 拉欢迎语
- 首次发送前创建 visitor session
- 文本发送
- 图片选择、上传和图片消息展示
- 历史消息
- 实时下行消息
- 连接状态和页面级错误提示；SDK / 网络 / 初始化失败不会写入聊天消息流
- 会话关闭后的输入禁用

业务 App 也可以继续用能力层的 `sendImage()` 接入自己的图片选择和预览。

`startSessionOnOpen` 默认是 `false`，以保持“打开入口只拉欢迎语，不创建 visitor”的流程。设为 `true` 时，进入聊天页会立即创建 / 续签 visitor session、尝试恢复已有会话历史并连接 realtime；不会因为打开页面而创建空对话。如果历史中已有 `content_type=welcome`，会作为会话第一条消息渲染，不再展示本地占位欢迎语。

## 自定义 UI 接入

如果业务 App 要完全自定义聊天页，直接使用下面的能力层 API。

### 1. 打开聊天入口时拉欢迎语

```dart
final welcome = await HermesLiveChat.instance.prefetchWelcome(locale: 'zh-CN');
```

这一步只读取配置，不创建 visitor，不连接 WebSocket。业务 UI 可以把 `welcome` 展示成第一条欢迎语。

### 2. 用户首次发送前创建 visitor session

```dart
await HermesLiveChat.instance.startSession(
  VisitorIdentity(
    customerId: currentUser.stableLivechatId,
    name: currentUser.name,
    email: currentUser.email,
    locale: 'zh-CN',
    attrs: {
      'vip_level': currentUser.vipLevel,
      'app_version': appVersion,
    },
  ),
);
```

`startSession()` 会调用 `/init`，拿到 visitor token，并用同一个 token 连接 Centrifugo。它不会创建空对话；首次发送才会由服务端创建真实对话，并在同一个响应里返回 `welcome` 和本次用户消息。自定义 UI 若要一次性合并渲染，使用 `sendTextMessages()` / `sendImageMessages()`；`sendText()` / `sendImage()` 仍保持返回本次用户消息。SDK 也会把额外的 `welcome` 通过 `events` 下发，并用响应消息去重后续 realtime。

### 3. 监听消息和状态

```dart
final subscription = HermesLiveChat.instance.events.listen((event) {
  if (event is ConnectionStateChanged) {
    renderConnectionState(event.state);
    return;
  }

  if (event is MessageReceived) {
    appendMessage(event.message);
    return;
  }

  if (event is ConversationUpdated) {
    updateConversation(event.conversation);
    return;
  }

  if (event is MessageRead) {
    markMessageRead(event.messageId, event.readAt);
  }
});
```

聊天页销毁时记得取消业务侧订阅：

```dart
await subscription.cancel();
```

### 4. 发送消息

```dart
try {
  final message = await HermesLiveChat.instance.sendText('你好，我想咨询订单问题');
  appendMessage(message);
} on HermesLiveChatException catch (error) {
  showLivechatError(error);
}
```

发送图片：

```dart
await HermesLiveChat.instance.sendImage(
  bytes: imageBytes,
  mimeType: 'image/jpeg',
);
```

拉历史和已读：

```dart
final conversationId = HermesLiveChat.instance.currentConversationId;
if (conversationId != null) {
  final messages = await HermesLiveChat.instance.history(
    conversationId: conversationId,
    limit: 50,
  );

  // SDK 返回按 created_at 正序排列的历史消息。
  await HermesLiveChat.instance.markRead(
    conversationId: conversationId,
    messageId: messages.last.uuid,
  );
}
```

## 身份字段怎么传

| 字段 | 建议 |
|---|---|
| `customerId` | 首选，用于把业务用户和 LiveChat contact 绑定 |
| `externalUserId` | 兼容旧字段；没有历史包袱时优先用 `customerId` |
| `name` / `email` / `avatar` | 展示和客服识别用，不参与强认证 |
| `identityToken` | 「Secret 验证」开启时必填，由客户 App Backend 用 App `Secret Key` 签发 |
| `attrs` | 业务扩展信息，例如会员等级、App 版本、订单上下文 |

注意：

- `customerId` 是客户端声明字段，只能做弱绑定，不能当登录态认证结果。
- 不要传自增 ID、手机号、邮箱等可猜测或敏感值。
- 建议传稳定、不可枚举的业务用户 ID，或服务端生成的哈希 ID。
- 如需要身份防伪造，请在管理端开启「Secret 验证」，并接入服务端签名身份模式。

`identity_token` 使用 HS256 JWT，推荐 claims：

```jsonc
{
  "aud": "livechat:init",
  "app_key": "<app_key>",
  "sub": "<stable_user_id>",
  "customer_id": "<stable_user_id>",
  "name": "Alice",
  "email": "alice@example.com",
  "iat": 1778668800,
  "exp": 1778669100
}
```

`exp` 必填，建议有效期 5 分钟内；`app_key` 如存在必须与当前 App 渠道一致。

当 `/init` 返回 `APP_INIT_TOKEN_INVALID` 或 `APP_INIT_TOKEN_EXPIRED` 时，SDK 会清空当前 `appKey` 下的本地 visitor session、断开 realtime，并通过 `HermesError` 事件抛出错误。默认聊天页会把 SDK / 网络 / 初始化失败展示为页面级错误提示，不写入聊天消息流；身份 token 无效或过期时还会进入不可发送状态，不再继续展示欢迎语伪装成已连通会话。宿主 App 应重新向客户 App Backend 获取新的 `identity_token` 后再打开聊天页或重试 `startSession()`。

## 生命周期

- 进入后台后，SDK 默认等待 30 秒再断开 WebSocket，避免短暂切后台造成频繁重连。
- 回到前台时，SDK 会自动重连。
- visitor token 临近过期时，发送消息、拉历史、已读等操作会自动重走 `/init` 续签。
- 断线重连后，业务层可用 `history(afterId: lastMessageId)` 拉补缺失消息；SDK 会对 realtime 事件做短期去重。

## 常见问题

**`notConfigured`**

先调用 `HermesLiveChat.instance.configure(...)`。

**`channelDisabled` / `orgDisabled`**

检查管理后台 App 渠道是否启用、机构是否开通 LiveChat。

**`appInitTokenInvalid` / `appInitTokenExpired`**

App 渠道开启了「Secret 验证」，但 `identityToken` 缺失、签名 secret 不匹配、`app_key/aud/exp` 不合法或已过期。

**收不到实时消息**

检查 `baseUrl` 推导出的 WebSocket 地址是否可访问；如生产地址不是同域，显式配置 `realtimeUrl`。

**同一个用户历史会话对不上**

检查 `customerId` 是否稳定且一人一值。不要给匿名用户统一传同一个兜底 ID。
