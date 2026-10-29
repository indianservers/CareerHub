part of '../../main.dart';

/// Dispatch upstream public actions without logging cell keystrokes.
class PlacementGridShortcuts extends TrinaGridShortcut {
  const PlacementGridShortcuts({super.actions});
  @override
  bool handle({
    required TrinaKeyManagerEvent keyEvent,
    required TrinaGridStateManager stateManager,
    required HardwareKeyboard state,
  }) {
    for (final entry in actions.entries) {
      if (entry.key.accepts(keyEvent.event, state)) {
        entry.value.execute(keyEvent: keyEvent, stateManager: stateManager);
        return true;
      }
    }
    return false;
  }
}

class PlacementGridCallbackShortcut extends TrinaGridShortcutAction {
  final VoidCallback callback;
  const PlacementGridCallbackShortcut(this.callback);
  @override
  void execute({
    required TrinaKeyManagerEvent keyEvent,
    required TrinaGridStateManager stateManager,
  }) => callback();
}
