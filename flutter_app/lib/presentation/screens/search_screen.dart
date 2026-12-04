import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/platforms.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';
import '../providers/search_provider.dart';
import '../widgets/movie_card.dart';
import '../widgets/ott_shimmer.dart';
import '../widgets/tv_focusable.dart';

/// 1:1 Search screen matching SearchModal.tsx with instant local + debounced remote search
/// and genre shortcut pills. Zero setState — driven entirely by SearchProvider.
class SearchScreen extends StatelessWidget {
  final OttPlatform platform;
  final List<CatalogItem> localPool;
  final void Function(CatalogItem item) onSelectItem;

  const SearchScreen({
    super.key,
    required this.platform,
    required this.localPool,
    required this.onSelectItem,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (ctx) => SearchProvider(
        catalog: ctx.read<ICatalogRepository>(),
        localPool: localPool,
      ),
      child: _SearchScreenBody(
        platform: platform,
        onSelectItem: onSelectItem,
      ),
    );
  }
}

class _SearchScreenBody extends StatefulWidget {
  final OttPlatform platform;
  final void Function(CatalogItem item) onSelectItem;

  const _SearchScreenBody({
    required this.platform,
    required this.onSelectItem,
  });

  @override
  State<_SearchScreenBody> createState() => _SearchScreenBodyState();
}

class _SearchScreenBodyState extends State<_SearchScreenBody> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SearchProvider>();
    final padX = Responsive.horizontalPadding(context);
    final cols = Responsive.gridCrossAxisCount(context);

    return Scaffold(
      backgroundColor: widget.platform.background,
      body: SafeArea(
        child: Column(
          children: [
            // Search header bar
            Container(
              padding: EdgeInsets.fromLTRB(padX, 12, padX, 12),
              decoration: BoxDecoration(
                color: widget.platform.surface.withValues(alpha: 0.72),
                border: const Border(
                  bottom: BorderSide(color: Color(0x16FFFFFF)),
                ),
              ),
              child: Row(
                children: [
                  TvFocusable(
                    borderRadius: 12,
                    focusBorderColor: widget.platform.color,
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: widget.platform.color.withValues(alpha: 0.35),
                        ),
                      ),
                      child: TextField(
                        controller: _controller,
                        autofocus: true,
                        onChanged: provider.updateQuery,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText:
                              'Search movies, web series, actors on ${widget.platform.name}...',
                          hintStyle: TextStyle(
                            color: widget.platform.mutedText,
                            fontSize: 14,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: widget.platform.color,
                            size: 20,
                          ),
                          suffixIcon: provider.query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded,
                                      color: Colors.white70, size: 18),
                                  onPressed: () {
                                    _controller.clear();
                                    provider.clear();
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: provider.query.trim().isEmpty
                  ? _EmptySearchPrompt(
                      platform: widget.platform,
                      onPickShortcut: (term) {
                        _controller.text = term;
                        _controller.selection =
                            TextSelection.collapsed(offset: term.length);
                        provider.updateQuery(term);
                      },
                    )
                  : provider.loading && provider.results.isEmpty
                      ? GridView.builder(
                          padding: EdgeInsets.all(padX),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            mainAxisSpacing: 16,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.56,
                          ),
                          itemCount: cols * 2,
                          itemBuilder: (_, __) => OttShimmerBox(
                            height: 240,
                            borderRadius: 12,
                            platformId: widget.platform.id,
                          ),
                        )
                      : provider.results.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.search_off_rounded,
                                        size: 48,
                                        color: widget.platform.mutedText),
                                    const SizedBox(height: 12),
                                    Text(
                                      provider.error ??
                                          'No results found for "${provider.query}"',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: EdgeInsets.fromLTRB(padX, 14, padX, 8),
                                  child: Row(
                                    children: [
                                      Text(
                                        '${provider.results.length} results for "${provider.query.trim()}"',
                                        style: TextStyle(
                                          color: widget.platform.mutedText,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (provider.loading) ...[
                                        const SizedBox(width: 10),
                                        SizedBox(
                                          width: 13,
                                          height: 13,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: widget.platform.color,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: GridView.builder(
                                    padding: EdgeInsets.fromLTRB(padX, 6, padX, 28),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: cols,
                                      mainAxisSpacing: 16,
                                      crossAxisSpacing: 12,
                                      childAspectRatio: 0.56,
                                    ),
                                    itemCount: provider.results.length,
                                    itemBuilder: (context, index) {
                                      final item = provider.results[index];
                                      return MovieCard(
                                        item: item,
                                        platform: widget.platform,
                                        widthOverride: double.infinity,
                                        onTap: () => widget.onSelectItem(item),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySearchPrompt extends StatelessWidget {
  final OttPlatform platform;
  final void Function(String term) onPickShortcut;

  const _EmptySearchPrompt({
    required this.platform,
    required this.onPickShortcut,
  });

  @override
  Widget build(BuildContext context) {
    final padX = Responsive.horizontalPadding(context);
    return SingleChildScrollView(
      padding: EdgeInsets.all(padX),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          Text(
            'POPULAR SEARCHES & GENRES',
            style: TextStyle(
              color: platform.color,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: SearchProvider.genreShortcuts.map((term) {
              return TvFocusable(
                borderRadius: 22,
                focusBorderColor: platform.color,
                onTap: () => onPickShortcut(term),
                builder: (_, focused, hovered) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: hovered || focused
                        ? platform.color.withValues(alpha: 0.24)
                        : const Color(0x14FFFFFF),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: hovered || focused
                          ? platform.color
                          : const Color(0x1CFFFFFF),
                    ),
                  ),
                  child: Text(
                    term,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
