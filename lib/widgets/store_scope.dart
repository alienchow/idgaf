import 'package:flutter/widgets.dart';

import '../state/gym_store.dart';

/// InheritedNotifier scope providing reactive access to [GymStore] across all
/// IronIQ screens and widgets.
class GymStoreScope extends InheritedNotifier<GymStore> {
  const GymStoreScope({
    super.key,
    required GymStore store,
    required super.child,
  }) : super(notifier: store);

  static GymStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<GymStoreScope>();
    assert(scope != null, 'No GymStoreScope found in widget tree.');
    return scope!.notifier!;
  }

  static GymStore read(BuildContext context) {
    final element =
        context.getElementForInheritedWidgetOfExactType<GymStoreScope>();
    final scope = element?.widget as GymStoreScope?;
    assert(scope != null, 'No GymStoreScope found in widget tree.');
    return scope!.notifier!;
  }

  static GymStore? maybeRead(BuildContext context) {
    final element =
        context.getElementForInheritedWidgetOfExactType<GymStoreScope>();
    final scope = element?.widget as GymStoreScope?;
    return scope?.notifier;
  }
}
