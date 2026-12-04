import 'package:flutter/material.dart';

class OttPlatform {
  final String id;
  final String name;
  final String shortName;
  final String apiBrand;
  final Color color;
  final Color secondaryColor;
  final Color background;
  final Color surface;
  final Color mutedText;
  final String descriptor;
  final bool isLive;

  const OttPlatform({
    required this.id,
    required this.name,
    required this.shortName,
    required this.apiBrand,
    required this.color,
    required this.secondaryColor,
    required this.background,
    required this.surface,
    required this.mutedText,
    required this.descriptor,
    this.isLive = false,
  });

  bool get usesDarkForegroundOnAccent => id == 'apple' || id == 'prime';
  bool get supportsWorldRegion =>
      id == 'netflix' ||
      id == 'prime' ||
      id == 'hotstar' ||
      id == 'zee5' ||
      id == 'sonyliv';
}

enum OttTabStyle { underline, pill, doubleRow, chips }

class OttTokens {
  final String eyebrow;
  final String subtitle;
  final String primaryAction;
  final double heroRadius;
  final double cardRadius;
  final double buttonRadius;
  final Color detailSurface;
  final int heroSlidesCount;
  final double cardAspectRatio;
  final OttTabStyle tabStyle;

  const OttTokens({
    required this.eyebrow,
    required this.subtitle,
    required this.primaryAction,
    required this.heroRadius,
    required this.cardRadius,
    required this.buttonRadius,
    required this.detailSurface,
    required this.heroSlidesCount,
    required this.cardAspectRatio,
    required this.tabStyle,
  });
}

class OttShimmerPalette {
  final Color base;
  final Color elevated;
  final Color highlight;
  final Color accentSheen;

  const OttShimmerPalette({
    required this.base,
    required this.elevated,
    required this.highlight,
    required this.accentSheen,
  });
}

class Zee5LanguageOption {
  final String code;
  final String label;
  const Zee5LanguageOption(this.code, this.label);
}

class OttPlatforms {
  OttPlatforms._();

  static const List<OttPlatform> all = [
    OttPlatform(
      id: 'desiflix',
      name: 'FlixBox',
      shortName: 'FlixBox',
      apiBrand: 'all',
      color: Color(0xFF8B5CF6),
      secondaryColor: Color(0xFFC46BFF),
      background: Color(0xFF07060F),
      surface: Color(0xFF12141F),
      mutedText: Color(0xFF9CA3AF),
      descriptor: 'All OTT & Non-OTT Universes',
    ),
    OttPlatform(
      id: 'netflix',
      name: 'Netflix',
      shortName: 'Netflix',
      apiBrand: 'netflix',
      color: Color(0xFFE50914),
      secondaryColor: Color(0xFFB20710),
      background: Color(0xFF0A0A0A),
      surface: Color(0xFF181818),
      mutedText: Color(0xFFB3B3B3),
      descriptor: 'Top 10 · Series & Films',
    ),
    OttPlatform(
      id: 'prime',
      name: 'Prime Video',
      shortName: 'Prime',
      apiBrand: 'prime',
      color: Color(0xFF00A8E1),
      secondaryColor: Color(0xFF0073A8),
      background: Color(0xFF0F171E),
      surface: Color(0xFF1A242F),
      mutedText: Color(0xFF8197A4),
      descriptor: 'Included with Prime',
    ),
    OttPlatform(
      id: 'hotstar',
      name: 'JioHotstar',
      shortName: 'Hotstar',
      apiBrand: 'jiohotstar',
      color: Color(0xFF1F80E0),
      secondaryColor: Color(0xFF0E56A8),
      background: Color(0xFF0B0D14),
      surface: Color(0xFF151926),
      mutedText: Color(0xFF8F98B2),
      descriptor: 'Specials · Sports · Disney',
    ),
    OttPlatform(
      id: 'zee5',
      name: 'ZEE5',
      shortName: 'ZEE5',
      apiBrand: 'zee5',
      color: Color(0xFFA26BFF),
      secondaryColor: Color(0xFF7C3AED),
      background: Color(0xFF0F0617),
      surface: Color(0xFF1A1228),
      mutedText: Color(0xFFB8A9D4),
      descriptor: 'Premium · Free 5 · Languages',
    ),
    OttPlatform(
      id: 'apple',
      name: 'Apple TV+',
      shortName: 'Apple TV+',
      apiBrand: 'apple',
      color: Color(0xFFFFFFFF),
      secondaryColor: Color(0xFFD4D4D8),
      background: Color(0xFF000000),
      surface: Color(0xFF1C1C1E),
      mutedText: Color(0xFF8E8E93),
      descriptor: 'Apple Originals in 4K HDR',
    ),
    OttPlatform(
      id: 'sonyliv',
      name: 'SonyLIV',
      shortName: 'SonyLIV',
      apiBrand: 'sonyliv',
      color: Color(0xFFFF7A00),
      secondaryColor: Color(0xFFE11D48),
      background: Color(0xFF0A0A0E),
      surface: Color(0xFF171720),
      mutedText: Color(0xFF9CA3AF),
      descriptor: 'Originals · Live Sports',
    ),
    OttPlatform(
      id: 'discovery',
      name: 'Discovery+',
      shortName: 'Discovery+',
      apiBrand: 'discovery',
      color: Color(0xFF2175D9),
      secondaryColor: Color(0xFF0F4C99),
      background: Color(0xFF07111A),
      surface: Color(0xFF101E2C),
      mutedText: Color(0xFF8AA3BA),
      descriptor: 'Real Life Entertainment',
    ),
    OttPlatform(
      id: 'aha',
      name: 'aha',
      shortName: 'aha',
      apiBrand: 'aha',
      color: Color(0xFFFF5A1F),
      secondaryColor: Color(0xFFEA3800),
      background: Color(0xFF110805),
      surface: Color(0xFF1E100B),
      mutedText: Color(0xFFC29B8C),
      descriptor: '100% Telugu & Tamil',
    ),
    OttPlatform(
      id: 'live_tv',
      name: 'Live TV',
      shortName: 'Live TV',
      apiBrand: 'live_tv',
      color: Color(0xFF37E0C0),
      secondaryColor: Color(0xFF0EA5E9),
      background: Color(0xFF07060F),
      surface: Color(0xFF111522),
      mutedText: Color(0xFF94A3B8),
      descriptor: 'Live News, Sports & Channels',
      isLive: true,
    ),
  ];

