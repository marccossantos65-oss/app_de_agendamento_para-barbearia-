import 'package:flutter/material.dart';

import '../app_identity.dart';

class AppColors {
  AppColors._();

  static Color get primary => AppIdentity.primary;
  static Color get surface => AppIdentity.surface;
  static Color get background => AppIdentity.background;
  static Color get secondary => AppIdentity.secondary;
  static Color get textPrimary => AppIdentity.textPrimary;
  static Color get textSecondary => AppIdentity.textSecondary;
  static Color get accent => AppIdentity.accent;
  static Color get divider => AppIdentity.divider;
  static Color get error => AppIdentity.error;
}
