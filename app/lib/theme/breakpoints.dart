import 'package:flutter/widgets.dart';

class Breakpoints {
  Breakpoints._();

  static const double compact = 600;

  static const double expanded = 840;

  static const double large = 1200;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= compact;

  static bool isiPad(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= expanded;
}

class ContentWidth {
  ContentWidth._();

  static const double card = 560;

  static const double chat = 720;

  static const double gutterMobile = 16;
  static const double gutterDesktop = 32;
}
