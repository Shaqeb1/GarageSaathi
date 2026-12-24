import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../core/theme/classic_theme.dart';
import '../core/l10n/app_localizations.dart';

String garageDate(String raw) {
  final date = DateTime.tryParse(raw);
  return date == null ? raw : DateFormat('d MMM yyyy').format(date);
}

class GarageTabs extends StatelessWidget {
  const GarageTabs(
      {super.key,
      this.primaryCount,
      this.filterLabel,
      required this.labels,
      required this.index,
      required this.onSelect,
      required this.color});
  final List<String> labels;
  final int? primaryCount;
  final String? filterLabel;
  final int index;
  final ValueChanged<int> onSelect;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child:
          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (var i = 0; i < (primaryCount ?? labels.length); i++)
          ChoiceChip(
              label: Text(labels[i]),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              selected: index == i,
              showCheckmark: false,
              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
              labelStyle: TextStyle(
                  color: index == i ? Colors.white : ClassicColors.ink,
                  fontWeight: FontWeight.w600),
              selectedColor: color,
              backgroundColor: ClassicColors.surface,
              side: BorderSide(color: index == i ? color : ClassicColors.line),
              onSelected: (selected) => onSelect(!selected && primaryCount != null ? 0 : i)),
        if (primaryCount != null && primaryCount! < labels.length) ...[
          PopupMenuButton<int>(
              tooltip: filterLabel,
              onSelected: onSelect,
              itemBuilder: (_) => [
                    for (final (i, label) in labels.indexed)
                      CheckedPopupMenuItem(value: i, checked: index == i, child: Text(label))
                  ],
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.tune_rounded, size: 20),
                    const SizedBox(width: 5),
                    Text(AppLocalizations.of(context).text('filter'),
                        style: const TextStyle(fontWeight: FontWeight.w600))
                  ]))),
          if (index >= primaryCount!)
            InputChip(
                label: Text(labels[index]),
                onDeleted: () => onSelect(0),
                backgroundColor: ClassicColors.jobsTint),
        ],
      ]));
}

typedef GarageStat = ({String label, String value, Color ink, Color tint});
GarageStat stat(String label, Object value,
        [Color ink = ClassicColors.blue, Color tint = ClassicColors.bluePale]) =>
    (label: label, value: '$value', ink: ink, tint: tint);

class GarageStats extends StatelessWidget {
  const GarageStats(this.items, {super.key});
  final List<GarageStat> items;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final min = MediaQuery.textScalerOf(context).scale(14) * 10;
        final columns = ((c.maxWidth + 10) / (min + 10)).floor().clamp(1, items.length);
        final width = (c.maxWidth - 10 * (columns - 1)) / columns;
        return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Wrap(spacing: 10, runSpacing: 10, children: [
              for (final item in items)
                Container(
                    width: width,
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                        color: ClassicColors.surface,
                        border: Border.all(color: ClassicColors.line),
                        borderRadius: BorderRadius.circular(16)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(item.label,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: ClassicColors.muted,
                              fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(item.value,
                          style: TextStyle(
                              fontSize: 21,
                              letterSpacing: -.4,
                              fontWeight: FontWeight.w700,
                              color: item.ink)),
                    ]))
            ]));
      });
}

class GarageHero extends StatelessWidget {
  const GarageHero(this.title, this.amount, this.caption, {super.key});
  final String title, amount, caption;
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
          gradient: ClassicColors.heroGradient, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Colors.white, fontSize: 15)),
        Text(amount,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w600,
                letterSpacing: -.6)),
        const SizedBox(height: 6),
        Text(caption, style: const TextStyle(color: Color(0xffd8dfdb), fontSize: 13))
      ]));
}
