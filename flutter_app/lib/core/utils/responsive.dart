import 'package:flutter/material.dart';

enum DeviceFormFactor { mobile, tablet, desktop, tv }

class Responsive {
  Responsive._();

  static DeviceFormFactor of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = size.width;
    if (w >= 1440 && size.aspectRatio >= 1.55) return DeviceFormFactor.tv;
    if (w >= 1024) return DeviceFormFactor.desktop;
    if (w >= 640) return DeviceFormFactor.tablet;
    return DeviceFormFactor.mobile;
  }

  static bool isWideRail(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 1024;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 640;

  static double horizontalPadding(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w >= 1440) return 28;
    if (w >= 640) return 24;
    return 16;
  }

  static int gridCrossAxisCount(BuildContext context, {bool wideCards = false}) {
    final w = MediaQuery.sizeOf(context).width;
    if (wideCards) {
      if (w >= 1280) return 4;
      if (w >= 900) return 3;
      if (w >= 600) return 2;
      return 1;
    }
    if (w >= 1360) return 6;
    if (w >= 1024) return 5;
    if (w >= 768) return 4;
    if (w >= 540) return 3;
    return 2;
  }

  static double heroHeight(BuildContext context, {String platformId = 'desiflix'}) {
    final w = MediaQuery.sizeOf(context).width;
    if (platformId == 'netflix' || platformId == 'apple') {
      if (w >= 1024) return 500;
      if (w >= 640) return 460;
      return 380;
    }
    if (platformId == 'prime') {
      if (w >= 1024) return 410;
      if (w >= 640) return 370;
      return 270;
    }
    if (w >= 1024) return 460;
    if (w >= 640) return 410;
    return 300;
  }
}
