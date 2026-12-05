import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../components/text/text_component.dart';
import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../models/state/state_change.dart';

/// One row in the state-change diff list. Shows the field path with an
/// operation icon (add / remove / change) and the old/new value(s) when
/// present.
class DiffRow extends StatelessWidget {
  final StateDiffEntry diff;

  const DiffRow({super.key, required this.diff});

  @override
  Widget build(BuildContext context) {
    Color opColor;
    IconData opIcon;
    switch (diff.operation) {
      case 'add':
        opColor = ColorTokens.success;
        opIcon = LucideIcons.plus;
        break;
      case 'remove':
        opColor = ColorTokens.error;
        opIcon = LucideIcons.minus;
        break;
      default:
        opColor = ColorTokens.warning;
        opIcon = LucideIcons.penLine;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: opColor.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: opColor.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(opIcon, size: 12, color: opColor),
              const SizedBox(width: 6),
              TextComponent(
                diff.path,
                style: chromeMono(
                  context,
                  size: 11,
                  color: opColor,
                  weight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: opColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: TextComponent(
                  diff.operation.toUpperCase(),
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                    color: opColor,
                  ),
                ),
              ),
            ],
          ),
          if (diff.oldValue != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextComponent('- ',
                    style: chromeMono(
                        context,
                        size: 11,
                        color: ColorTokens.error,
                        weight: FontWeight.w400,
                        )),
                Expanded(
                  child: TextComponent(
                    '${diff.oldValue}',
                    style: chromeMono(
                      context,
                      size: 11,
                      color: ColorTokens.error.withValues(alpha: 0.8),
                      weight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (diff.newValue != null) ...[
            const SizedBox(height: 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextComponent('+ ',
                    style: chromeMono(
                        context,
                        size: 11,
                        color: ColorTokens.success,
                        weight: FontWeight.w400,
                        )),
                Expanded(
                  child: TextComponent(
                    '${diff.newValue}',
                    style: chromeMono(
                      context,
                      size: 11,
                      color: ColorTokens.success.withValues(alpha: 0.8),
                      weight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}