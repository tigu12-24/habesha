import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../services/socket_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:video_player/video_player.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:audioplayers/audioplayers.dart' as ap;

import '../../models/message.dart' as models;
import '../../services/api_service.dart';
import '../call_screen.dart';
import 'call_handlers.dart';
import 'file_handling.dart';
import 'message_actions.dart';
import 'widgets.dart';

class ChatScreen extends StatefulWidget {
  final String currentUser;
  final String otherUser;
  final String jwtToken;
  final SocketService socketService; // Assuming you have this service

  const ChatScreen({
    super.key,
    required this.currentUser,
    required this.otherUser,
    required this.jwtToken,
    required this.socketService,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _editController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  List<models.Message> messages = [];
  Set<int> selectedMessageIndices = {};
  bool isSelecting = false;
  bool _showEmojiPicker = false;

  // Delivery status tracking (IDs or clientIds marked as delivered)
  final Set<String> _deliveredSet = <String>{};

  Offset? _popupPosition;
  String? _editingMessageId;

  List<PlatformFile> _selectedFiles = [];

  Timer? _undoTimer;
  List<models.Message> _recentlyDeletedMessages = [];

  bool _isCallScreenOpen = false;

  // Presence & typing state
  bool _otherOnline = false;
  DateTime? _otherLastSeen;
  bool _isOtherTyping = false;
  Timer? _typingTimeout;
  Timer? _selfTypingDebounce;

  // Pagination state
  bool _isInitialLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _connectToSocket();
    print('[INIT] setup listeners and initial fetch');

    // Scroll listener for pagination (load older when reaching top)
    _scrollController.addListener(_onScroll);

    // Typing emitter: debounce on local text changes
    _controller.addListener(_onTextChanged);

    // Initial presence fetch
    _fetchPresence();

    // Initial messages
    _loadInitialMessages();

  }

  @override
  void dispose() {
    _controller.dispose();
    _editController.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    _undoTimer?.cancel();
    _typingTimeout?.cancel();
    _selfTypingDebounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _controller.removeListener(_onTextChanged);
    super.dispose();
  }
Future<void> _loadInitialMessages() async {
  if (_isInitialLoading) return;
  setState(() => _isInitialLoading = true);
  try {
    final loaded = await ApiService.getMessages(
      user1: widget.currentUser,
      user2: widget.otherUser,
      currentUser: widget.currentUser,
      token: widget.jwtToken,
      limit: 30,
    );
    if (!mounted) return;
    setState(() {
      messages = loaded.where((m) => !m.deleted).toList()
        ..sort((a, b) => DateTime.parse(a.timestamp).compareTo(DateTime.parse(b.timestamp)));
      _hasMore = loaded.length >= 30;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToBottomSmooth();
    });
    _markMessagesAsRead();
  } catch (e) {
    print('❌ Initial load error: $e');
  } finally {
    if (mounted) setState(() => _isInitialLoading = false);
  }
}

Future<void> _loadOlderMessages() async {
  if (_isLoadingMore || !_hasMore || messages.isEmpty) return;
  setState(() => _isLoadingMore = true);
  try {
    final oldest = DateTime.tryParse(messages.first.timestamp);
    final loaded = await ApiService.getMessages(
      user1: widget.currentUser,
      user2: widget.otherUser,
      currentUser: widget.currentUser,
      token: widget.jwtToken,
      limit: 30,
      before: oldest,
    );
    if (!mounted) return;
    if (loaded.isEmpty) {
      setState(() => _hasMore = false);
    } else {
      setState(() {
        final newOnes = loaded.where((m) => !m.deleted).toList();
        messages = [...newOnes, ...messages];
        messages.sort((a, b) => DateTime.parse(a.timestamp).compareTo(DateTime.parse(b.timestamp)));
        _hasMore = loaded.length >= 30;
      });
    }
  } catch (e) {
    print('❌ Load older error: $e');
  } finally {
    if (mounted) setState(() => _isLoadingMore = false);
  }
}

  // Scroll listener
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels <= _scrollController.position.minScrollExtent + 24) {
      _loadOlderMessages();
    }
  }

  // Compose current private room id
  String _currentRoomId() {
    return widget.currentUser.compareTo(widget.otherUser) < 0
        ? '${widget.currentUser}_${widget.otherUser}'
        : '${widget.otherUser}_${widget.currentUser}';
  }

  // Local typing -> emit typing, debounce stop
  void _onTextChanged() {
    final text = _controller.text;
    if (text.isNotEmpty) {
      widget.socketService.startTyping(
        to: widget.otherUser,
        isGroup: false,
        roomId: _currentRoomId(),
      );
      _selfTypingDebounce?.cancel();
      _selfTypingDebounce = Timer(const Duration(seconds: 4), _emitStopTyping);
    } else {
      _emitStopTyping();
    }
  }

  void _emitStopTyping() {
    widget.socketService.stopTyping(
      to: widget.otherUser,
      isGroup: false,
      roomId: _currentRoomId(),
    );
  }

  // Mark messages as read via REST (backend will propagate receipts)
  Future<void> _markMessagesAsRead() async {
    try {
      final url = Uri.parse('http://localhost:4000/messages/mark-read');
      await http.put(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${widget.jwtToken}',
        },
        body: jsonEncode({
          'user': widget.currentUser,
          'otherUser': widget.otherUser,
        }),
      );
    } catch (e) {
      debugPrint('mark-read failed: $e');
    }
  }

  // Presence fetch via ApiService
  Future<void> _fetchPresence() async {
    try {
      final pres = await ApiService.getPresence(userIds: [widget.otherUser], token: widget.jwtToken);
      final data = pres[widget.otherUser];
      if (data is Map) {
        setState(() {
          _otherOnline = data['online'] == true;
          final ls = data['lastSeen'];
          _otherLastSeen = (ls is int)
              ? DateTime.fromMillisecondsSinceEpoch(ls)
              : (ls is String ? DateTime.tryParse(ls) : null);
        });
      }
    } catch (e) {
      print('Presence fetch error: $e');
    }
  }

  String _formatLastSeen(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

bool _socketInitialized = false;

void _connectToSocket() async {
  if (_socketInitialized) return; // prevent reinitializing
  _socketInitialized = true;

  print('Registering listeners for user: ${widget.currentUser}');

  await widget.socketService.connect(userId: widget.currentUser);

  final roomId = widget.currentUser.compareTo(widget.otherUser) < 0
      ? '${widget.currentUser}_${widget.otherUser}'
      : '${widget.otherUser}_${widget.currentUser}';

  widget.socketService.joinRoom(roomId);

widget.socketService.onMessageReceived((msg) {
  print('[SOCKET] receive_message event: ${msg.content}');
  print('📥 Received message id: ${msg.id}, clientId: ${msg.clientId}');

  if (!mounted) return;

  final isDuplicate = messages.any((m) =>
    (msg.clientId!.isNotEmpty && m.clientId == msg.clientId) ||
    (msg.id.isNotEmpty && m.id == msg.id)
  );

  if (isDuplicate) {
    print('🔁 Duplicate message ignored: ${msg.content}');
    return;
  }

  setState(() {
    messages = List.from(messages)
      ..add(msg)
      ..sort((a, b) {
        final aTime = DateTime.tryParse(a.timestamp) ?? DateTime(0);
        final bTime = DateTime.tryParse(b.timestamp) ?? DateTime(0);
        return aTime.compareTo(bTime);
      });
  });

  _scrollToBottomSmooth();
    _markMessagesAsRead();
  });

  // Typing indicators
  widget.socketService.onTyping((data) {
    if (data['from'] == widget.otherUser) {
      setState(() => _isOtherTyping = true);
      _typingTimeout?.cancel();
      _typingTimeout = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _isOtherTyping = false);
      });
    }
  });
  widget.socketService.onStopTyping((data) {
    if (data['from'] == widget.otherUser) {
      if (mounted) setState(() => _isOtherTyping = false);
    }
  });

  // Presence updates
  widget.socketService.onPresenceUpdate((data) {
    if (data['userId'] == widget.otherUser) {
      setState(() {
        _otherOnline = data['online'] == true;
        final ls = data['lastSeen'];
        _otherLastSeen = (ls is int)
            ? DateTime.fromMillisecondsSinceEpoch(ls)
            : (ls is String ? DateTime.tryParse(ls) : null);
      });
    }
  });

  // Read receipts (bulk)
  widget.socketService.onMessagesRead((data) {
    final reader = data['reader']?.toString();
    final ids = (data['messageIds'] is List)
        ? List<String>.from((data['messageIds'] as List).map((e) => e.toString()))
        : <String>[];
    if (reader == widget.otherUser && ids.isNotEmpty) {
      setState(() {
        messages = messages.map((m) {
          if (ids.contains(m.id)) {
            final rb = {...m.readBy, reader!}.toList();
            return m.copyWith(readBy: rb);
          }
          return m;
        }).toList();
      });
    }
  });

  // Read receipt (single)
  widget.socketService.onMessageRead((data) {
    if (!mounted) return;
    final String reader = data['reader'];
    final List<String> messageIds = List<String>.from(data['messageIds'] ?? []);

    setState(() {
      for (var msgId in messageIds) {
        final msgIndex = messages.indexWhere((m) => m.id == msgId);
        if (msgIndex != -1) {
          messages[msgIndex].readBy.add(reader);
        }
      }
    });
  });

  // Delivery receipt (sent to sender when receiver is online)
  widget.socketService.onMessageDelivered((data) {
    final to = data['to']?.toString();
    final id = data['messageId']?.toString();
    final clientId = data['clientId']?.toString();
    // Ensure it's for this chat (we are sender, 'to' should be other user)
    if (to == widget.otherUser) {
      setState(() {
        if (id != null && id.isNotEmpty) _deliveredSet.add(id);
        if (clientId != null && clientId.isNotEmpty) _deliveredSet.add(clientId);
      });
    }
  });

  widget.socketService.onMessageEdited((data) {
    if (!mounted) return;
    final String messageId = data['messageId'];
    final String newContent = data['newContent'];

    final messageIndex = messages.indexWhere((msg) => msg.id == messageId);
    if (messageIndex != -1) {
      setState(() {
        messages[messageIndex] = messages[messageIndex].copyWith(
          content: newContent,
          edited: true,
        );
      });
    }
  });

  // Deletions: for me (remove locally only for this user)
  widget.socketService.onMessagesDeletedForMe((ids) {
    if (!mounted) return;
    setState(() {
      messages.removeWhere((m) => ids.contains(m.id));
    });
  });

  // Deletions: for everyone (mark as deleted and sanitize)
  widget.socketService.onMessagesDeletedForEveryone((ids) {
    if (!mounted) return;
    setState(() {
      messages = messages
          .map((m) => ids.contains(m.id)
              ? m.copyWith(
                  deleted: true,
                  content: 'This message was deleted',
                  fileUrl: '',
                  emojis: [],
                )
              : m)
          .toList();
    });
  });

  widget.socketService.onIncomingCall((data) {
    print('[SOCKET] incoming_call event received in ChatScreen: $data');

    if (!mounted || _isCallScreenOpen) return;

    final String callerId = data['callerId'];
    final String callerName = data['callerName'] ?? callerId; // Fallback to ID
    final bool voiceOnly = data['voiceOnly'] ?? true;
    final String callId = data['callId'];

    if (callerId != widget.otherUser) {
      print('Incoming call from $callerId, but current chat is with ${widget.otherUser}. Ignoring.');
      return;
    }

    setState(() {
      _isCallScreenOpen = true;
    });

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CallScreen(
          selfId: widget.currentUser,
          peerId: callerId,
          isCaller: false, // This is an incoming call
          voiceOnly: voiceOnly,
          callerName: callerName,
          callId: callId,
          socketService: widget.socketService,
          onCallScreenClosed: () {
            setState(() {
              _isCallScreenOpen = false;
            });
            _connectToSocket();
          },
        ),
      ),
    ).then((_) {
      setState(() {
        _isCallScreenOpen = false;
      });
    });
  });

  // Reactions updates
  widget.socketService.onReactionsUpdated((data) {
    if (!mounted) return;
    try {
      final String messageId = data['messageId']?.toString() ?? '';
      final List<dynamic> list = (data['reactions'] as List?) ?? [];
      final List<Map<String, String>> reactions = list.map<Map<String, String>>((e) {
        if (e is Map) {
          final m = Map<String, dynamic>.from(e);
          return {
            'user': m['user']?.toString() ?? '',
            'emoji': m['emoji']?.toString() ?? '',
          };
        }
        return {'user': '', 'emoji': ''};
      }).where((m) => m['user']!.isNotEmpty && m['emoji']!.isNotEmpty).toList();

      setState(() {
        final idx = messages.indexWhere((m) => m.id == messageId);
        if (idx != -1) {
          messages[idx] = messages[idx].copyWith(reactions: reactions);
        }
      });
    } catch (e) {
      debugPrint('Error applying reactions update: $e');
    }
  });
}

  Future<void> uploadAndSendFile(PlatformFile file) async {
  final tempId = DateTime.now().millisecondsSinceEpoch.toString();

  final tempMessage = models.Message(
    id: tempId,
    sender: widget.currentUser,
    receiver: widget.otherUser,
    content: '',
    clientId: tempId,
    timestamp: DateTime.now().toIso8601String(),
    isGroup: false,
    emojis: [],
    fileUrl: kIsWeb ? '' : (file.path ?? ''),
    readBy: [widget.currentUser],
  );

  setState(() {
    messages.add(tempMessage);
    messages.sort((a, b) => DateTime.parse(a.timestamp).compareTo(DateTime.parse(b.timestamp)));
  });
  _scrollToBottomSmooth();

  final fileUrl = await uploadFileToServer(file);

  if (fileUrl != null) {
    _sendMessage('', fileUrl: fileUrl); // Actual sending with server-assigned data
  } else {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Failed to upload file')),
    );
    setState(() {
      messages.removeWhere((m) => m.clientId == tempId);
    });
  }

  setState(() {
    _selectedFiles.remove(file);
  });
}

  void _handleSend() async {
    final text = _controller.text.trim();

    if (_selectedFiles.isNotEmpty) {
      for (final file in _selectedFiles) {
        await uploadAndSendFile(file);
      }
      if (text.isNotEmpty) {
        _sendMessage(text);
      }
      setState(() {
        _selectedFiles.clear();
        _controller.clear();
      });
    } else if (text.isNotEmpty) {
      _sendMessage(text);
      _controller.clear();
      _emitStopTyping();
    }
  }

  void _scrollToBottomSmooth() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _editMessage(String messageId, String newText) async {
    final messageIndex = messages.indexWhere((msg) => msg.id == messageId);
    if (messageIndex == -1) return;

    setState(() {
      messages[messageIndex] =
          messages[messageIndex].copyWith(content: newText, edited: true);
    });

    try {
      final url = Uri.parse('http://localhost:4000/messages/$messageId');
      final response = await http.put(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${widget.jwtToken}',
        },
        body: jsonEncode({'content': newText, 'edited': true}),
      );
      if (response.statusCode == 200) {
        print('Message edited successfully on backend');
      } else {
        print('Failed to edit message on backend: ${response.body}');
      }
    } catch (e) {
      print('Error editing message: $e');
    }
  }

  void _sendMessage(String content, {String fileUrl = ''}) {
    if (content.trim().isEmpty && fileUrl.isEmpty) return;

    final roomId = widget.currentUser.compareTo(widget.otherUser) < 0
        ? '${widget.currentUser}_${widget.otherUser}'
        : '${widget.otherUser}_${widget.currentUser}';

    final tempClientId = UniqueKey().toString();

    // Create local optimistic message
    final localMessage = models.Message(
      id: '', // Will be filled by server
      clientId: tempClientId,
      sender: widget.currentUser,
      receiver: widget.otherUser,
      content: content,
      timestamp: DateTime.now().toIso8601String(),
      isGroup: false,
      fileUrl: fileUrl,
      emojis: [],

      readBy: [widget.currentUser],
    );

    setState(() {
      messages.add(localMessage);
      messages.sort((a, b) =>
          DateTime.parse(a.timestamp).compareTo(DateTime.parse(b.timestamp)));
    });

    _scrollToBottomSmooth();

    // Send to server
    widget.socketService.sendMessage({
      'clientId': tempClientId,
      'roomId': roomId,
      'sender': widget.currentUser,
      'receiver': widget.otherUser,
      'content': content,
      'fileUrl': fileUrl,
      'timestamp': localMessage.timestamp,
    });
    _emitStopTyping();
  }

  String _formatDuration(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$secs';
  }

  Widget _buildReactionsSection(models.Message msg) {
    // Aggregate counts per emoji
    final Map<String, int> counts = {};
    for (final r in msg.reactions) {
      final e = r['emoji'] ?? '';
      if (e.isEmpty) continue;
      counts[e] = (counts[e] ?? 0) + 1;
    }

    final chips = counts.entries.map((entry) {
      return Container(
        margin: const EdgeInsets.only(right: 4, top: 2),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.black12,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text('${entry.key} ${entry.value}', style: const TextStyle(fontSize: 12)),
      );
    }).toList();

    // Quick reaction buttons
    final quick = ['👍', '❤️', '😂'];
    final currentUser = widget.currentUser;
    final selfReaction = msg.reactions.firstWhere(
      (r) => r['user'] == currentUser,
      orElse: () => {'user': '', 'emoji': ''},
    );

    final quickButtons = quick.map((e) {
      final hasSame = selfReaction['emoji'] == e;
      return InkWell(
        onTap: () {
          if (msg.id.isEmpty) return; // need server id for reactions
          if (hasSame) {
            widget.socketService.removeReaction(messageId: msg.id, user: currentUser);
          } else {
            widget.socketService.addReaction(messageId: msg.id, user: currentUser, emoji: e);
          }
        },
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: hasSame ? Colors.blue.withOpacity(0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(e, style: const TextStyle(fontSize: 14)),
        ),
      );
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chips.isNotEmpty) Wrap(children: chips),
        Row(children: quickButtons),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    List<models.Message> filteredMessages =
        messages.where((msg) => !msg.deleted).toList();

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const CircleAvatar(child: Icon(Icons.person)),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.otherUser,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  _isOtherTyping
                      ? 'typing...'
                      : (_otherOnline
                          ? 'Online'
                          : (_otherLastSeen != null
                              ? 'last seen ${_formatLastSeen(_otherLastSeen!)}'
                              : 'last seen unknown')),
                  style: TextStyle(
                    fontSize: 12,
                    color: _isOtherTyping
                        ? Colors.green[700]
                        : Colors.white70,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: isSelecting
            ? [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    setState(() {
                      isSelecting = false;
                      selectedMessageIndices.clear();
                    });
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () async {
                    final selectedIds = selectedMessageIndices
                        .map((index) => filteredMessages[index].id)
                        .where((id) => id.length == 24 && RegExp(r'^[a-f\d]{24}$').hasMatch(id))
                        .toList();
                    if (selectedIds.isEmpty) return;

                    final mode = await showModalBottomSheet<String>(
                      context: context,
                      builder: (ctx) {
                        return SafeArea(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                leading: const Icon(Icons.visibility_off),
                                title: const Text('Delete for me'),
                                onTap: () => Navigator.of(ctx).pop('for_me'),
                              ),
                              ListTile(
                                leading: const Icon(Icons.delete_forever, color: Colors.red),
                                title: const Text('Delete for everyone', style: TextStyle(color: Colors.red)),
                                onTap: () => Navigator.of(ctx).pop('for_everyone'),
                              ),
                            ],
                          ),
                        );
                      },
                    );

                    if (mode == 'for_me') {
                      // Optimistic remove locally
                      setState(() {
                        messages.removeWhere((m) => selectedIds.contains(m.id));
                        isSelecting = false;
                        selectedMessageIndices.clear();
                      });
                      await deleteMessagesUnified(selectedIds, widget.jwtToken, 'for_me');
                    } else if (mode == 'for_everyone') {
                      await deleteMessagesWithUndo(
                        context,
                        selectedIds,
                        messages,
                        (updated) {
                          setState(() {
                            messages = updated;
                          });
                        },
                        (confirmedIds) async {
                          await deleteMessagesUnified(confirmedIds, widget.jwtToken, 'for_everyone');
                          setState(() {
                            messages.removeWhere((msg) => confirmedIds.contains(msg.id));
                          });
                        },
                      );
                      setState(() {
                        isSelecting = false;
                        selectedMessageIndices.clear();
                      });
                    }
                  },
                ),
              ]
            : [
                IconButton(
                  icon: const Icon(Icons.call, color: Colors.green),
                  tooltip: 'Voice Call',
                  onPressed: () => onVoiceCallPressed(context, widget, _isCallScreenOpen, () {
                    setState(() {
                      _isCallScreenOpen = false;
                    });
                    _connectToSocket();
                  }),
                ),
                IconButton(
                  icon: const Icon(Icons.videocam, color: Colors.blue),
                  tooltip: 'Video Call',
                  onPressed: () => onVideoCallPressed(context, widget, _isCallScreenOpen, () {
                    setState(() {
                      _isCallScreenOpen = false;
                    });
                    _connectToSocket();
                  }),
                ),
              ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  itemCount: filteredMessages.length + (_isLoadingMore ? 1 : 0),
                  padding:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                  itemBuilder: (context, index) {
                    if (_isLoadingMore && index == 0) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8.0),
                        child: Center(child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                      );
                    }
                    final adjIndex = _isLoadingMore ? index - 1 : index;
                    final msg = filteredMessages[adjIndex];
                    final isMe = msg.sender == widget.currentUser;

                    return GestureDetector(
                      onLongPressStart: (details) {
                        setState(() {
                          isSelecting = true;
                          selectedMessageIndices = {index};
                          _popupPosition = details.globalPosition;
                        });
                      },
                      onTap: () {
                        if (!isSelecting) return;
                        setState(() {
                          if (selectedMessageIndices.contains(index)) {
                            selectedMessageIndices.remove(index);
                            if (selectedMessageIndices.isEmpty) {
                              isSelecting = false;
                              _popupPosition = null;
                            }
                          } else {
                            selectedMessageIndices.add(index);
                          }
                        });
                      },
                      child: Container(
                        color: selectedMessageIndices.contains(index)
                            ? Colors.blue.withOpacity(0.2)
                            : Colors.transparent,
                        child: Row(
                          mainAxisAlignment: isMe
                              ? MainAxisAlignment.end
                              : MainAxisAlignment.start,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.all(12),
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.of(context).size.width * 0.7,
                              ),
                              decoration: BoxDecoration(
                                color: selectedMessageIndices.contains(index)
                                    ? Colors.lightBlueAccent.withOpacity(0.5)
                                    : (isMe
                                        ? Colors.blue[200]
                                        : Colors.grey[300]),
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(12),
                                  topRight: const Radius.circular(12),
                                  bottomLeft: isMe
                                      ? const Radius.circular(12)
                                      : Radius.zero,
                                  bottomRight: isMe
                                      ? Radius.zero
                                      : const Radius.circular(12),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  buildMessageContent(
                                      msg, _editingMessageId, _editController,
                                      onEditCancel: () {
                                    setState(() {
                                      _editingMessageId = null;
                                      _editController.clear();
                                    });
                                  }, onEditSave: (newText) async {
                                    if (newText.trim().isNotEmpty) {
                                      await _editMessage(msg.id, newText.trim());
                                      setState(() {
                                        _editingMessageId = null;
                                        _editController.clear();
                                      });
                                    }
                                  },
                                  getMessageById: (id) {
                                    try {
                                      return messages.firstWhere((m) => m.id == id);
                                    } catch (e) {
                                      return null;
                                    }
                                  }),
                                  if (isMe)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: _readStatusIcon(msg, widget.otherUser),
                                    ),
                                  const SizedBox(height: 4),
                                  _buildReactionsSection(msg),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              chatInputField(
                controller: _controller,
                focusNode: _focusNode,
                onSend: _handleSend,
                showEmojiPicker: _showEmojiPicker,
                onEmojiToggle: () {
                  FocusScope.of(context).unfocus();
                  setState(() {
                    _showEmojiPicker = !_showEmojiPicker;
                  });
                },
                selectedFiles: _selectedFiles,
                onRemoveFile: (index) {
                  setState(() {
                    _selectedFiles.removeAt(index);
                  });
                },
                pickFiles: () async {
                  final files = await pickFiles();
                  if (files != null && files.isNotEmpty) {
                    setState(() {
                      _selectedFiles.addAll(files);
                    });
                    FocusScope.of(context).requestFocus(_focusNode);
                  }
                },
              ),
            ],
          ),
          if (isSelecting &&
              selectedMessageIndices.length == 1 &&
              _popupPosition != null)
            buildPopupMenu(
              messages[selectedMessageIndices.first],
              position: _popupPosition!,
              onCopy: (msg) {
                Clipboard.setData(ClipboardData(text: msg.content));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Message copied')));
                _dismissPopup();
              },
              onEdit: (msg) {
                setState(() {
                  _editingMessageId = msg.id;
                  _editController.text = msg.content;
                  _dismissPopup();
                });
              },
              onDismiss: _dismissPopup,
            ),
        ],
      ),
    );
  }

  Widget _readStatusIcon(models.Message msg, String otherUser) {
    if (!msg.sender.contains(widget.currentUser)) return const SizedBox.shrink();
    // Read -> double check colored
    if (msg.readBy.contains(otherUser)) {
      return const Icon(Icons.done_all, size: 16, color: Colors.blueAccent);
    }
    // Delivered (but not read) -> double check grey
    final key = (msg.id.isNotEmpty ? msg.id : (msg.clientId ?? ''));
    if (key.isNotEmpty && _deliveredSet.contains(key)) {
      return const Icon(Icons.done_all, size: 16, color: Colors.grey);
    }
    // Sent only -> single check grey
    return const Icon(Icons.done, size: 16, color: Colors.grey);
  }

  void _dismissPopup() {
    setState(() {
      isSelecting = false;
      selectedMessageIndices.clear();
      _popupPosition = null;
    });
  }
}
