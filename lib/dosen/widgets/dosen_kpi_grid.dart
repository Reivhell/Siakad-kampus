import 'package:flutter/material.dart';

import '../../admin/widgets/kpi_card.dart';

class DosenKpiItem {
  final IconData icon;
  final String label;
  final String value;
  final String sub;

  const DosenKpiItem({
    required this.icon,
    required this.label,
    required this.value,
    required this.sub,
  });
}

/// Grid KPI responsif: sebaris di layar lebar, kartu geser di HP.
class DosenKpiGrid extends StatelessWidget {
  final List<DosenKpiItem> items;

  const DosenKpiGrid({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 720) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: KpiCard(
                    icon: items[i].icon,
                    label: items[i].label,
                    value: items[i].value,
                    sub: items[i].sub,
                  ),
                ),
              ],
            ],
          );
        }
        return SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => SizedBox(
              width: 210,
              child: KpiCard(
                icon: items[i].icon,
                label: items[i].label,
                value: items[i].value,
                sub: items[i].sub,
              ),
            ),
          ),
        );
      },
    );
  }
}
