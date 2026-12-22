import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum AttendanceNavTab {
  dashboard('Today', LucideIcons.layoutDashboard),
  attendance('Clock', LucideIcons.clock3),
  report('Reports', LucideIcons.chartNoAxesColumn),
  more('Home', LucideIcons.house);

  const AttendanceNavTab(this.title, this.icon);
  final String title;
  final IconData icon;
}

class AttendanceBottomNav extends StatelessWidget {
  final AttendanceNavTab activeTab;
  final ValueChanged<AttendanceNavTab> onTabSelected;
  final bool horizontal;
  const AttendanceBottomNav(
      {super.key,
      required this.activeTab,
      required this.onTabSelected,
      this.horizontal = false});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    Widget button(AttendanceNavTab tab) {
      final active = activeTab == tab;
      final color = active ? c.primary : c.onSurfaceVariant;
      final text = Text(tab.title,
          maxLines: 1,
          style: TextStyle(
              fontSize: horizontal ? 14 : 12,
              color: color,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500));
      final icon = Icon(tab.icon, size: horizontal ? 18 : 21, color: color);
      final tile = Semantics(
          selected: active,
          button: true,
          child: InkWell(
              onTap: () => onTabSelected(tab),
              child: Container(
                  alignment: Alignment.center,
                  padding:
                      EdgeInsets.symmetric(horizontal: horizontal ? 18 : 3),
                  decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(
                              width: 3,
                              color: horizontal && active
                                  ? color
                                  : Colors.transparent))),
                  child: horizontal
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [icon, const SizedBox(width: 9), text])
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                              AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 4),
                                  decoration: BoxDecoration(
                                      color: active
                                          ? c.primaryContainer
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(16)),
                                  child: icon),
                              const SizedBox(height: 3),
                              FittedBox(fit: BoxFit.scaleDown, child: text)
                            ]))));
      return horizontal ? tile : Expanded(child: tile);
    }

    final bar = Row(
        mainAxisSize: horizontal ? MainAxisSize.min : MainAxisSize.max,
        children: [for (final t in AttendanceNavTab.values) button(t)]);
    if (horizontal) return bar;
    return Material(
        color: c.surface,
        child: DecoratedBox(
            decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.outlineVariant))),
            child:
                SafeArea(top: false, child: SizedBox(height: 70, child: bar))));
  }
}
