import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';

import 'agent/platform_agent_bridge.dart';
import 'agent/web_agent_bridge.dart';
import 'app.dart';
import 'state/gym_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    SemanticsBinding.instance.ensureSemantics();
  }

  final store = GymStore();
  await store.init();

  registerWebAgentBridge(store.agentController);
  final platformBridge = PlatformAgentBridge(store.agentController);
  await platformBridge.attach();

  runApp(IronIQApp(store: store));
}
