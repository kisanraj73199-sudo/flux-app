class FluxCache {
  static List? chats;
  static final Map<String, List> messagesByChat = {};
  static final Map<String, Map> profilesById = {};

  static void clearAll() {
    chats = null;
    messagesByChat.clear();
    profilesById.clear();
  }
}
