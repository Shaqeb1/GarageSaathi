import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';

/// Controls one deliberate, single-use failure for the interactive demo.
///
/// The values passed to [onFailureModeChanged] are stable machine-readable
/// strings so repository fault injection can remain separate from this UI.
class DemoScenarioControls extends StatelessWidget {
  const DemoScenarioControls({
    super.key,
    required this.selectedFailureMode,
    required this.onFailureModeChanged,
  });

  static const String none = 'none';
  static const String slowNextRead = 'slow_next_read';
  static const String lostSaveAcknowledgement = 'lost_save_ack_after_commit';
  static const String staleNextWrite = 'stale_next_write';
  static const String denyNextWrite = 'deny_next_write';

  final String selectedFailureMode;
  final ValueChanged<String> onFailureModeChanged;

  static const List<({String value, String label})> _modes = [
    (value: none, label: 'None'),
    (value: slowNextRead, label: 'Slow next read (once)'),
    (value: staleNextWrite, label: 'Stale next write (once)'),
    (value: denyNextWrite, label: 'Denied next write (once)'),
    (value: lostSaveAcknowledgement, label: 'Lost save acknowledgement after commit (once)'),
  ];

  @override
  Widget build(BuildContext context) {
    final staffStyle = ClassicAreaStyle.forArea(ClassicArea.staff);
    final utilityStyle = ClassicAreaStyle.forArea(ClassicArea.utility);
    final selected = _modes.any((mode) => mode.value == selectedFailureMode)
        ? selectedFailureMode
        : none;

    return Card(
      color: staffStyle.tint,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: ClassicColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: ClassicColors.paper,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.science_outlined, color: staffStyle.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Demo scenario',
                        style: TextStyle(
                          color: staffStyle.accent,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Demo records use a fixed 12 Dec 2026 Asia/Kolkata baseline. Trigger one controlled failure on the next matching read or save.',
                        style: TextStyle(color: ClassicColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey(selected),
              initialValue: selected,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'One-shot failure mode',
                prefixIcon: Icon(Icons.tune, color: utilityStyle.accent),
                filled: true,
                fillColor: ClassicColors.paper,
                border: const OutlineInputBorder(),
              ),
              items: _modes.map((mode) => DropdownMenuItem<String>(
                value: mode.value,
                child: Text(mode.label, overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: (value) {
                if (value != null) onFailureModeChanged(value);
              },
            ),
            const SizedBox(height: 8),
            Semantics(
              label: 'Retry guidance',
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.replay_outlined, size: 18, color: utilityStyle.accent),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'If a save acknowledgement is lost, retry the same action with its original request key.',
                      style: TextStyle(color: ClassicColors.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
