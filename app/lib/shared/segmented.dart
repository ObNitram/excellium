import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'app_icons.dart';
import 'app_ink_well.dart';

class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.padding = 10,
    this.minSegmentWidth = 0,
    this.expanded = false,
  });

  /// The segments share all the available width.
  final bool expanded;

  /// 10 px by default, 14 px for Vrai / Faux.
  final double padding;
  final double minSegmentWidth;

  final List<({T value, String label, AppIconData? icon})> options;
  final T? selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.track,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final (index, option) in options.indexed) ...[
            if (index > 0) const SizedBox(width: 2),
            _flex(
              Semantics(
                button: true,
                selected: option.value == selected,
                // The shadow and the white fill share one decoration: a
                // BoxDecoration paints its shadow under the whole box, so a
                // shadow without a fill on top of it greys the segment.
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: option.value == selected ? AppColors.surface : null,
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: option.value == selected
                        ? AppShadows.segment
                        : null,
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: AppInkWell(
                      onTap: () => onSelected(option.value),
                      hoverColor: AppColors.hoverOnTint,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        height: AppSizes.smallControl,
                        constraints: BoxConstraints(minWidth: minSegmentWidth),
                        padding: EdgeInsets.symmetric(horizontal: padding),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (option.icon != null) ...[
                              AppIcon(
                                option.icon!,
                                size: 14,
                                color: AppColors.text,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              option.label,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.text,
                                fontWeight: option.value == selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _flex(Widget child) => expanded ? Expanded(child: child) : child;
}
