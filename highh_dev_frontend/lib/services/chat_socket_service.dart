import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../config/chat_config.dart';
import '../models/chat_message.dart';

/// Wraps chat_backend's WebSocket protocol:
///   connect:  ws://<host>/ws?token=<jwt>
///   send:     {"type":"message.send","conversation_id":..,"content":..,"client_msg_id":..}
///   receive:  {"type":"message.new", ...}  and  {"type":"message.ack", ...}
///   read:     {"type":"message.read","conversation_id":..}
///   typing:   {"type":"typing.start"|"typing.stop","conversation_id":..}
///   keepalive: {"type":"ping"} / {"type":"pong"} every ~30s
///
/// NOTE: exact JSON field names below follow chat_backend's documented
/// event table. If your deployed version differs slightly (e.g. a
/// `presence.update` event isn't in the public spec), adjust the
/// `_handleEvent` switch to match what your server actually emits —
/// everything else in this file stays the same.
class ChatSocketService {
  WebSocketChannel? _channel;
  StreamController<ChatMessage>? _messagesController;
  StreamController<bool>? _typingController;
  StreamController<String>? _readReceiptController;
  Timer? _pingTimer;
  Timer? _typingStopTimer;
  String? _myUserId;
  String? _activeConversationId;
  bool _disposed = false;
  bool _iAmTyping = false;

  Stream<ChatMessage> get messages => _messagesController!.stream;

  /// Emits true when the other side starts typing, false when they stop.
  Stream<bool> get typingStatus => _typingController!.stream;

  /// Emits a message ID whenever the other side marks it read.
  Stream<String> get readReceipts => _readReceiptController!.stream;

  void connect(String jwt, String myUserId) {
    _myUserId = myUserId;
    _messagesController = StreamController<ChatMessage>.broadcast();
    _typingController = StreamController<bool>.broadcast();
    _readReceiptController = StreamController<String>.broadcast();
    _disposed = false;
    _openSocket(jwt);
  }

  void _openSocket(String jwt) {
    final uri = Uri.parse('${ChatConfig.wsBaseUrl}?token=$jwt');
    _channel = WebSocketChannel.connect(uri);

    _channel!.stream.listen(
      (raw) {
        try {
          final data = jsonDecode(raw as String) as Map<String, dynamic>;
          _handleEvent(data);
        } catch (_) {
          // Ignore malformed frames rather than crashing the socket listener.
        }
      },
      onDone: () => _scheduleReconnect(jwt),
      onError: (_) => _scheduleReconnect(jwt),
      cancelOnError: true,
    );

    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      _send({'type': 'ping'});
    });
  }

  void _handleEvent(Map<String, dynamic> data) {
    final type = data['type'];
    switch (type) {
      case 'message.new':
      case 'message.ack':
        final msg = ChatMessage.fromJson(data, _myUserId ?? '');
        if (msg.content.isNotEmpty) {
          _messagesController?.add(msg);
        }
        break;
      case 'typing.start':
        _typingController?.add(true);
        break;
      case 'typing.stop':
        _typingController?.add(false);
        break;
      case 'message.read':
        final messageId = data['message_id']?.toString();
        if (messageId != null) {
          _readReceiptController?.add(messageId);
        } else {
          // Some servers send a read-up-to marker without individual IDs —
          // surface a sentinel the UI can treat as "mark all as read".
          _readReceiptController?.add('*');
        }
        break;
      case 'pong':
        break;
      default:
        break;
    }
  }

  void _scheduleReconnect(String jwt) {
    if (_disposed) return;
    Future.delayed(const Duration(seconds: 3), () {
      if (!_disposed) _openSocket(jwt);
    });
  }

  void sendMessage(String conversationId, String content, {String? clientMsgId}) {
    final id = clientMsgId ?? DateTime.now().microsecondsSinceEpoch.toString();
    _send({
      'type': 'message.send',
      'conversation_id': conversationId,
      'content': content,
      'client_msg_id': id,
    });
  }

  void markRead(String conversationId) {
    _send({'type': 'message.read', 'conversation_id': conversationId});
  }

  /// Call on every keystroke. Debounces so 'typing.stop' fires ~2.5s after
  /// the user pauses, matching WhatsApp-style behavior, without spamming
  /// 'typing.start' on every character.
  void notifyTyping(String conversationId) {
    _activeConversationId = conversationId;
    if (!_iAmTyping) {
      _iAmTyping = true;
      _send({'type': 'typing.start', 'conversation_id': conversationId});
    }
    _typingStopTimer?.cancel();
    _typingStopTimer = Timer(const Duration(milliseconds: 2500), () {
      _iAmTyping = false;
      _send({'type': 'typing.stop', 'conversation_id': conversationId});
    });
  }

  void stopTypingNow() {
    _typingStopTimer?.cancel();
    if (_iAmTyping && _activeConversationId != null) {
      _iAmTyping = false;
      _send({'type': 'typing.stop', 'conversation_id': _activeConversationId});
    }
  }

  void _send(Map<String, dynamic> payload) {
    try {
      _channel?.sink.add(jsonEncode(payload));
    } catch (_) {
      // Socket not ready — the periodic reconnect will recover it.
    }
  }

  void dispose() {
    _disposed = true;
    _pingTimer?.cancel();
    _typingStopTimer?.cancel();
    _channel?.sink.close();
    _messagesController?.close();
    _typingController?.close();
    _readReceiptController?.close();
  }
}
