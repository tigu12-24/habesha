class Message {
  final String id;
  final String? clientId; // optional client-side temporary ID

  final String sender;
  final String receiver;
  final String content;
  final String timestamp;
  final bool isGroup;
  final List<String> emojis;
  final String fileUrl;
  final List<String> readBy;
  final String? type;
  final String? direction;
  final int? duration;
  final bool isFile;
  final bool deleted;
  final bool edited;
  final List<Map<String, String>> reactions; // [{ user, emoji }]
  final String? replyTo; // message id being replied to

  Message({
    required this.id,
    required this.sender,
    required this.receiver,
    required this.content,
    required this.timestamp,
    required this.isGroup,
    required this.emojis,
    required this.fileUrl,
    required this.readBy,
    this.type,
    this.direction,
    this.duration,
    this.isFile = false,
    this.deleted = false,
    this.edited = false,
    this.clientId,
    this.reactions = const [],
    this.replyTo,
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    String idString;

    final idValue = json['id'];
    if (idValue == null) {
      idString = '';
    } else if (idValue is String) {
      idString = idValue;
    } else {
      // Handle cases like ObjectId("...")
      final raw = idValue.toString();
      final match = RegExp(r'ObjectId\("?(.*?)"?\)').firstMatch(raw);
      idString = match != null ? match.group(1)! : raw;
    }

    return Message(
      id: idString,
      sender: json['sender'] ?? 'Unknown',
      receiver: json['receiver'] ?? 'Unknown',
      content: json['content'] ?? '',
      timestamp: json['timestamp'] ?? DateTime.now().toIso8601String(),
      isGroup: json['isGroup'] ?? false,
      emojis: (json['emojis'] as List<dynamic>?)?.cast<String>() ?? [],
      fileUrl: json['fileUrl'] ?? '',
      readBy: (json['readBy'] as List<dynamic>?)?.cast<String>() ?? [],
      type: json['type'],
      direction: json['direction'],
      duration: json['duration'] is int
          ? json['duration']
          : int.tryParse(json['duration']?.toString() ?? ''),
      isFile: json['fileUrl'] != null && (json['fileUrl'] as String).isNotEmpty,
      deleted: json['deleted'] ?? false,
      edited: json['edited'] ?? false,
      clientId: json['clientId'], // keep as-is (nullable)
      reactions: ((json['reactions'] as List?) ?? [])
          .map<Map<String, String>>((e) {
        if (e is Map) {
          final m = Map<String, dynamic>.from(e);
          return {
            'user': m['user']?.toString() ?? '',
            'emoji': m['emoji']?.toString() ?? '',
          };
        }
        return {'user': '', 'emoji': ''};
      }).where((m) => m['user']!.isNotEmpty && m['emoji']!.isNotEmpty).toList(),
      replyTo: (json['replyTo']?.toString().isNotEmpty ?? false)
          ? json['replyTo'].toString()
          : null,
    );
  }

  Message copyWith({
    String? id,
    String? sender,
    String? receiver,
    String? content,
    String? timestamp,
    bool? isGroup,
    List<String>? emojis,
    String? fileUrl,
    List<String>? readBy,
    String? type,
    String? direction,
    int? duration,
    bool? isFile,
    bool? deleted,
    bool? edited,
    String? clientId,  // added clientId here for updates
    List<Map<String, String>>? reactions,
    String? replyTo,
  }) {
    return Message(
      id: id ?? this.id,
      sender: sender ?? this.sender,
      receiver: receiver ?? this.receiver,
      content: content ?? this.content,
      timestamp: timestamp ?? this.timestamp,
      isGroup: isGroup ?? this.isGroup,
      emojis: emojis ?? this.emojis,
      fileUrl: fileUrl ?? this.fileUrl,
      readBy: readBy ?? this.readBy,
      type: type ?? this.type,
      direction: direction ?? this.direction,
      duration: duration ?? this.duration,
      isFile: isFile ?? this.isFile,
      deleted: deleted ?? this.deleted,
      edited: edited ?? this.edited,
      clientId: clientId ?? this.clientId,
      reactions: reactions ?? this.reactions,
      replyTo: replyTo ?? this.replyTo,
    );
  }
}

