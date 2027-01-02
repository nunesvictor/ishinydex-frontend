import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/features/spotlight/data/spotlight_index.dart';

/// O índice do Spotlight deste aparelho (#501).
final spotlightIndexProvider = Provider<SpotlightIndex>(
  (ref) => spotlightIndexFor(web: kIsWeb, platform: defaultTargetPlatform),
);
