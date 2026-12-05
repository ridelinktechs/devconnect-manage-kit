import 'package:flutter/material.dart';

import '../../../../core/theme/chrome_palette.dart';

/// Colored pill with a leading dot — used to label storage operations like
/// "PUT", "GET", "DELETE" with a tint color per operation.
class OpBadge extends StatelessWidget {
  final String label;
  final Color color;
  const OpBadge({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label.toUpperCase(),
            style: chromeMono(
              context,
              size: 11,
              color: color,
              weight: FontWeight.w700,
            ).copyWith(letterSpacing: 0.6),
          ),
        ],
      ),
    );
  }
}
