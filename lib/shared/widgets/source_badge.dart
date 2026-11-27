import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';

/// Compact source/availability indicator badge.
///
/// Reflects MUSE's transparency principle: always show where a track or station
/// comes from (or when an item has metadata only without playable audio).
class SourceBadge extends StatelessWidget {
  const SourceBadge({
    required this.label,
    required this.accentColor,
    this.compact = false,
    super.key,
  });

  final String label;
  final Color accentColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? MuseSpacing.sm : 10,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.14),
        borderRadius: MuseSpacing.borderRadiusRound,
        border: Border.all(
          color: accentColor.withValues(alpha: 0.32),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: accentColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: MuseColors.textPrimary,
                fontSize: compact ? 10 : 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
