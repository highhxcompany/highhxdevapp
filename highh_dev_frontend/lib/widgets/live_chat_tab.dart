import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/chat_message.dart';
import '../models/client_model.dart';
import '../services/chat_api_service.dart';
import '../services/chat_attachment_service.dart';
import '../services/chat_socket_service.dart';
import '../services/client_actions_service.dart';
import '../theme/app_theme.dart';
import '../utils/chat_reconciliation.dart';
import 'skeleton_loader.dart';

const int _pageSize = 30;
const int _maxAttachmentBytes = 15 * 1024 * 1024; // matches storage.rules

class LiveChatTab extends StatefulWidget {
  final ClientModel client;

  const LiveChatTab({super.key, required this.client});

  @override
  State<LiveChatTab> createState() => _LiveChatTabState();
}

class _LiveChatTabState extends State<LiveChatTab> {
  final _apiService = ChatApiService();
  final _actionsService = ClientActionsService();
  final _attachmentService = ChatAttachmentService();
  final _socketService = ChatSocketService();
  final _controller = TextEditingController();
  final _scrollController = ScrollController();

  final List<ChatMessage> _messages = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  String? _jwt;
  bool _otherIsTyping = false;
  bool _uploadingAttachment = false;
  bool _searching = false;
  final _searchController = TextEditingController();
  String _searchQuery = '';
  ChatMessage? _replyingTo;

  @override
  void initState() {
    super.initState();
    _init();
    _scrollController.addListener(_onScroll);
  }

  Future<void> _init() async {
    final c = widget.client;
    if (c.chatConversationId == null) {
      setState(() {
        _loading = false;
        _error = 'Chat isn\'t set up for this account yet. Contact highh.';
      });
      return;
    }

    try {
      // Gets a chat session without the app ever holding a chat_backend
      // password — getChatToken (a Cloud Function) reads the credential
      // server-side and hands back only a short-lived token.
      final session = await _actionsService.getChatToken();
      final jwt = session.token;
      _jwt = jwt;

      // Connect the socket immediately — don't wait for history to load
      // first. Both run concurrently, so the chat is "live" as soon as
      // possible instead of gating on a second round trip.
      _socketService.connect(jwt, c.chatUserId ?? '');
      _wireSocketListeners(c.chatConversationId!);

      // Only pull the most recent page up front — long conversations
      // shouldn't make the first open slower than a short one. Older
      // messages load on demand when scrolling up.
      final history = await _apiService.getHistory(
        c.chatConversationId!,
        jwt,
        c.chatUserId ?? '',
        limit: _pageSize,
      );

      if (!mounted) return;
      setState(() {
        _messages.addAll(history);
        _hasMore = history.length >= _pageSize;
        _loading = false;
      });
      _scrollToBottom();
      _socketService.markRead(c.chatConversationId!);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not connect to chat. Check your connection and try again.';
      });
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    // Within 200px of the top → fetch the next page back.
    if (_scrollController.position.pixels <= 200 &&
        !_loadingMore &&
        _hasMore &&
        !_loading) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    final c = widget.client;
    if (_jwt == null || c.chatConversationId == null || _messages.isEmpty) return;

    setState(() => _loadingMore = true);
    final earliestId = _messages.first.id;
    final previousExtent = _scrollController.position.maxScrollExtent;

    try {
      final older = await _apiService.getHistory(
        c.chatConversationId!,
        _jwt!,
        c.chatUserId ?? '',
        limit: _pageSize,
        before: earliestId,
      );
      if (!mounted) return;
      setState(() {
        _hasMore = older.length >= _pageSize;
        _messages.insertAll(0, older);
        _loadingMore = false;
      });
      // Keep the user's scroll position steady relative to the messages
      // they were already looking at, instead of jumping to the top.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          final newExtent = _scrollController.position.maxScrollExtent;
          _scrollController.jumpTo(newExtent - previousExtent);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _wireSocketListeners(String conversationId) {
    _socketService.messages.listen((msg) {
      if (msg.conversationId != conversationId) return;
      if (!mounted) return;
      setState(() {
        _otherIsTyping = false;
        final reconciled = reconcileIncomingMessage(_messages, msg);
        _messages
          ..clear()
          ..addAll(reconciled);
      });
      _scrollToBottom();
      _socketService.markRead(conversationId);
    });

    _socketService.typingStatus.listen((isTyping) {
      if (!mounted) return;
      setState(() => _otherIsTyping = isTyping);
    });

    _socketService.readReceipts.listen((messageId) {
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _messages.length; i++) {
          final m = _messages[i];
          if (m.isMine && (messageId == '*' || m.id == messageId)) {
            _messages[i] = m.copyWith(status: MessageStatus.read);
          }
        }
      });
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _socketService.stopTypingNow();

    final replyingTo = _replyingTo;
    if (replyingTo != null) {
      final quoted = replyingTo.reply?.text ?? replyingTo.displayText;
      final preview = quoted.length > 80 ? '${quoted.substring(0, 80)}...' : quoted;
      _sendContent(ChatReply(
        text: text,
        quotedPreview: preview,
        quotedWasMine: replyingTo.isMine,
      ).toContentString());
      setState(() => _replyingTo = null);
    } else {
      _sendContent(text);
    }
    _controller.clear();
  }

