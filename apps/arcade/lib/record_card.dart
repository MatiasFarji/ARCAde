import 'package:material_ui/material_ui.dart';

class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.child,
    this.selected = false,
    this.margin = const EdgeInsets.only(bottom: 8),
  });

  final Widget child;
  final bool selected;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: margin,
      elevation: 0,
      color: selected ? colors.primaryContainer : colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: child,
    );
  }
}
