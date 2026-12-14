import '../errors.dart';
import '../public_types.dart';

/// SDK-owned copy only. The host's locale and the language of plan content
/// are independent of the language selected when opening a chat.
enum ChatStrings {
  en('en'),
  zh('zh-CN'),
  es('es');

  const ChatStrings(this.locale);
  final String locale;

  static ChatStrings resolve(String? pageLocale, String? identityLocale) =>
      _supported(pageLocale) ?? _supported(identityLocale) ?? en;

  static ChatStrings? _supported(String? locale) {
    if (locale == null) return null;
    final tag = locale.trim().toLowerCase().replaceAll('_', '-');
    if (tag == 'zh' || tag == 'zh-cn' || tag == 'zh-hans' ||
        tag.startsWith('zh-hans-')) {
      return zh;
    }
    if (tag == 'en' || tag.startsWith('en-')) return en;
    if (tag == 'es' || tag.startsWith('es-')) return es;
    return null;
  }

  String _pick(String english, String chinese, String spanish) => switch (this) {
    en => english,
    zh => chinese,
    es => spanish,
  };

  String get title => _pick('Live chat', '在线客服', 'Chat en vivo');
  String get launcher => _pick('Contact support', '联系客服', 'Contactar con soporte');
  String get back => _pick('Back', '返回', 'Volver');
  String get close => _pick('Close', '关闭', 'Cerrar');
  String get loading => _pick('Loading conversation', '正在加载会话', 'Cargando conversación');
  String get startTyping => _pick('Start typing a message', '开始输入消息', 'Empieza a escribir un mensaje');
  String get history => _pick('View earlier messages', '查看更早消息', 'Ver mensajes anteriores');
  String get loadingHistory => _pick('Loading earlier messages…', '正在加载更早消息…', 'Cargando mensajes anteriores…');
  String get typeMessage => _pick('Type a message', '输入消息', 'Escribe un mensaje');
  String get closed => _pick('Conversation closed', '会话已结束', 'Conversación cerrada');
  String get send => _pick('Send', '发送', 'Enviar');
  String get sending => _pick('Sending message', '正在发送消息', 'Enviando mensaje');
  String get sendImage => _pick('Send image', '发送图片', 'Enviar imagen');
  String get uploading => _pick('Uploading image', '正在上传图片', 'Subiendo imagen');
  String get image => _pick('Image', '图片', 'Imagen');
  String get file => _pick('[File]', '[文件]', '[Archivo]');
  String get imageFailed => _pick('Failed to load image', '图片加载失败', 'No se pudo cargar la imagen');
  String get imageTooLarge => _pick('Image exceeds 10MB', '图片不能超过 10MB', 'La imagen supera 10 MB');

  String connection(ConnectionState state) => switch (state) {
    ConnectionState.connecting => _pick('Connecting', '连接中', 'Conectando'),
    ConnectionState.connected => _pick('Connected', '已连接', 'Conectado'),
    ConnectionState.disconnected => _pick('Disconnected', '已断开', 'Desconectado'),
    ConnectionState.idle => _pick('Not connected', '未连接', 'Sin conexión'),
  };

