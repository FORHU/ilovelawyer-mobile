/// What the client typed in a chat box and hasn't sent, so leaving the screen (back, or a
/// swipe back) doesn't lose it: the box has it again when the same chat opens. Kept only in
/// memory while the app is open, never written to the phone, and cleared when the account
/// changes.
class UnsentText {
  final _text = <String, String>{};

  String? read(String key) => _text[key];

  /// Blank text forgets the key: nothing is left to bring back.
  void write(String key, String value) {
    if (value.trim().isEmpty) {
      _text.remove(key);
    } else {
      _text[key] = value;
    }
  }

  void clear() => _text.clear();
}
