import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_state.dart';

final requiresSignInProvider = Provider<bool>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useSyntheticData || config.useDevAuth) {
    return false;
  }
  final userAsync = ref.watch(firebaseUserProvider);
  return userAsync.value == null;
});
