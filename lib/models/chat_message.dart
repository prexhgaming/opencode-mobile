/// Author of a chat message.
enum ChatRole { user, assistant, system }

/// A single message of a project's chat history.
///
/// History is stored **per project** at `<sandbox>/chat/history.json`, so two
/// projects never see each other's conversations.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
  });

  final String id;
  final ChatRole role;
  final String content;
  final DateTime createdAt;

  bool get isUser => role == ChatRole.user;
  bool get isAssistant => role == ChatRole.assistant;

  /// Generates a collision-resistant id without extra dependencies.
  static String newId() =>
      'msg_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '_${_counter++}';

  static int _counter = 0;

  factory ChatMessage.user(String content, {DateTime? createdAt}) =>
      ChatMessage(
        id: newId(),
        role: ChatRole.user,
        content: content,
        createdAt: createdAt ?? DateTime.now(),
      );

  factory ChatMessage.assistant(String content, {DateTime? createdAt}) =>
      ChatMessage(
        id: newId(),
        role: ChatRole.assistant,
        content: content,
        createdAt: createdAt ?? DateTime.now(),
      );

  factory ChatMessage.system(String content, {DateTime? createdAt}) =>
      ChatMessage(
        id: newId(),
        role: ChatRole.system,
        content: content,
        createdAt: createdAt ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'role': role.name,
        'content': content,
        'createdAt': createdAt.toIso8601String(),
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String? ?? newId(),
        role: parseRole(json['role'] as String?),
        content: json['content'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
      );

  /// Tolerant role parsing (unknown values fall back to `assistant`).
  static ChatRole parseRole(String? raw) {
    for (final ChatRole role in ChatRole.values) {
      if (role.name == raw) {
        return role;
      }
    }
    return ChatRole.assistant;
  }

  @override
  String toString() => 'ChatMessage(${role.name}: ${content.length} chars)';
}
