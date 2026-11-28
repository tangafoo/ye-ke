import 'package:flutter/foundation.dart';

class ProfileCopy {
  ProfileCopy._();

  static const String locOff = kIsWeb
      ? 'Turn off location sharing in browser settings'
      : 'Go to app settings to turn locating sharing off';

  static const String locOn = kIsWeb
      ? 'Allow location in browser settings'
      : 'Go to app settings to turn location sharing on';

  static const String notifOff = kIsWeb
      ? 'Turn off notifications under browser settings'
      : 'Go to app settings to turn notifications off';

  static const String notifOn = kIsWeb
      ? 'Allow notifications in browser settings'
      : 'Go to app settings to turn notifications on';
}
