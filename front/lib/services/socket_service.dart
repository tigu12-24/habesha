import 'package:flutter/material.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'dart:async';
import '../models/message.dart' as models;
import '../screens/call_screen.dart';

class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  IO.Socket? _socket;
  String? _selfId;
  Timer? _heartbeatTimer;

  IO.Socket get socket {
    if (_socket == null) {
      throw Exception('Socket not initialized. Call connect() first.');
    }
    return _socket!;
  }

  bool _isPrivateListenerSet = false;
  bool _isGroupListenerSet = false;
  bool _isCallListenerSet = false;
  bool _isCallSignalListenerSet = false;
  bool _isEndCallListenerSet = false;
  bool _isDeletedForMeListenerSet = false;
  bool _isDeletedForEveryoneListenerSet = false;
  bool _isReactionsListenerSet = false;

  void onMessagesDeletedForMe(Function(List<String>) callback) {
    if (!_isDeletedForMeListenerSet && _socket != null) {
      _socket!.on('messages_deleted_for_me', (data) {
        try {
          if (data is Map && data['messageIds'] is List) {
            final ids = List<String>.from(data['messageIds'].map((e) => e.toString()));
            print('🗑️ messages_deleted_for_me received: $ids');
            callback(ids);
          }
        } catch (e) {
          print('Error handling messages_deleted_for_me: $e');
        }
      });
      _isDeletedForMeListenerSet = true;
    }
  }

  // -------------------
  // Reactions
  // -------------------
  void addReaction({required String messageId, required String user, required String emoji}) {
    if (_socket != null && _socket!.connected) {
      _socket!.emit('add_reaction', {
        'messageId': messageId,
        'user': user,
        'emoji': emoji,
      });
    }
  }

  void removeReaction({required String messageId, required String user}) {
    if (_socket != null && _socket!.connected) {
      _socket!.emit('remove_reaction', {
        'messageId': messageId,
        'user': user,
      });
    }
  }

  void onReactionsUpdated(void Function(Map<String, dynamic>) callback) {
    if (!_isReactionsListenerSet && _socket != null) {
      _socket!.on('message_reactions_updated', (data) {
        try {
          if (data is Map) {
            final map = Map<String, dynamic>.from(data);
            callback(map);
          }
        } catch (e) {
          print('Error handling message_reactions_updated: $e');
        }
      });
      _isReactionsListenerSet = true;
    }
  }

  void onMessagesDeletedForEveryone(Function(List<String>) callback) {
    if (!_isDeletedForEveryoneListenerSet && _socket != null) {
      _socket!.on('messages_deleted_for_everyone', (data) {
        try {
          if (data is Map && data['messageIds'] is List) {
            final ids = List<String>.from(data['messageIds'].map((e) => e.toString()));
            print('🗑️ messages_deleted_for_everyone received: $ids');
            callback(ids);
          }
        } catch (e) {
          print('Error handling messages_deleted_for_everyone: $e');
        }
      });
      _isDeletedForEveryoneListenerSet = true;
    }
  }
  Future<void> connect({required String userId}) async {
    print('SocketService instance hash (connect): ${identityHashCode(this)}');

    // If connecting for a different user, or if the socket is disconnected, force a new connection.
    final completer = Completer<void>();

    if (_selfId != userId || _socket == null || !_socket!.connected) {
      print('🔌 Forcing new connection for user: $userId');
      
      // Disconnect and dispose the old socket if it exists
      _socket?.dispose();
      
      _selfId = userId;
      resetListeners();

      _socket = IO.io('http://localhost:4000', <String, dynamic>{
        'transports': ['websocket'],
        'autoConnect': false,
      });
    } else {
      print('🔁 Socket already connected and active for user: $userId');
      return; // Already connected for the same user
    }

    _socket!.onConnect((_) {
      print('✅ Connected to the socket server');
      if (_selfId != null) {
        print('[SOCKET] Emitting register_user: $_selfId');
        _socket!.emit('register_user', _selfId);
        // Presence join to mark online
        _socket!.emit('join', _selfId);
        // Start presence heartbeat
        _startHeartbeat();
      }
      completer.complete();
    });

    _socket!.onDisconnect((_) {
      print('🔌 Disconnected from the socket server');
      _stopHeartbeat();
    });

    _socket!.onConnectError((data) => print('❌ Connect Error: $data'));
    _socket!.onError((data) => print('❌ General Error: $data'));

    _socket!.connect();

    return completer.future;
  }

  void disconnect() {
    if (_socket != null && _socket!.connected) {
      _socket!.disconnect();
    }
    _stopHeartbeat();
  }

  // -------------------
  // Private chat
  // -------------------

  void registerUser(String username) {
    print('🧑‍💻 Registering user: $username');
    _socket?.emit('join_room', username);
  }

  void joinRoom(String roomId) {
    if (_socket == null) {
      print('❌ Socket not initialized.');
      return;
    }

    _socket!.off('connect');

    if (_socket!.connected) {
      _socket!.emit('join_room', roomId);
      print('✅ Immediately joined room: $roomId');
    } else {
      _socket!.on('connect', (_) {
        print('🔁 Socket connected later. Now joining room: $roomId');
        _socket!.emit('join_room', roomId);
      });

      if (!_socket!.connected && !_socket!.active) {
        print('⚙️ Connecting socket...');
        _socket!.connect();
      }
    }
  }

  void onMessagesRead(Function(Map<String, dynamic>) callback) {
    _socket?.off('messages_read');
    _socket?.on('messages_read', (data) {
      print('📩 messages_read event received: $data');
      if (data is Map<String, dynamic>) {
        callback(data);
      } else if (data is Map) {
        // Some dart:io socket.io versions may not cast perfectly
        callback(Map<String, dynamic>.from(data));
      }
    });
  }

  void onMessageRead(Function(Map<String, dynamic>) callback) {
    _socket?.off('message_read');
    _socket?.on('message_read', (data) {
      print('📩 message_read event received: $data');
      if (data is Map<String, dynamic>) {
        callback(data);
      } else if (data is Map) {
        callback(Map<String, dynamic>.from(data));
      }
    });
  }

  void onMessageEdited(Function(Map<String, dynamic>) callback) {
    _socket?.off('message_edited');
    _socket?.on('message_edited', (data) {
      print('✍️ message_edited event received: $data');
      if (data is Map<String, dynamic>) {
        callback(data);
      } else if (data is Map) {
        callback(Map<String, dynamic>.from(data));
      }
    });
  }

  void onMessageDelivered(Function(Map<String, dynamic>) callback) {
    _socket?.off('message_delivered');
    _socket?.on('message_delivered', (data) {
      print('📫 message_delivered event received: $data');
      if (data is Map<String, dynamic>) {
        callback(data);
      } else if (data is Map) {
        callback(Map<String, dynamic>.from(data));
      }
    });
  }

  void sendMessage(Map<String, dynamic> messageData) {
    if (_socket != null && _socket!.connected) {
      print('📤 Sending private message: $messageData');
      _socket!.emit('send_message', messageData);
    } else {
      print('❌ Socket not connected');
    }
  }

  void onMessageReceived(Function(models.Message) callback) {
    if (_socket != null) {
      _socket!.off('receive_message');
      _socket!.on('receive_message', (data) {
        print('📨 Private message received: $data');
        final msg = _processRawMessage(data);
        callback(msg);
      });
    }
  }

  // -------------------
  // Group chat
  // -------------------

  void joinGroups(List<String> groupIds) {
    if (_socket != null) {
      print('👥 Joining groups: $groupIds');
      _socket!.emit('join_group', groupIds);
    }
  }

  void sendGroupMessage(Map<String, dynamic> messageData) {
    if (_socket != null && _socket!.connected) {
      print('📤 Sending group message: $messageData');
      _socket!.emit('send_group_message', messageData);
    } else {
      print('❌ Socket not connected');
    }
  }

  void onGroupMessageReceived(Function(models.Message) callback) {
    if (!_isGroupListenerSet && _socket != null) {
      _socket!.on('group_message', (data) {
        print('📨 Group message received: $data');
        final msg = _processRawMessage(data);
        callback(msg);
      });
      _isGroupListenerSet = true;
    }
  }

  // -------------------
  // Typing indicators & Presence
  // -------------------

  void startTyping({String? to, bool isGroup = false, String? roomId}) {
    final payload = {
      'from': _selfId,
      'to': to,
      'isGroup': isGroup,
      'roomId': roomId,
    }..removeWhere((k, v) => v == null);
    _socket?.emit('typing', payload);
  }

  void stopTyping({String? to, bool isGroup = false, String? roomId}) {
    final payload = {
      'from': _selfId,
      'to': to,
      'isGroup': isGroup,
      'roomId': roomId,
    }..removeWhere((k, v) => v == null);
    _socket?.emit('stop_typing', payload);
  }

  void onTyping(void Function(Map<String, dynamic>) handler) {
    _socket?.off('typing');
    _socket?.on('typing', (data) {
      if (data is Map) handler(Map<String, dynamic>.from(data));
    });
  }

  void onStopTyping(void Function(Map<String, dynamic>) handler) {
    _socket?.off('stop_typing');
    _socket?.on('stop_typing', (data) {
      if (data is Map) handler(Map<String, dynamic>.from(data));
    });
  }

  void onPresenceUpdate(void Function(Map<String, dynamic>) handler) {
    _socket?.off('presence_update');
    _socket?.on('presence_update', (data) {
      if (data is Map) handler(Map<String, dynamic>.from(data));
    });
  }

  // -------------------
  // Call signaling
  // -------------------

  void onCallMade(Function(Map<String, dynamic>) handler) {
    if (!_isCallListenerSet && _socket != null) {
      _socket!.on('call_made', (data) {
        if (data is Map) {
          print('📞 Call made signaling data: $data');
          handler(Map<String, dynamic>.from(data));
        }
      });
      _isCallListenerSet = true;
    }
  }

  void sendCallSignal(Map<String, dynamic> signalData) {
    if (_socket != null && _socket!.connected) {
      print('📤 Sending call signaling data: $signalData');
      _socket!.emit('call_signal', signalData);
    } else {
      print('❌ Socket not connected');
    }
  }

  void onCallSignalReceived(Function(Map<String, dynamic>) handler) {
    if (!_isCallSignalListenerSet && _socket != null) {
      _socket!.on('call_signal', (data) {
        if (data is Map) {
          print('📞 Call signaling data received: $data');
          handler(Map<String, dynamic>.from(data));
        }
      });
      _isCallSignalListenerSet = true;
    }
  }

  void sendEndCall(Map<String, dynamic> callEndData) {
    if (_socket != null && _socket!.connected) {
      print('📤 Sending end call signal: $callEndData');
      _socket!.emit('end_call', callEndData);
    }
  }

  void onEndCallReceived(Function(Map<String, dynamic>) handler) {
    if (!_isEndCallListenerSet && _socket != null) {
      _socket!.on('end_call', (data) {
        if (data is Map) {
          print('📞 End call signal received: $data');
          handler(Map<String, dynamic>.from(data));
        }
      });
      _isEndCallListenerSet = true;
    }
  }

  void onCallLog(Function(Map<String, dynamic>) callback) {
    _socket?.on('call_log', (data) {
      print('[SOCKET] call_log received: $data');
      if (data is Map<String, dynamic>) {
        callback(data);
      }
    });
  }

  // Incoming call listener with callback style
  void onIncomingCall(void Function(Map<String, dynamic>) callback) {
    if (_socket != null) {
      _socket!.off('incoming_call');
      _socket!.on('incoming_call', (data) {
        print('[SOCKET] incoming_call event data: $data');
        if (data is Map) {
          callback(Map<String, dynamic>.from(data));
        }
      });
    }
  }

  /// Initialize socket listeners for incoming calls and other call events.
  /// This method should be called after connection to setup navigation to CallScreen on incoming call.
  void initializeSocketListeners({
    required BuildContext context,
    required String selfId,
  }) {
    if (_socket == null) {
      print('❌ Socket not initialized.');
      return;
    }

    _socket!.off('incoming_call');

    _socket!.on('incoming_call', (data) {
      print('[SOCKET] incoming_call event received: $data');

      if (data is! Map) {
        print('❌ Invalid data for incoming_call event');
        return;
      }

      final Map<String, dynamic> callData = Map<String, dynamic>.from(data);

      final callerId = callData['from'];
      final callerName = callData['callerName'];
      final voiceOnly = callData['voiceOnly'] ?? false;
      final callId = callData['callId'];

      if (callerId == null) {
        print('❌ incoming_call missing callerId');
        return;
      }

      // Navigate to CallScreen passing all needed parameters
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CallScreen(
            selfId: selfId,
            peerId: callerId,
            isCaller: false,
            voiceOnly: voiceOnly,
            callerName: callerName,
            socketService: this,
            callId: callId,
          ),
        ),
      );
    });
  }

  void declineCall(String to) {
    if (_socket != null && _socket!.connected) {
      _socket!.emit('decline_call', {
        'from': _selfId,
        'to': to,
      });
      print('📞 Declined call from $to');
    }
  }

  // -------------------
  // Helpers
  // -------------------

  models.Message _processRawMessage(dynamic data) {
    return models.Message.fromJson(Map<String, dynamic>.from(data));
  }

  void resetListeners() {
    _isPrivateListenerSet = false;
    _isGroupListenerSet = false;
    _isCallListenerSet = false;
    _isCallSignalListenerSet = false;
    _isEndCallListenerSet = false;
    _isDeletedForMeListenerSet = false;
    _isDeletedForEveryoneListenerSet = false;

    _socket?.off('receive_message');
    _socket?.off('group_message');
    _socket?.off('call_made');
    _socket?.off('call_signal');
    _socket?.off('end_call');
    _socket?.off('incoming_call');
    _socket?.off('typing');
    _socket?.off('stop_typing');
    _socket?.off('presence_update');
    _socket?.off('messages_read');
    _socket?.off('message_read');
    _socket?.off('message_edited');
    _socket?.off('message_delivered');
    _socket?.off('messages_deleted_for_me');
    _socket?.off('messages_deleted_for_everyone');
  }

  void dispose() {
    resetListeners();
    _socket?.dispose();
    _stopHeartbeat();
  }

  void offMessageReceived() {
    _socket?.off('receive_message');
  }

  void offIncomingCall() {
    socket.off('incoming_call');
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    if (_selfId == null) return;
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      try {
        _socket?.emit('heartbeat', _selfId);
      } catch (_) {}
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }
}
