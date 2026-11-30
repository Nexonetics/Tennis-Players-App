import 'package:flutter/material.dart';

class CategoryOption {
  final String value;
  final String label;

  const CategoryOption({required this.value, required this.label});
}

/// Pill-style category toggle that enforces same-division matchups
/// (e.g. Men vs Men, Women vs Women, or ATP vs WTA).
class CategoryToggleBar extends StatelessWidget {
  final String selectedValue;
  final List<CategoryOption> options;
  final Color accentColor;
  final ValueChanged<String> onChanged;

  const CategoryToggleBar({
    super.key,
    required this.selectedValue,
    required this.options,
    required this.accentColor,
    required this.onChanged,
  });

  static const List<CategoryOption> menWomenOptions = [
    CategoryOption(value: 'men', label: 'Men'),
    CategoryOption(value: 'women', label: 'Women'),
  ];

  static const List<CategoryOption> atpWtaOptions = [
    CategoryOption(value: 'M', label: 'ATP (Men)'),
    CategoryOption(value: 'F', label: 'WTA (Women)'),
  ];

  static const List<CategoryOption> mFOptions = [
    CategoryOption(value: 'M', label: 'Men'),
    CategoryOption(value: 'F', label: 'Women'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: options.map((opt) {
          final isSelected = selectedValue == opt.value;
          return Expanded(
            child: Semantics(
              button: true,
              selected: isSelected,
              label: opt.label,
              child: GestureDetector(
                onTap: () {
                  if (!isSelected) onChanged(opt.value);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected ? accentColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Text(
                      opt.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isSelected ? Colors.white : Colors.grey[700],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
