import 'package:flutter/material.dart';

/// Renders [children] in a 1-column stack on narrow viewports and a
/// 2-column natural-height row grid when available width >= [breakpoint].
class ResponsiveTwoColumnGrid extends StatelessWidget {
  final List<Widget> children;
  final double breakpoint;
  final double horizontalSpacing;

  const ResponsiveTwoColumnGrid({
    super.key,
    required this.children,
    this.breakpoint = 740,
    this.horizontalSpacing = 14,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < breakpoint || children.length < 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );
        }

        final rows = <Widget>[];
        for (int i = 0; i < children.length; i += 2) {
          final hasSecond = i + 1 < children.length;
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: children[i]),
                SizedBox(width: horizontalSpacing),
                Expanded(child: hasSecond ? children[i + 1] : const SizedBox.shrink()),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}
