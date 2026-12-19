/// TV focus support (plan 123): the widgets that make the shared
/// UI operable with a remote control on the TV variant.
///
/// Two recurring problems on TV, both rooted in the D-pad being
/// the only input:
///
///  * A plain [TextField] opens the software keyboard the moment
///    it gains focus, which traps remote navigation: the keyboard
///    swallows the keys, and closing it returns focus to whatever
///    was focused before the field, so traversal cannot move past
///    the field at all (backlog 2026-11-21, Fire TV Stick report).
///    [AppTextField] keeps the standard field on the standard
///    variant and swaps in a focus-only shell on TV: focus shows
///    the value like a field but never opens the keyboard, and
///    pressing OK (or tapping) opens a dedicated edit dialog.
///    Closing the dialog returns focus to the field.
///
///  * A scroll view whose first or last element cannot take focus
///    can never be scrolled to that end with the D-pad, because
///    focus traversal is the only scroll driver on TV (the
///    settings screen's version footer was unreachable this way,
///    plan 121). [TvFocusAnchor] gives a display-only edge item
///    focus — and nothing else — so both ends of a scroll view
///    stay reachable. On the standard variant it is the identity.
///
///  * A dialog that opens with nothing inside it asking for focus
///    leaves the D-pad focus where it was — on the screen behind
///    the modal barrier — so the remote keeps operating the
///    background and the dialog cannot even be cancelled (plan
///    134: the Downloads candidate list). Dialogs therefore give
///    their primary action `autofocus` on the TV variant;
///    [isTvVariant] is how a dialog builder with no [WidgetRef]
///    at hand learns the variant. Destructive confirmations
///    autofocus their cancel action instead, so one stray OK
///    cannot carry the action out.
///
///  * A stock [Slider] spends every arrow key on its value,
///    up and down included, so D-pad traversal that lands on
///    one can never leave it — everything below the slider
///    is unreachable (plan 222, measured: only Tab escapes,
///    and a remote has no Tab). [AppSlider] keeps the stock
///    slider on the standard variant and, on TV, takes the
///    value from left / right only, leaving up / down to
///    traversal.
///
///  * D-pad traversal can only move to children a sliver has
///    laid out, so a long display-only stretch between two
///    focusable items stops traversal dead when the next
///    item sits beyond the scroll cache (measured on the
///    title detail, a ~750 px gap). Detail-shaped lists
///    therefore widen their cache on TV through
///    [tvScrollCacheExtent]; they are pages of text, so
///    laying the whole page out up front costs nothing
///    worth counting.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/variant.dart';

/// Whether the running app is the TV variant, read from a plain
/// [BuildContext] for code that holds no [WidgetRef] — dialog
/// builders and other free functions. The variant is chosen once
/// at startup, so a one-shot read is all a dialog needs when it
/// decides whether an element should ask for focus (see the
/// library comment).
///
/// Outside a [ProviderScope] there is no override to read; the
/// answer is then the standard variant — the same default
/// [appVariantProvider] declares for tests and headless contexts,
/// which are exactly the trees that run without a scope.
bool isTvVariant(BuildContext context) {
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(appVariantProvider).isTv;
  } on StateError {
    return false;
  }
}

/// A text field that behaves like a plain [TextField] on the
/// standard variant and like a focus-then-edit shell on TV.
///
/// Only the parameter subset the app actually uses is mirrored;
/// every call site passes its arguments through unchanged, so the
/// standard variant renders the exact same [TextField] as before.
///
/// TV semantics differ from a real field in two deliberate ways:
/// [onChanged] fires once, with the final value, when the edit
/// dialog is confirmed (not per keystroke), and [onSubmitted] is
/// not called — the dialog's confirm button plays that role, and
/// focus returns to the field afterwards instead of leaving it.
class AppTextField extends ConsumerWidget {
  const AppTextField({
    super.key,
    required this.controller,
    this.decoration = const InputDecoration(),
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.minLines,
    this.maxLines = 1,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.tvEditTitle,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final int? minLines;
  final int? maxLines;
  final bool autocorrect;
  final bool enableSuggestions;

  /// Title for the TV edit dialog when the decoration carries no
  /// label of its own (the DTCP paste fields label themselves
  /// outside the field). Falls back to the decoration's label,
  /// then its hint.
  final String? tvEditTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(appVariantProvider).isTv) {
      return TextField(
        controller: controller,
        decoration: decoration,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        autofocus: autofocus,
        minLines: minLines,
        maxLines: maxLines,
        autocorrect: autocorrect,
        enableSuggestions: enableSuggestions,
      );
    }
    return _TvTextFieldShell(
      controller: controller,
      decoration: decoration,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onChanged: onChanged,
      autofocus: autofocus,
      minLines: minLines,
      maxLines: maxLines,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      tvEditTitle: tvEditTitle,
    );
  }
}