  void _setReplyTarget(ChatMessage message) {
    setState(() => _replyingTo = message);
  }

  void _cancelReply() {
    setState(() => _replyingTo = null);
  }

  /// Shared by both plain text and attachments — an attachment is just
  /// a message whose content happens to be ChatAttachment JSON, so it
  /// goes through the exact same optimistic-bubble + socket-send +
  /// reconciliation path as everything else.
  void _sendContent(String content) {
    if (_jwt == null || widget.client.chatConversationId == null) return;

    // Same ID goes on both the optimistic bubble and the wire — when the
    // server's ack/new-message event comes back with this ID, it replaces
    // the "sending" bubble in place instead of adding a second one.
    final clientMsgId = DateTime.now().microsecondsSinceEpoch.toString();

    setState(() {
      _messages.add(ChatMessage(
        id: clientMsgId,
        clientMsgId: clientMsgId,
        conversationId: widget.client.chatConversationId!,
        senderId: widget.client.chatUserId ?? '',
        content: content,
        createdAt: DateTime.now(),
        isMine: true,
        status: MessageStatus.sending,
      ));
    });
    _socketService.sendMessage(widget.client.chatConversationId!, content, clientMsgId: clientMsgId);
    _scrollToBottom();
  }

  void _showAttachMenu() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.surfaceDark : AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_outlined, color: AppColors.accent),
              title: const Text('Photo'),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickAndSendImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined, color: AppColors.accent),
              title: const Text('Document'),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickAndSendDocument();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndSendImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null) return;
    await _uploadAndSend(File(picked.path), picked.name, 'image/jpeg');
  }

  Future<void> _pickAndSendDocument() async {
    final result = await FilePicker.platform.pickFiles();
    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);
    final name = result.files.single.name;
    final mimeType = _guessMimeType(name);
    await _uploadAndSend(file, name, mimeType);
  }

  String _guessMimeType(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    const map = {
      'pdf': 'application/pdf',
      'doc': 'application/msword',
      'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls': 'application/vnd.ms-excel',
      'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'png': 'image/png',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'txt': 'text/plain',
      'zip': 'application/zip',
    };
    return map[ext] ?? 'application/octet-stream';
  }

  Future<void> _uploadAndSend(File file, String name, String mimeType) async {
    if (widget.client.chatConversationId == null) return;

    final sizeBytes = await file.length();
    if (sizeBytes > _maxAttachmentBytes) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File is too large — max 15 MB.')),
        );
      }
      return;
    }

    setState(() => _uploadingAttachment = true);
    try {
      final attachment = await _attachmentService.upload(
        file: file,
        conversationId: widget.client.chatConversationId!,
        fileName: name,
        mimeType: mimeType,
      );
      _sendContent(attachment.toContentString());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not upload — check your connection and try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAttachment = false);
    }
  }

  void _onTextChanged(String value) {
    if (widget.client.chatConversationId == null) return;
    if (value.trim().isEmpty) {
      _socketService.stopTypingNow();
    } else {
      _socketService.notifyTyping(widget.client.chatConversationId!);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _socketService.stopTypingNow();
    _socketService.dispose();
    _controller.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<ChatMessage> get _visibleMessages {
    if (_searchQuery.isEmpty) return _messages;
    final query = _searchQuery.toLowerCase();
    return _messages.where((m) => m.displayText.toLowerCase().contains(query)).toList();
  }

  String _dateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('MMMM d, yyyy').format(date);
  }

  Widget _buildBubbleContent(ChatMessage m, Color textColor) {
    final reply = m.reply;
    if (reply != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: (m.isMine ? Colors.white : AppColors.accent).withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
              border: Border(
                left: BorderSide(color: m.isMine ? Colors.white : AppColors.accent, width: 3),
              ),
            ),
            child: Text(
              reply.quotedPreview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: (m.isMine ? Colors.white : textColor).withOpacity(0.8),
              ),
            ),
          ),
          Text(
            reply.text,
            style: TextStyle(color: m.isMine ? Colors.white : textColor, fontSize: 14),
          ),
        ],
      );
    }

    final attachment = m.attachment;
    if (attachment == null) {
      return Text(
        m.content,
        style: TextStyle(color: m.isMine ? Colors.white : textColor, fontSize: 14),
      );
    }

    if (attachment.isImage) {
      return GestureDetector(
        onTap: () => _openFullScreenImage(attachment.url),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            attachment.url,
            width: 200,
            height: 200,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return const SizedBox(
                width: 200,
                height: 200,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              );
            },
            errorBuilder: (context, error, stack) => Container(
              width: 200,
              height: 200,
              alignment: Alignment.center,
              color: Colors.black12,
              child: const Icon(Icons.broken_image_outlined, color: AppColors.muted),
            ),
          ),
        ),
      );
    }

    // Non-image file — a tappable chip that opens/downloads via the
    // device's default handler for that file type.
    return InkWell(
      onTap: () => _openAttachment(attachment.url),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: (m.isMine ? Colors.white : AppColors.accent).withOpacity(0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_drive_file_outlined,
                size: 20, color: m.isMine ? Colors.white : textColor),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    attachment.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: m.isMine ? Colors.white : textColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    attachment.readableSize,
                    style: TextStyle(
                      color: m.isMine ? Colors.white70 : AppColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openAttachment(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _openFullScreenImage(String url) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, iconTheme: const IconThemeData(color: Colors.white)),
          body: Center(child: InteractiveViewer(child: Image.network(url))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.white : AppColors.black;

    if (_loading) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SkeletonChatBubble(),
          SkeletonChatBubble(alignRight: true),
          SkeletonChatBubble(),
          SkeletonChatBubble(),
          SkeletonChatBubble(alignRight: true),
        ],
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.chat_bubble_outline, color: AppColors.muted, size: 36),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  _init();
                },
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final displayMessages = _visibleMessages;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              if (_searching)
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: const InputDecoration(hintText: 'Search messages...'),
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  ),
                )
              else
                const Spacer(),
              IconButton(
                icon: Icon(_searching ? Icons.close : Icons.search, size: 20),
                onPressed: () {
                  setState(() {
                    _searching = !_searching;
                    if (!_searching) {
                      _searchQuery = '';
                      _searchController.clear();
                    }
                  });
                },
              ),
            ],
          ),
        ),
        if (_searching && _searchQuery.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${displayMessages.length} result${displayMessages.length == 1 ? '' : 's'}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
          ),
        if (_otherIsTyping && !_searching)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 16, top: 8),
              child: _TypingBubble(isDark: isDark),
            ),
          ),
        Expanded(
          child: displayMessages.isEmpty
              ? Center(
                  child: Text(
                    _searching ? 'No matching messages.' : 'No messages yet. Say hello.',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(16),
                  itemCount: displayMessages.length + (_loadingMore && !_searching ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (_loadingMore && !_searching && i == 0) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }
                    final offset = (_loadingMore && !_searching) ? 1 : 0;
                    final m = displayMessages[i - offset];
                    final listIndex = i - offset;
                    final showDateSeparator = listIndex == 0 ||
                        _dateLabel(displayMessages[listIndex - 1].createdAt) != _dateLabel(m.createdAt);

                    return RepaintBoundary(
                      child: Column(
                        children: [
                          if (showDateSeparator)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  _dateLabel(m.createdAt),
                                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                                ),
                              ),
                            ),
                          Align(
                            alignment: m.isMine ? Alignment.centerRight : Alignment.centerLeft,
                            child: GestureDetector(
                              onLongPress: () => _setReplyTarget(m),
                              child: Container(
                              constraints: BoxConstraints(
                                  maxWidth: MediaQuery.of(context).size.width * 0.72),
                              margin: const EdgeInsets.symmetric(vertical: 3),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: m.isMine
                                    ? AppColors.accent
                                    : (isDark ? AppColors.surfaceDark : AppColors.surfaceLight),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildBubbleContent(m, textColor),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        DateFormat('h:mm a').format(m.createdAt),
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: m.isMine ? Colors.white70 : AppColors.muted,
                                        ),
                                      ),
                                      if (m.isMine) ...[
                                        const SizedBox(width: 4),
                                        Icon(
                                          m.status == MessageStatus.sending
                                              ? Icons.access_time
                                              : m.status == MessageStatus.read
                                                  ? Icons.done_all
                                                  : Icons.done,
                                          size: 13,
                                          color: m.status == MessageStatus.read
                                              ? Colors.lightBlueAccent
                                              : Colors.white70,
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (_replyingTo != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Container(width: 3, height: 28, color: AppColors.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Replying to: ${_replyingTo!.displayText}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: _cancelReply,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                IconButton(
                  onPressed: _uploadingAttachment ? null : _showAttachMenu,
                  icon: _uploadingAttachment
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.attach_file, size: 20),
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: const InputDecoration(hintText: 'Message highh...'),
                    textInputAction: TextInputAction.send,
                    onChanged: _onTextChanged,
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _send,
                  icon: const Icon(Icons.send, size: 18),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Three animated dots, WhatsApp-style "typing..." bubble.
class _TypingBubble extends StatefulWidget {
  final bool isDark;

  const _TypingBubble({required this.isDark});

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: widget.isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (i) {
              final t = (_controller.value + i * 0.2) % 1.0;
              final scale = 0.6 + 0.4 * (1 - (t - 0.5).abs() * 2).clamp(0.0, 1.0).toDouble();
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Transform.scale(
                  scale: scale,
                  child: const CircleAvatar(radius: 3, backgroundColor: AppColors.muted),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
