import 'package:material_ui/material_ui.dart';

class ClientLookupResult extends StatelessWidget {
  const ClientLookupResult({
    super.key,
    required this.name,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.alternate = false,
  });

  final String name;
  final Widget subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final bool alternate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background =
        DialogTheme.of(context).backgroundColor ??
        (theme.useMaterial3
            ? theme.colorScheme.surfaceContainerHigh
            : theme.brightness == Brightness.dark
            ? Colors.grey.shade800
            : Colors.white);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Color.lerp(background, Colors.black, alternate ? .08 : .04),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          minLeadingWidth: 24,
          trailing: const SizedBox(width: 24),
          selected: selected,
          leading: Icon(
            selected
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
          ),
          title: Text(name, textAlign: TextAlign.center),
          subtitle: subtitle,
          onTap: onTap,
        ),
      ),
    );
  }
}