/// The TV presentation of [AppTextField]: an [InputDecorator]
/// box that takes focus and shows the current value, but has no
/// editable text of its own, so the software keyboard never opens
/// during traversal. Activation (remote OK / enter / tap) opens
/// [_TvTextEditDialog].
class _TvTextFieldShell extends StatefulWidget {
  const _TvTextFieldShell({
    required this.controller,
    required this.decoration,
    required this.keyboardType,
    required this.textInputAction,
    required this.onChanged,
    required this.autofocus,
    required this.minLines,
    required this.maxLines,
    required this.autocorrect,
    required this.enableSuggestions,
    required this.tvEditTitle,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final int? minLines;
  final int? maxLines;
  final bool autocorrect;
  final bool enableSuggestions;
  final String? tvEditTitle;

  @override
  State<_TvTextFieldShell> createState() => _TvTextFieldShellState();
}

class _TvTextFieldShellState extends State<_TvTextFieldShell> {
  final _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    // The displayed value and the decoration's empty state follow
    // the controller, which the owner (or the edit dialog) writes.
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(_TvTextFieldShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openEditor() async {
    final original = widget.controller.text;
    final title =
        widget.tvEditTitle ??
        widget.decoration.labelText ??
        widget.decoration.hintText;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _TvTextEditDialog(
        title: title,
        initialValue: original,
        hintText: widget.decoration.hintText,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        autocorrect: widget.autocorrect,
        enableSuggestions: widget.enableSuggestions,
      ),
    );
    if (!mounted) return;
    if (result != null && result != original) {
      widget.controller.text = result;
      widget.onChanged?.call(result);
    }
    // The dialog held focus while it was up; put it back on this
    // field so traversal continues from where the user was.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = widget.controller.text;
    final minLines = widget.minLines ?? 1;
    final lineHeight =
        (theme.textTheme.titleMedium?.fontSize ?? 16) *
        (theme.textTheme.titleMedium?.height ?? 1.5);
    return FocusableActionDetector(
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _openEditor();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _openEditor,
        child: InputDecorator(
          decoration: widget.decoration,
          isFocused: _focused,
          isEmpty: text.isEmpty,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: minLines > 1 ? lineHeight * minLines : 0,
            ),
            child: Text(
              text,
              maxLines: widget.maxLines,
              overflow: (widget.maxLines ?? 1) == 1
                  ? TextOverflow.ellipsis
                  : TextOverflow.clip,
              softWrap: (widget.maxLines ?? 1) != 1,
            ),
          ),
        ),
      ),
    );
  }
}

/// The modal editor behind the TV field shell. Editing happens
/// here, where opening the software keyboard is the user's
/// explicit choice rather than a side effect of traversal.
/// Confirming returns the text; cancelling (or dismissing)
/// returns null and leaves the field untouched.
class _TvTextEditDialog extends StatefulWidget {
  const _TvTextEditDialog({
    required this.title,
    required this.initialValue,
    required this.hintText,
    required this.keyboardType,
    required this.textInputAction,
    required this.minLines,
    required this.maxLines,
    required this.autocorrect,
    required this.enableSuggestions,
  });

  final String? title;
  final String initialValue;
  final String? hintText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int? minLines;
  final int? maxLines;
  final bool autocorrect;
  final bool enableSuggestions;

  @override
  State<_TvTextEditDialog> createState() => _TvTextEditDialogState();
}

class _TvTextEditDialogState extends State<_TvTextEditDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: widget.title == null ? null : Text(widget.title!),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        autocorrect: widget.autocorrect,
        enableSuggestions: widget.enableSuggestions,
        decoration: InputDecoration(hintText: widget.hintText),
        onSubmitted: (_) => _confirm(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(onPressed: _confirm, child: const Text('決定')),
      ],
    );
  }
}

