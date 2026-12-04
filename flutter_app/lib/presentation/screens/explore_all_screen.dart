import 'package:flutter/material.dart';
import '../../core/constants/platforms.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import '../widgets/movie_card.dart';
import '../widgets/tv_focusable.dart';

/// 1:1 Explore All responsive grid matching ExploreAllModal.tsx.
class ExploreAllScreen extends StatelessWidget {
  final String title;
  final List<CatalogItem> items;
  final OttPlatform platform;
  final void Function(CatalogItem item) onSelectItem;

  const ExploreAllScreen({
    super.key,
    required this.title,
    required this.items,
    required this.platform,
    required this.onSelectItem,
  });

  @override
  Widget build(BuildContext context) {
    final padX = Responsive.horizontalPadding(context);
    final cols = Responsive.gridCrossAxisCount(context);

    return Scaffold(
      backgroundColor: platform.background,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(padX, 12, padX, 12),
              decoration: BoxDecoration(
                color: platform.surface.withValues(alpha: 0.75),
                border: const Border(
                  bottom: BorderSide(color: Color(0x16FFFFFF)),
                ),
              ),
              child: Row(
                children: [
                  TvFocusable(
                    borderRadius: 12,
                    focusBorderColor: platform.color,
                    onTap: () => Navigator.of(context).pop(),
                    builder: (_, focused, hovered) => Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: hovered || focused
                            ? const Color(0x26FFFFFF)
                            : const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.arrow_back_rounded,
                          color: Colors.white, size: 20),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          '${items.length} titles · ${platform.name}',
                          style: TextStyle(
                            color: platform.mutedText,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: EdgeInsets.fromLTRB(padX, 18, padX, 32),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.56,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return MovieCard(
                    item: item,
                    platform: platform,
                    widthOverride: double.infinity,
                    onTap: () => onSelectItem(item),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
