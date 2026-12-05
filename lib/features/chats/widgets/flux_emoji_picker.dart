import 'package:flutter/material.dart';

import '../../../core/theme/flux_theme.dart';

class FluxEmojiPicker extends StatefulWidget {
  final ValueChanged<String> onEmojiSelected;
  final VoidCallback onBackspace;

  const FluxEmojiPicker({
    super.key,
    required this.onEmojiSelected,
    required this.onBackspace,
  });

  @override
  State<FluxEmojiPicker> createState() => _FluxEmojiPickerState();
}

class _FluxEmojiPickerState extends State<FluxEmojiPicker> {
  final _pageCtrl = PageController();
  final _searchCtrl = TextEditingController();
  int _selectedCategory = 0;
  String _searchQuery = '';

  static const List _categories = [
    {
      'name': 'Smileys & People',
      'icon': Icons.emoji_emotions_outlined,
      'emojis': [
        '😀',
        '😃',
        '😄',
        '😁',
        '😆',
        '😅',
        '🤣',
        '😂',
        '🙂',
        '🙃',
        '😉',
        '😊',
        '😇',
        '🥰',
        '😍',
        '🤩',
        '😘',
        '😗',
        '☺️',
        '😚',
        '😙',
        '🥲',
        '😋',
        '😛',
        '😜',
        '🤪',
        '😝',
        '🤑',
        '🤗',
        '🤭',
        '🤫',
        '🤔',
        '🤐',
        '🤨',
        '😐',
        '😑',
        '😶',
        '😏',
        '😒',
        '🙄',
        '😬',
        '🤥',
        '😌',
        '😔',
        '😪',
        '🤤',
        '😴',
        '😷',
        '🤒',
        '🤕',
        '🤢',
        '🤮',
        '🤧',
        '🥵',
        '🥶',
        '🥴',
        '😵',
        '🤯',
        '🤠',
        '🥳',
        '🥸',
        '😎',
        '🤓',
        '🧐',
        '😕',
        '😟',
        '🙁',
        '☹️',
        '😮',
        '😯',
        '😲',
        '😳',
        '🥺',
        '😦',
        '😧',
        '😨',
        '😰',
        '😥',
        '😢',
        '😭',
        '😱',
        '😖',
        '😣',
        '😞',
        '😓',
        '😩',
        '😫',
        '🥱',
        '😤',
        '😡',
        '😠',
        '🤬',
        '😈',
        '👿',
        '💀',
        '💩',
        '🤡',
        '👻',
      ],
    },
    {
      'name': 'Gestures & Hands',
      'icon': Icons.front_hand_outlined,
      'emojis': [
        '👋',
        '🤚',
        '🖐️',
        '✋',
        '🖖',
        '👌',
        '🤌',
        '🤏',
        '✌️',
        '🤞',
        '🤟',
        '🤘',
        '🤙',
        '👈',
        '👉',
        '👆',
        '🖕',
        '👇',
        '☝️',
        '👍',
        '👎',
        '✊',
        '👊',
        '🤛',
        '🤜',
        '👏',
        '🙌',
        '👐',
        '🤲',
        '🤝',
        '🙏',
        '✍️',
        '💅',
        '🤳',
        '💪',
        '🦾',
        '🦵',
        '👂',
        '👃',
        '🧠',
        '👀',
        '👁️',
        '🫂',
        '🗣️',
        '👤',
        '👥',
        '💃',
        '🕺',
        '🏃',
        '🚶',
        '🧎',
        '🧘',
        '🫡',
        '🫶',
        '🫰',
        '🫵',
      ],
    },
    {
      'name': 'Hearts & Emotions',
      'icon': Icons.favorite_border_rounded,
      'emojis': [
        '❤️',
        '🧡',
        '💛',
        '💚',
        '💙',
        '💜',
        '🖤',
        '🤍',
        '🤎',
        '💔',
        '❤️‍🔥',
        '❤️‍🩹',
        '❣️',
        '💕',
        '💞',
        '💓',
        '💗',
        '💖',
        '💘',
        '💝',
        '💟',
        '☮️',
        '✝️',
        '☪️',
        '🕉️',
        '☸️',
        '✡️',
        '🔥',
        '✨',
        '🌟',
        '💫',
        '💥',
        '💢',
        '💦',
        '💨',
        '🕳️',
        '💣',
        '💬',
        '💭',
        '🗯️',
        '💯',
        '💤',
      ],
    },
    {
      'name': 'Animals & Nature',
      'icon': Icons.pets_outlined,
      'emojis': [
        '🐶',
        '🐱',
        '🐭',
        '🐹',
        '🐰',
        '🦊',
        '🐻',
        '🐼',
        '🐨',
        '🐯',
        '🦁',
        '🐮',
        '🐷',
        '🐸',
        '🐵',
        '🙈',
        '🙉',
        '🙊',
        '🐒',
        '🐔',
        '🐧',
        '🐦',
        '🐤',
        '🦆',
        '🦅',
        '🦉',
        '🦇',
        '🐺',
        '🐴',
        '🦄',
        '🐝',
        '🦋',
        '🐌',
        '🐞',
        '🐢',
        '🐍',
        '🦖',
        '🦕',
        '🐙',
        '🐬',
        '🐳',
        '🦈',
        '🌸',
        '🌹',
        '🌺',
        '🌻',
        '🌼',
        '🌷',
        '🌱',
        '🌲',
        '🌳',
        '🌴',
        '🌵',
        '🍀',
        '🍁',
        '🍂',
        '☀️',
        '🌤️',
        '⛅',
        '🌧️',
        '⛈️',
        '🌈',
        '❄️',
        '⚡',
        '🌙',
        '⭐',
        '🌍',
        '🌊',
        '🔥',
        '💧',
      ],
    },
    {
      'name': 'Food & Drink',
      'icon': Icons.local_cafe_outlined,
      'emojis': [
        '🍏',
        '🍎',
        '🍐',
        '🍊',
        '🍋',
        '🍌',
        '🍉',
        '🍇',
        '🍓',
        '🫐',
        '🍒',
        '🍑',
        '🥭',
        '🍍',
        '🥥',
        '🥝',
        '🍅',
        '🥑',
        '🥦',
        '🌶️',
        '🌽',
        '🥕',
        '🧄',
        '🧅',
        '🥔',
        '🍞',
        '🥐',
        '🥨',
        '🧀',
        '🥚',
        '🍳',
        '🥞',
        '🧇',
        '🥓',
        '🍗',
        '🍖',
        '🌭',
        '🍔',
        '🍟',
        '🍕',
        '🥪',
        '🌮',
        '🌯',
        '🥗',
        '🍝',
        '🍜',
        '🍲',
        '🍛',
        '🍣',
        '🍱',
        '🥟',
        '🍤',
        '🍦',
        '🍧',
        '🍨',
        '🍩',
        '🍪',
        '🎂',
        '🍰',
        '🧁',
        '🍫',
        '🍬',
        '🍭',
        '☕',
        '🍵',
        '🧋',
        '🥤',
        '🧃',
        '🍺',
        '🥂',
      ],
    },
    {
      'name': 'Activities & Travel',
      'icon': Icons.sports_basketball_outlined,
      'emojis': [
        '⚽',
        '🏀',
        '🏈',
        '⚾',
        '🥎',
        '🎾',
        '🏐',
        '🏉',
        '🎱',
        '🏓',
        '🏸',
        '🏒',
        '🏏',
        '⛳',
        '🪁',
        '🥊',
        '🥋',
        '🎯',
        '🎮',
        '🕹️',
        '🎲',
        '🧩',
        '♟️',
        '🎭',
        '🎨',
        '🎬',
        '🎤',
        '🎧',
        '🎼',
        '🎹',
        '🥁',
        '🎸',
        '🎺',
        '🎻',
        '🏆',
        '🥇',
        '🥈',
        '🥉',
        '🏅',
        '🎖️',
        '🎉',
        '🎊',
        '🚗',
        '🚕',
        '🚙',
        '🚌',
        '🏎️',
        '🚓',
        '🚑',
        '🚒',
        '🚲',
        '🛵',
        '🏍️',
        '🚂',
        '✈️',
        '🚀',
        '🛸',
        '⛵',
        '🏖️',
        '🏔️',
        '🏕️',
        '🏙️',
        '🎡',
        '🎢',
        '🗽',
        '🗼',
        '🕌',
        '🛕',
        '⛩️',
        '🏠',
      ],
    },
    {
      'name': 'Objects & Symbols',
      'icon': Icons.lightbulb_outline_rounded,
      'emojis': [
        '⌚',
        '📱',
        '💻',
        '⌨️',
        '🖥️',
        '🖨️',
        '🖱️',
        '💾',
        '💿',
        '📷',
        '📸',
        '📹',
        '🎥',
        '📞',
        '📺',
        '📻',
        '⏰',
        '⌛',
        '🔋',
        '🔌',
        '💡',
        '🔦',
        '🕯️',
        '💸',
        '💵',
        '💰',
        '💳',
        '💎',
        '🔧',
        '🔨',
        '⚙️',
        '🔫',
        '🛡️',
        '🔑',
        '🗝️',
        '🔒',
        '🔓',
        '❤️',
        '✅',
        '❌',
        '⚠️',
        '❓',
        '❗',
        '➕',
        '➖',
        '♾️',
        '🔄',
        '🔙',
        '🔜',
        '🔝',
        '🆕',
        '🆓',
        '🆗',
        '🆙',
        '🎵',
        '🎶',
      ],
    },
  ];

