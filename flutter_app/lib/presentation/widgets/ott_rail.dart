import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/platforms.dart';
import '../../core/theme/app_theme.dart';
import '../providers/app_provider.dart';
import 'ott_brand_mark.dart';
import 'tv_focusable.dart';

/// 1:1 responsive OTT navigation rail matching OttRail.tsx:
/// - Vertical 74px fixed left rail on Desktop/Web/Android TV (width >= 1024)
/// - Horizontal top scrollable icon rail on Mobile/Tablet (width < 1024)
class OttRail extends StatelessWidget {
  final bool vertical;

  const OttRail({super.key, required this.vertical});

  @override
  Widget build(BuildContext context) {
    final activeId = context.select<AppProvider, String>(
      (p) => p.activePlatform.id,
    );

    if (vertical) {
      return Container(
        width: 74,
        decoration: const BoxDecoration(
          color: AppTheme.railBg,
          border: Border(
            right: BorderSide(color: Color(0x14FFFFFF), width: 1),
          ),
        ),
        child: SafeArea(
          right: false,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            itemCount: OttPlatforms.all.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final platform = OttPlatforms.all[index];
              return _RailItem(
                platform: platform,
                active: platform.id == activeId,
                vertical: true,
              );
            },
          ),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.railBg,
        border: Border(
          bottom: BorderSide(color: Color(0x14FFFFFF), width: 1),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 62,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: OttPlatforms.all.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final platform = OttPlatforms.all[index];
              return _RailItem(
                platform: platform,
                active: platform.id == activeId,
                vertical: false,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  final OttPlatform platform;
  final bool active;
  final bool vertical;

  const _RailItem({
    required this.platform,
    required this.active,
    required this.vertical,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: platform.name,
      waitDuration: const Duration(milliseconds: 500),
      child: TvFocusable(
        borderRadius: 14,
        focusScale: 1.08,
        focusBorderColor: platform.color,
        onTap: () => context.read<AppProvider>().selectPlatform(platform),
        builder: (context, focused, hovered) {
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: vertical ? 54 : 46,
                height: vertical ? 50 : 44,
                decoration: BoxDecoration(
                  color: active
                      ? platform.color.withValues(alpha: 0.18)
                      : (hovered
                          ? Colors.white.withValues(alpha: 0.08)
                          : const Color(0x0AFFFFFF)),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: active
                        ? platform.color.withValues(alpha: 0.72)
                        : Colors.white.withValues(alpha: hovered ? 0.16 : 0.06),
                    width: active ? 1.5 : 1,
                  ),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: platform.color.withValues(alpha: 0.28),
                            blurRadius: 14,
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: OttBrandMark(
                    platformId: platform.id,
                    size: platform.id == 'desiflix' ? 22 : 20,
                  ),
                ),
              ),
              if (active && vertical)
                Positioned(
                  left: -8,
                  child: Container(
                    width: 3.5,
                    height: 26,
                    decoration: BoxDecoration(
                      color: platform.color,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(4),
                      ),
                    ),
                  ),
                ),
              if (active && !vertical)
                Positioned(
                  bottom: -7,
                  child: Container(
                    width: 24,
                    height: 3,
                    decoration: BoxDecoration(
                      color: platform.color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
