import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Search-first input for the doctor directory.
///
/// This widget only collects and reports the search text. It does not fetch
/// doctors or display a full directory; the parent screen decides when to call
/// the directory service (normally only after a non-empty query is entered).
class DoctorDirectorySearch extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final String hintText;
  final String? initialQuery;
  final bool enabled;

  const DoctorDirectorySearch({
    super.key,
    required this.onChanged,
    this.hintText =
        'Search by doctor, specialty, qualification or hospital',
    this.initialQuery,
    this.enabled = true,
  });

  @override
  State<DoctorDirectorySearch> createState() =>
      _DoctorDirectorySearchState();
}

class _DoctorDirectorySearchState extends State<DoctorDirectorySearch> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery ?? '');
    _focusNode = FocusNode();
  }

  @override
  void didUpdateWidget(covariant DoctorDirectorySearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery &&
        widget.initialQuery != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.initialQuery ?? '',
        selection: TextSelection.collapsed(
          offset: (widget.initialQuery ?? '').length,
        ),
      );
    }
  }

  void _handleChanged(String value) {
    setState(() {});
    widget.onChanged(value.trim());
  }

  void _clearSearch() {
    _controller.clear();
    widget.onChanged('');
    setState(() {});
    _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        enabled: widget.enabled,
        textInputAction: TextInputAction.search,
        autocorrect: false,
        onChanged: _handleChanged,
        onSubmitted: (value) => widget.onChanged(value.trim()),
        decoration: InputDecoration(
          hintText: widget.hintText,
          hintMaxLines: 2,
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: AppColors.textSecondary,
          ),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: widget.enabled ? _clearSearch : null,
                  icon: const Icon(Icons.close_rounded),
                  color: AppColors.textSecondary,
                ),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
        ),
      ),
    );
  }
}