  @override
  void dispose() {
    _pageCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> _getFilteredEmojis() {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return [];
    final matched = <String>[];
    for (final item in _categories) {
      final cat = item as Map;
      if (cat['name'].toString().toLowerCase().contains(q)) {
        matched.addAll(List<String>.from(cat['emojis'] as List));
      }
    }
    if (matched.isEmpty) {
      for (final item in _categories) {
        final cat = item as Map;
        matched.addAll(List<String>.from(cat['emojis'] as List));
      }
    }
    return matched;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _getFilteredEmojis();

    return RepaintBoundary(
      child: Container(
        height: 290,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF14141C) : const Color(0xFFF6F7FB),
          border: Border(
            top: BorderSide(
              color: (isDark ? Colors.white : Colors.black).withValues(
                alpha: 0.08,
              ),
            ),
          ),
        ),
        child: Column(
          children: [
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(_categories.length, (index) {
                        final cat = _categories[index] as Map;
                        final active =
                            _selectedCategory == index && _searchQuery.isEmpty;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedCategory = index;
                              _searchQuery = '';
                              _searchCtrl.clear();
                            });
                            _pageCtrl.animateToPage(
                              index,
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutQuart,
                            );
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: active
                                      ? FluxTheme.accentGlow
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                            child: Icon(
                              cat['icon'] as IconData,
                              size: 21,
                              color: active
                                  ? FluxTheme.accentGlow
                                  : (isDark ? Colors.white54 : Colors.black45),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onBackspace,
                    icon: Icon(
                      Icons.backspace_outlined,
                      size: 20,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Search category (smileys, hearts, food...)',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: isDark ? 0.08 : 0.06),
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: _searchQuery.isNotEmpty
                  ? _buildEmojiGrid(filtered)
                  : PageView.builder(
                      controller: _pageCtrl,
                      physics: const BouncingScrollPhysics(),
                      onPageChanged: (idx) =>
                          setState(() => _selectedCategory = idx),
                      itemCount: _categories.length,
                      itemBuilder: (context, index) {
                        final cat = _categories[index] as Map;
                        final emojis = List<String>.from(cat['emojis'] as List);
                        return RepaintBoundary(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  2,
                                  14,
                                  4,
                                ),
                                child: Text(
                                  cat['name'].toString(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? Colors.white54
                                        : Colors.black45,
                                  ),
                                ),
                              ),
                              Expanded(child: _buildEmojiGrid(emojis)),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmojiGrid(List<String> emojis) {
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      cacheExtent: 300,
      physics: const BouncingScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 8,
        mainAxisSpacing: 6,
        crossAxisSpacing: 4,
      ),
      itemCount: emojis.length,
      itemBuilder: (context, i) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onEmojiSelected(emojis[i]),
          child: Center(
            child: Text(emojis[i], style: const TextStyle(fontSize: 24)),
          ),
        );
      },
    );
  }
}
