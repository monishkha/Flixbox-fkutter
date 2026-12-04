import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Universal interactive wrapper for Touch, Mouse hover, and Android TV D-Pad Focus.
/// Uses ValueNotifier instead of setState so only the highlight layer repaints.
class TvFocusable extends StatefulWidget {
  final Widget Function(BuildContext context, bool focused, bool hovered) builder;
  final VoidCallback? onTap;
  final VoidCallback? onFocusGained;
  final double focusScale;
  final double borderRadius;
  final Color focusBorderColor;
  final bool showFocusRing;
  final bool autofocus;

  const TvFocusable({
    super.key,
    required this.builder,
    this.onTap,
    this.onFocusGained,
    this.focusScale = 1.03,
    this.borderRadius = 12,
    this.focusBorderColor = const Color(0xFFFFFFFF),
    this.showFocusRing = true,
    this.autofocus = false,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  final ValueNotifier<bool> _focused = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _hovered = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _focused.dispose();
    _hovered.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.space ||
            event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
      widget.onTap?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (hasFocus) {
        _focused.value = hasFocus;
        if (hasFocus) widget.onFocusGained?.call();
      },
      onKeyEvent: _handleKeyEvent,
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => _hovered.value = true,
        onExit: (_) => _hovered.value = false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: ValueListenableBuilder<bool>(
            valueListenable: _focused,
            builder: (context, focused, _) {
              return ValueListenableBuilder<bool>(
                valueListenable: _hovered,
                builder: (context, hovered, _) {
                  final active = focused || hovered;
                  return AnimatedScale(
                    scale: focused ? widget.focusScale : 1.0,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      decoration: widget.showFocusRing && focused
                          ? BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(widget.borderRadius),
                              boxShadow: [
                                BoxShadow(
                                  color: widget.focusBorderColor
                                      .withValues(alpha: 0.45),
                                  blurRadius: 14,
                                  spreadRadius: 1,
                                ),
                              ],
                            )
                          : null,
                      foregroundDecoration: widget.showFocusRing && focused
                          ? BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(widget.borderRadius),
                              border: Border.all(
                                color: widget.focusBorderColor,
                                width: 2,
                              ),
                            )
                          : null,
                      child: widget.builder(context, focused, active),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