  String get rate => _pick('Rate this service', '评价本次服务', 'Califique este servicio');
  String get expired => _pick('Rating expired', '评价已过期', 'Evaluación caducada');
  String get thanks => _pick('Thank you for your feedback!', '感谢您的评价！', '¡Gracias por tu comentario!');
  String get solvedPrompt => _pick('Was your issue resolved?', '本次问题是否已解决？', '¿Se resolvió su problema?');
  String get solved => _pick('Resolved', '已解决', 'Resuelto');
  String get unsolved => _pick('Not resolved', '未解决', 'No resuelto');
  String get tapToRate => _pick('Tap a star to rate', '点击星星评分', 'Toca una estrella para calificar');
  String stars(int count) => switch (this) {
    en => count == 1 ? '1 star' : '$count stars',
    zh => '$count 星',
    es => count == 1 ? '1 estrella' : '$count estrellas',
  };
  String get remark => _pick('Share your comments', '请输入评价内容', 'Comparte tus comentarios');
  String get requiredSuffix => _pick(' (required)', '（必填）', ' (obligatorio)');
  String get solvedRequired => _pick(
    'Please tell us whether your issue was resolved',
    '请选择问题是否已解决',
    'Indique si se resolvió su problema',
  );
  String get ratingRequired => _pick('Please select a star rating', '请选择星级', 'Seleccione una calificación');
  String get remarkRequired => _pick('Please enter a comment', '请填写评价内容', 'Escriba un comentario');
  String get ratingRemarkRequired => _pick('Please explain this rating', '该星级评价请填写原因', 'Explique esta calificación');
  String get submit => _pick('Submit', '提交评价', 'Enviar');
  String get submitting => _pick('Submitting…', '提交中…', 'Enviando…');
  String get notNow => _pick('Not now', '暂不评价', 'Ahora no');
  String get submitFailed => _pick(
    'Failed to submit rating, please try again',
    '提交评价失败，请重试',
    'No se pudo enviar la evaluación, inténtelo de nuevo',
  );
  String get skipFailed => _pick('Could not skip evaluation', '跳过评价失败，请重试', 'No se pudo omitir la evaluación');

  // Detailed SDK and server messages belong in the host callback, not the UI.
  String failure(HermesLiveChatError error, {String? fallback}) => switch (error) {
    HermesLiveChatError.satisfactionExpired => expired,
    HermesLiveChatError.satisfactionAlreadyEvaluated =>
      _pick('Rating already submitted', '已提交评价', 'Evaluación ya enviada'),
    HermesLiveChatError.satisfactionUnavailable =>
      _pick('Rating unavailable', '评价不可用', 'Evaluación no disponible'),
    HermesLiveChatError.conversationClosed => closed,
    HermesLiveChatError.attachmentTooLarge => imageTooLarge,
    HermesLiveChatError.attachmentTypeInvalid => _pick(
      'Only JPG, PNG, or GIF images are supported',
      '仅支持 JPG、PNG、GIF 图片',
      'Solo se admiten imágenes JPG, PNG o GIF',
    ),
    HermesLiveChatError.messageRateLimited =>
      _pick('Please wait before sending another message', '发送过于频繁，请稍后再试', 'Espera antes de enviar otro mensaje'),
    HermesLiveChatError.contentInvalid =>
      _pick('Invalid message content', '消息内容无效', 'Contenido de mensaje no válido'),
    HermesLiveChatError.appInitTokenInvalid ||
    HermesLiveChatError.invalidVisitorId ||
    HermesLiveChatError.tokenInvalid =>
      _pick('Could not verify your identity', '身份验证失败', 'No se pudo verificar tu identidad'),
    HermesLiveChatError.appInitTokenExpired || HermesLiveChatError.tokenExpired =>
      _pick('Session expired', '登录已过期', 'Sesión caducada'),
    HermesLiveChatError.network =>
      _pick('Network error, please try again', '网络异常，请重试', 'Error de red, inténtalo de nuevo'),
    HermesLiveChatError.notConfigured ||
    HermesLiveChatError.channelDisabled ||
    HermesLiveChatError.domainNotAllowed ||
    HermesLiveChatError.orgDisabled ||
    HermesLiveChatError.conversationForbidden ||
    HermesLiveChatError.realtimeConnectUnauthorized ||
    HermesLiveChatError.realtimeProviderUnavailable =>
      _pick('Live chat is unavailable', '在线客服暂不可用', 'El chat en vivo no está disponible'),
    HermesLiveChatError.badRequest || HermesLiveChatError.unknown =>
      fallback ?? _pick('Something went wrong, please try again', '操作失败，请重试', 'Algo salió mal, inténtalo de nuevo'),
  };
}