  static OttPlatform byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.first);

  static const Map<String, List<String>> browseTabs = {
    'netflix': ['All', 'TV Shows', 'Movies', 'New & Popular', 'My List'],
    'prime': ['Home', 'Movies', 'TV shows', 'Kids'],
    'hotstar': ['For You', 'Movies', 'TV Shows', 'Sports', 'Disney', 'Kids', 'Sparks'],
    'sonyliv': ['All', 'Movies', 'TV Shows', 'Sports', 'Originals'],
    'discovery': ['Home', 'Movies', 'TV Series', 'Nature', 'True Crime', 'Science'],
    'aha': ['Home', 'Movies', 'Series', 'Originals', 'Tamil', 'Kids'],
  };

  static const List<String> zee5Universes = [
    'Premium',
    'Free 5',
    'KidZ',
    'TV',
    'Sports',
  ];

  static const List<Zee5LanguageOption> zee5Languages = [
    Zee5LanguageOption('all', 'All Languages'),
    Zee5LanguageOption('hi', 'Hindi'),
    Zee5LanguageOption('ta', 'Tamil'),
    Zee5LanguageOption('te', 'Telugu'),
    Zee5LanguageOption('mr', 'Marathi'),
    Zee5LanguageOption('bn', 'Bengali'),
    Zee5LanguageOption('kn', 'Kannada'),
    Zee5LanguageOption('ml', 'Malayalam'),
    Zee5LanguageOption('pa', 'Punjabi'),
  ];

  static OttTokens tokensFor(OttPlatform platform) {
    switch (platform.id) {
      case 'netflix':
        return const OttTokens(
          eyebrow: 'N SERIES · TOP PICK',
          subtitle: 'Unlimited films, TV programmes & Top 10',
          primaryAction: 'Play',
          heroRadius: 4,
          cardRadius: 4,
          buttonRadius: 3,
          detailSurface: Color(0xFF0E0E0E),
          heroSlidesCount: 5,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.underline,
        );
      case 'prime':
        return const OttTokens(
          eyebrow: 'INCLUDED WITH PRIME',
          subtitle: 'Amazon Originals & Blockbusters',
          primaryAction: 'Watch now',
          heroRadius: 12,
          cardRadius: 10,
          buttonRadius: 10,
          detailSurface: Color(0xFF0F171E),
          heroSlidesCount: 6,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.pill,
        );
      case 'hotstar':
        return const OttTokens(
          eyebrow: 'HOTSTAR SPECIALS',
          subtitle: 'Movies, Specials, Disney & Live Sports',
          primaryAction: 'Watch Now',
          heroRadius: 16,
          cardRadius: 12,
          buttonRadius: 10,
          detailSurface: Color(0xFF0B0D14),
          heroSlidesCount: 5,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.pill,
        );
      case 'zee5':
        return const OttTokens(
          eyebrow: 'ZEE5 ORIGINAL',
          subtitle: 'Stories Across India in 9 Languages',
          primaryAction: 'Watch Now',
          heroRadius: 16,
          cardRadius: 12,
          buttonRadius: 24,
          detailSurface: Color(0xFF0F0617),
          heroSlidesCount: 5,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.doubleRow,
        );
      case 'apple':
        return const OttTokens(
          eyebrow: 'APPLE ORIGINAL',
          subtitle: 'Critically Acclaimed Originals',
          primaryAction: 'Play',
          heroRadius: 20,
          cardRadius: 14,
          buttonRadius: 12,
          detailSurface: Color(0xFF080809),
          heroSlidesCount: 6,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.pill,
        );
      case 'sonyliv':
        return const OttTokens(
          eyebrow: 'LIV ORIGINAL',
          subtitle: 'Originals, Shows & Championship Sports',
          primaryAction: 'Watch Now',
          heroRadius: 14,
          cardRadius: 12,
          buttonRadius: 10,
          detailSurface: Color(0xFF0A0A0E),
          heroSlidesCount: 5,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.pill,
        );
      case 'discovery':
        return const OttTokens(
          eyebrow: 'DISCOVERY+ EXCLUSIVE',
          subtitle: 'Science, Adventure & True Stories',
          primaryAction: 'Watch Now',
          heroRadius: 12,
          cardRadius: 10,
          buttonRadius: 10,
          detailSurface: Color(0xFF07111A),
          heroSlidesCount: 5,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.pill,
        );
      case 'aha':
        return const OttTokens(
          eyebrow: 'AHA ORIGINAL',
          subtitle: '100% Telugu & Tamil Entertainment',
          primaryAction: 'Watch Now',
          heroRadius: 16,
          cardRadius: 12,
          buttonRadius: 12,
          detailSurface: Color(0xFF110805),
          heroSlidesCount: 5,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.pill,
        );
      case 'live_tv':
        return const OttTokens(
          eyebrow: 'LIVE BROADCAST',
          subtitle: '24/7 Channels & Live Streams',
          primaryAction: 'Watch Live',
          heroRadius: 14,
          cardRadius: 12,
          buttonRadius: 10,
          detailSurface: Color(0xFF07060F),
          heroSlidesCount: 4,
          cardAspectRatio: 16 / 9,
          tabStyle: OttTabStyle.pill,
        );
      default:
        return const OttTokens(
          eyebrow: 'FEATURED ON FLIXBOX',
          subtitle: 'All OTT & Non-OTT Cinema Picks',
          primaryAction: 'Watch Now',
          heroRadius: 16,
          cardRadius: 12,
          buttonRadius: 12,
          detailSurface: Color(0xFF0B0D17),
          heroSlidesCount: 8,
          cardAspectRatio: 2 / 3,
          tabStyle: OttTabStyle.chips,
        );
    }
  }

  static OttShimmerPalette shimmerFor(String platformId) {
    switch (platformId) {
      case 'netflix':
        return const OttShimmerPalette(
          base: Color(0xFF161616),
          elevated: Color(0x16FFFFFF),
          highlight: Color(0x14FFFFFF),
          accentSheen: Color(0x1AE50914),
        );
      case 'prime':
        return const OttShimmerPalette(
          base: Color(0xFF18222D),
          elevated: Color(0x288197A4),
          highlight: Color(0x17C3E2F4),
          accentSheen: Color(0x1F00A8E1),
        );
      case 'hotstar':
        return const OttShimmerPalette(
          base: Color(0xFF151A28),
          elevated: Color(0x268F98B2),
          highlight: Color(0x17A5C3FF),
          accentSheen: Color(0x1F1F80E0),
        );
      case 'zee5':
        return const OttShimmerPalette(
          base: Color(0xFF1B112B),
          elevated: Color(0x26B8A9D4),
          highlight: Color(0x17DABEFF),
          accentSheen: Color(0x24A26BFF),
        );
      case 'apple':
        return const OttShimmerPalette(
          base: Color(0xFF19191B),
          elevated: Color(0x17FFFFFF),
          highlight: Color(0x14FFFFFF),
          accentSheen: Color(0x10FFFFFF),
        );
      case 'sonyliv':
        return const OttShimmerPalette(
          base: Color(0xFF171722),
          elevated: Color(0x17FFFFFF),
          highlight: Color(0x16FFDCB9),
          accentSheen: Color(0x1FFF7A00),
        );
      case 'discovery':
        return const OttShimmerPalette(
          base: Color(0xFF101F2E),
          elevated: Color(0x288AA3BA),
          highlight: Color(0x17AFD7FF),
          accentSheen: Color(0x1F2175D9),
        );
      case 'aha':
        return const OttShimmerPalette(
          base: Color(0xFF21120C),
          elevated: Color(0x22FFC3A5),
          highlight: Color(0x17FFC8AF),
          accentSheen: Color(0x21FF5A1F),
        );
      case 'live_tv':
        return const OttShimmerPalette(
          base: Color(0xFF111625),
          elevated: Color(0x2694A3B8),
          highlight: Color(0x16B4F8EC),
          accentSheen: Color(0x1C37E0C0),
        );
      default:
        return const OttShimmerPalette(
          base: Color(0xFF131624),
          elevated: Color(0x17FFFFFF),
          highlight: Color(0x17D8B4FE),
          accentSheen: Color(0x218B5CF6),
        );
    }
  }
}
