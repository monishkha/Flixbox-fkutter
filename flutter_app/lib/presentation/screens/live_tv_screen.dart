import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/platforms.dart';
import '../../core/utils/responsive.dart';
import '../../data/models/catalog_item.dart';
import '../providers/live_tv_provider.dart';
import '../widgets/ott_brand_mark.dart';
import '../widgets/ott_shimmer.dart';
import '../widgets/tv_focusable.dart';

/// 1:1 Live TV view matching LiveTvView.tsx:
/// Channel counter, search box, top-10 category pills, and responsive LIVE cards grid.
class LiveTvScreen extends StatefulWidget {
  final OttPlatform platform;
  final void Function(LiveChannel channel) onPlayChannel;

  const LiveTvScreen({
    super.key,
    required this.platform,
    required this.onPlayChannel,
  });

  @override
  State<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends State<LiveTvScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LiveTvProvider>().ensureLoaded();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LiveTvProvider>();
    final padX = Responsive.horizontalPadding(context);
    final cols = Responsive.gridCrossAxisCount(context, wideCards: true);
    final channels = provider.filteredChannels;

    return Container(
      color: widget.platform.background,
      child: Column(
        children: [
          // Header
          Padding(
            padding: EdgeInsets.fromLTRB(padX, 16, padX, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const OttBrandMark(
                      platformId: 'live_tv',
                      wordmark: true,
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0x26EF4444),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0x66EF4444)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFFEF4444),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${provider.channels.length} CHANNELS',
                            style: const TextStyle(
                              color: Color(0xFFFCA5A5),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    TvFocusable(
                      borderRadius: 10,
                      focusBorderColor: widget.platform.color,
                      onTap: () => provider.loadChannels(force: true),
                      builder: (_, focused, hovered) => Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: hovered || focused
                              ? const Color(0x26FFFFFF)
                              : const Color(0x12FFFFFF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.refresh_rounded,
                            color: Colors.white, size: 18),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Search bar
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0x14FFFFFF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x1EFFFFFF)),
                  ),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: provider.setSearchQuery,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Filter live news, sports, movies channels...',
                      hintStyle: TextStyle(
                        color: widget.platform.mutedText,
                        fontSize: 13.5,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: widget.platform.color,
                        size: 20,
                      ),
                      suffixIcon: provider.searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded,
                                  color: Colors.white60, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                provider.setSearchQuery('');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Category chips
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: provider.categories.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final cat = provider.categories[idx];
                      final active = cat == provider.selectedCategory;
                      return TvFocusable(
                        borderRadius: 20,
                        focusBorderColor: widget.platform.color,
                        onTap: () => provider.setCategory(cat),
                        builder: (_, focused, hovered) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            color: active
                                ? widget.platform.color
                                : (hovered || focused
                                    ? const Color(0x22FFFFFF)
                                    : const Color(0x12FFFFFF)),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: active
                                  ? widget.platform.color
                                  : const Color(0x1CFFFFFF),
                            ),
                          ),
                          child: Text(
                            cat,
                            style: TextStyle(
                              color: active ? Colors.black : Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),

          // Channels grid
          Expanded(
            child: provider.loading && provider.channels.isEmpty
                ? GridView.builder(
                    padding: EdgeInsets.fromLTRB(padX, 6, padX, 28),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 2.35,
                    ),
                    itemCount: cols * 4,
                    itemBuilder: (_, __) => OttShimmerBox(
                      height: 92,
                      borderRadius: 14,
                      platformId: 'live_tv',
                    ),
                  )
                : channels.isEmpty
                    ? Center(
                        child: Text(
                          provider.error ?? 'No matching channels found.',
                          style: TextStyle(
                            color: widget.platform.mutedText,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    : GridView.builder(
                        padding: EdgeInsets.fromLTRB(padX, 6, padX, 32),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 2.45,
                        ),
                        itemCount: channels.length,
                        itemBuilder: (context, index) {
                          final ch = channels[index];
                          return _LiveChannelCard(
                            channel: ch,
                            platform: widget.platform,
                            onTap: () => widget.onPlayChannel(ch),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _LiveChannelCard extends StatelessWidget {
  final LiveChannel channel;
  final OttPlatform platform;
  final VoidCallback onTap;

  const _LiveChannelCard({
    required this.channel,
    required this.platform,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: 14,
      focusScale: 1.03,
      focusBorderColor: platform.color,
      onTap: onTap,
      builder: (_, focused, hovered) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: hovered || focused
              ? const Color(0xFF1A2236)
              : platform.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hovered || focused
                ? platform.color.withValues(alpha: 0.7)
                : const Color(0x16FFFFFF),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: const Color(0xFF0A0D18),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x1AFFFFFF)),
              ),
              padding: const EdgeInsets.all(6),
              child: channel.logo.startsWith('http')
                  ? CachedNetworkImage(
                      imageUrl: channel.logo,
                      fit: BoxFit.contain,
                      errorWidget: (_, __, ___) => const Icon(
                        Icons.live_tv_rounded,
                        color: Color(0xFF37E0C0),
                      ),
                    )
                  : const Icon(Icons.live_tv_rounded, color: Color(0xFF37E0C0)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE50914),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'LIVE',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          channel.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: platform.mutedText,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    channel.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: platform.color.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                color: platform.color,
                size: 20,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