/// Gives a display-only widget focus — and only focus — on the
/// TV variant, so D-pad traversal (and with it, scrolling) can
/// reach it at the edge of a scroll view. The child renders
/// unchanged; a focus ring shows while the anchor holds focus.
/// On the standard variant this is the identity: no focus node,
/// no decoration, no traversal change.
class TvFocusAnchor extends ConsumerStatefulWidget {
  const TvFocusAnchor({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<TvFocusAnchor> createState() => _TvFocusAnchorState();
}

class _TvFocusAnchorState extends ConsumerState<TvFocusAnchor> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    // Outside a ProviderScope there is no variant to read;
    // that is the standard variant, as isTvVariant has it
    // (a display-only screen may build without a scope).
    bool isTv;
    try {
      isTv = ref.watch(appVariantProvider).isTv;
    } on StateError {
      isTv = false;
    }
    if (!isTv) return widget.child;
    final theme = Theme.of(context);
    return Focus(
      onFocusChange: (value) => setState(() => _focused = value),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: _focused ? theme.colorScheme.primary : Colors.transparent,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: widget.child,
      ),
    );
  }
}

/// The scroll cache extent a detail-shaped list uses on the
/// TV variant (see the library comment), or null — the
/// platform default — on the standard variant.
ScrollCacheExtent? tvScrollCacheExtent(BuildContext context) =>
    isTvVariant(context) ? const ScrollCacheExtent.pixels(3000) : null;

/// A slider that behaves like a plain [Slider] on the
/// standard variant and like a left / right value control
/// on TV, where up / down must stay with D-pad traversal
/// (see the library comment). Only the parameter subset
/// the app actually uses is mirrored.
///
/// TV semantics: while the slider holds focus, left and
/// right step the value by one division (a hold repeats),
/// reporting through [onChanged] per step and [onChangeEnd]
/// when the key is released — the same pair a drag reports.
/// The stock slider still draws the track and thumb, but
/// holds no focus of its own and takes no pointer input;
/// the wrapper's focus ring shows where the remote is.
class AppSlider extends ConsumerStatefulWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.label,
    required this.onChanged,
    this.onChangeEnd,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  ConsumerState<AppSlider> createState() => _AppSliderState();
}

class _AppSliderState extends ConsumerState<AppSlider> {
  bool _focused = false;

  /// The value the key steps are accumulating while a key
  /// is held: the parent may not have rebuilt with the
  /// reported value yet (the Jikkyo settings keep it in a
  /// draft), so stepping from [AppSlider.value] alone
  /// would report the same step again on every repeat.
  double? _keyValue;

  double get _step {
    final divisions = widget.divisions;
    if (divisions != null && divisions > 0) {
      return (widget.max - widget.min) / divisions;
    }
    return (widget.max - widget.min) / 20;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.arrowLeft &&
        key != LogicalKeyboardKey.arrowRight) {
      // Up / down belong to traversal; everything else
      // passes as it would past any other control.
      return KeyEventResult.ignored;
    }
    if (widget.onChanged == null) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      final value = _keyValue;
      _keyValue = null;
      if (value != null) widget.onChangeEnd?.call(value);
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final delta = key == LogicalKeyboardKey.arrowRight ? _step : -_step;
      final next = ((_keyValue ?? widget.value) + delta).clamp(
        widget.min,
        widget.max,
      );
      _keyValue = next;
      widget.onChanged!(next);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(appVariantProvider).isTv) {
      return Slider(
        value: widget.value,
        min: widget.min,
        max: widget.max,
        divisions: widget.divisions,
        label: widget.label,
        onChanged: widget.onChanged,
        onChangeEnd: widget.onChangeEnd,
      );
    }
    final theme = Theme.of(context);
    return Focus(
      canRequestFocus: widget.onChanged != null,
      skipTraversal: widget.onChanged == null,
      onFocusChange: (value) => setState(() => _focused = value),
      onKeyEvent: _onKeyEvent,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: _focused ? theme.colorScheme.primary : Colors.transparent,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: ExcludeFocus(
          child: IgnorePointer(
            child: Slider(
              value: (_keyValue ?? widget.value).clamp(widget.min, widget.max),
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              label: widget.label,
              onChanged: widget.onChanged,
            ),
          ),
        ),
      ),
    );
  }
}
