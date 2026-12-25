import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  testWidgets('IDGAF app mounts with 5-tab navigation shell', (tester) async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init();

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    expect(find.text('IDGAF'), findsOneWidget);
    expect(find.text('Workout'), findsOneWidget);
    expect(find.text('Routines'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Metrics'), findsOneWidget);
    expect(find.text('Coach'), findsOneWidget);
  });
}
