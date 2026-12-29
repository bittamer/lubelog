import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What time it is. Tests stop it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
