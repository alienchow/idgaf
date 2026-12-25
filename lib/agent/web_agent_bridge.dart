import 'agent_controller.dart';
import 'web_agent_bridge_stub.dart'
    if (dart.library.js_interop) 'web_agent_bridge_web.dart' as impl;

/// Registers `window.IronIQAgent` on Flutter Web (no-op on Android/VM) so
/// browser-based agents and Playwright UAT can inspect & drive the agent API.
void registerWebAgentBridge(AgentController controller) {
  impl.registerWebAgentBridgeImpl(controller);
}
