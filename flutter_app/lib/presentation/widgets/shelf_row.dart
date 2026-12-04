import 'package:flutter/material.dart';
import '../../core/constants/platforms.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import 'movie_card.dart';
import 'tv_focusable.dart';

/// Horizontal scrollable shelf with eyebrow, TOP 10 badge, desktop/TV chevron buttons,
/// See All trigger, and deduplicated MovieCard items.
class ShelfRow extends StatefulWidget {
  final String title;
  final String? eyebrow;
  final List<CatalogItem> items;
  final OttPlatform platform;
  final void Function(CatalogItem item) onSelectItem;
  final VoidCallback? onSeeAll;
  final bool ranked;
  final String variant;
  final bool showBrandBadge;
  final Map<String, double>? progressById;

  const ShelfRow({
    super.key,
    required this.title,
    this.eyebrow,
    required this.items,
    required this.platform,
    required this.onSelectItem,
    this.onSeeAll,
    this.ranked = false,
    this.variant = 'poster',
    this.showBrandBadge = true,
    this.progressById,
  });

  @override
  State<ShelfRow> createState() => _ShelfRowState();
}

class _ShelfRowState extends State<ShelfRow> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scroll.hasClients) return;
    final target =
        (_scroll.offset + delta).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final padX = Responsive.horizontalPadding(context);
    final isWide = Responsive.isWideRail(context);
    final rowHeight = widget.variant == 'landscape'
        ? 144.0
        : widget.variant == 'appleRanked'
            ? 142.0
            : 266.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: padX),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.eyebrow != null &&
                          widget.eyebrow!.isNotEmpty) ...[
                        Row(
                          children: [
                            if (widget.ranked) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: widget.platform.color,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'TOP 10',
                                  style: TextStyle(
                                    color: widget.platform
                                            .usesDarkForegroundOnAccent
                                        ? Colors.black
                                        : Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                widget.eyebrow!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: widget.platform.color,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                      ],
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isWide) ...[
                  _ScrollArrowButton(
                    icon: Icons.chevron_left_rounded,
                    onTap: () => _scrollBy(-460),
                  ),
                  const SizedBox(width: 6),
                  _ScrollArrowButton(
                    icon: Icons.chevron_right_rounded,
                    onTap: () => _scrollBy(460),
                  ),
                  const SizedBox(width: 10),
                ],
                if (widget.onSeeAll != null)
                  TvFocusable(
                    borderRadius: 8,
                    focusBorderColor: widget.platform.color,
                    onTap: widget.onSeeAll,
                    builder: (_, focused, hovered) => Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'See all',
                            style: TextStyle(
                              color: hovered || focused
                                  ? Colors.white
                                  : widget.platform.mutedText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: hovered || focused
                                ? Colors.white
                                : widget.platform.mutedText,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: rowHeight,
            child: ListView.separated(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: padX),
              itemCount: widget.items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final item = widget.items[index];
                final key = item.effectiveTmdbId.isNotEmpty
                    ? item.effectiveTmdbId
                    : item.id;
                return MovieCard(
                  item: item,
                  platform: widget.platform,
                  rank: widget.ranked ? index + 1 : null,
                  variant: widget.variant,
                  showBrandBadge: widget.showBrandBadge,
                  progress: widget.progressById?[key],
                  onTap: () => widget.onSelectItem(item),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ScrollArrowButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _ScrollArrowButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: 20,
      onTap: onTap,
      builder: (_, focused, hovered) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: hovered || focused
              ? const Color(0x2BFFFFFF)
              : const Color(0x14FFFFFF),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0x1EFFFFFF)),
        ),
        child: Icon(icon, size: 18, color: Colors.white),
      ),
    );
  }
}
