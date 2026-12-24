import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'forui_overlays.dart';
import 'ui_popover_style.dart';

/// Shared control dimensions for toolbars, standard actions and touch targets.
enum UiControlSize {
  compact(32, 10, 5, 8, 16, FButtonSizeVariant.sm),
  regular(36, 12, 6, 8, 18, FButtonSizeVariant.md),
  prominent(44, 16, 8, 10, 20, FButtonSizeVariant.lg);

  const UiControlSize(
    this.extent,
    this._horizontalPadding,
    this._verticalPadding,
    this._radius,
    this._iconExtent,
    this._variant,
  );

  final double extent;
  final double _horizontalPadding, _verticalPadding, _radius, _iconExtent;
  final FButtonSizeVariant _variant;

  EdgeInsets get _padding => EdgeInsets.symmetric(
    horizontal: _horizontalPadding,
    vertical: _verticalPadding,
  );

  BorderRadius get _borderRadius => BorderRadius.circular(_radius);
}

/// Adds application sizing to native Forui buttons.
class UiButton extends StatelessWidget {
  const UiButton({
    super.key,
    this.child,
    this.onPressed,
    this.focusNode,
    this.leading,
    this.trailing,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.hoverBackgroundColor,
    this.borderColors,
    this.enabled = true,
    this.expands = false,
    this.size = UiControlSize.regular,
    this.borderRadius,
    this.mainAxisAlignment = MainAxisAlignment.center,
  }) : variant = FButtonVariant.primary;
  const UiButton.outline({
    super.key,
    this.child,
    this.onPressed,
    this.focusNode,
    this.leading,
    this.trailing,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.hoverBackgroundColor,
    this.borderColors,
    this.enabled = true,
    this.expands = false,
    this.size = UiControlSize.regular,
    this.borderRadius,
    this.mainAxisAlignment = MainAxisAlignment.center,
  }) : variant = FButtonVariant.outline;
  const UiButton.ghost({
    super.key,
    this.child,
    this.onPressed,
    this.focusNode,
    this.leading,
    this.trailing,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.hoverBackgroundColor,
    this.borderColors,
    this.enabled = true,
    this.expands = false,
    this.size = UiControlSize.regular,
    this.borderRadius,
    this.mainAxisAlignment = MainAxisAlignment.center,
  }) : variant = FButtonVariant.ghost;
  const UiButton.secondary({
    super.key,
    this.child,
    this.onPressed,
    this.focusNode,
    this.leading,
    this.trailing,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.hoverBackgroundColor,
    this.borderColors,
    this.enabled = true,
    this.expands = false,
    this.size = UiControlSize.regular,
    this.borderRadius,
    this.mainAxisAlignment = MainAxisAlignment.center,
  }) : variant = FButtonVariant.secondary;
  const UiButton.destructive({
    super.key,
    this.child,
    this.onPressed,
    this.focusNode,
    this.leading,
    this.trailing,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.hoverBackgroundColor,
    this.borderColors,
    this.enabled = true,
    this.expands = false,
    this.size = UiControlSize.regular,
    this.borderRadius,
    this.mainAxisAlignment = MainAxisAlignment.center,
  }) : variant = FButtonVariant.destructive;
  const UiButton.raw({
    super.key,
    this.child,
    this.onPressed,
    this.focusNode,
    this.leading,
    this.trailing,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.hoverBackgroundColor,
    this.borderColors,
    this.enabled = true,
    this.expands = false,
    this.size = UiControlSize.regular,
    this.borderRadius,
    this.mainAxisAlignment = MainAxisAlignment.center,
    this.variant = FButtonVariant.primary,
  });
  final Widget? child;
  final MainAxisAlignment mainAxisAlignment;
  final Widget? leading, trailing;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final double? width, height;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;
  final Color? backgroundColor, foregroundColor, hoverBackgroundColor;
  final ({Color? idle, Color hover})? borderColors;
  final bool enabled, expands;
  final FButtonVariant variant;
  final UiControlSize size;
  @override
  Widget build(BuildContext context) {
    final buttonStyle = _buttonStyle(
      context,
      variant,
      size,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      hoverBackgroundColor: hoverBackgroundColor,
      borderColors: borderColors,
      borderRadius: borderRadius,
    );
    final contentPadding = padding ?? size._padding;
    final constraints = BoxConstraints(minHeight: height ?? size.extent);
    if (expands) {
      return SizedBox(
        width: width,
        height: height == 0 ? null : height,
        child: FButton.raw(
          variant: variant,
          size: size._variant,
          style: buttonStyle,
          focusNode: focusNode,
          onPress: enabled ? onPressed : null,
          child: ConstrainedBox(
            constraints: constraints,
            child: Builder(
              builder: (context) {
                final data = FButtonData.of(context);
                final content = data.style.contentStyle;
                return Padding(
                  padding: contentPadding,
                  child: DefaultTextStyle.merge(
                    style: content.textStyle.resolve(data.variants),
                    child: IconTheme(
                      data: content.iconStyle.resolve(data.variants),
                      child: FInheritedCircularProgressStyle(
                        style: content.circularProgressStyle.resolve(
                          data.variants,
                        ),
                        child: leading == null && trailing == null
                            ? Align(
                                alignment:
                                    mainAxisAlignment == MainAxisAlignment.start
                                    ? AlignmentDirectional.centerStart
                                    : Alignment.center,
                                widthFactor: 1,
                                heightFactor: 1,
                                child: child,
                              )
                            : Row(
                                spacing: content.spacing,
                                mainAxisAlignment: mainAxisAlignment,
                                children: [
                                  ?leading,
                                  Expanded(
                                    child: child ?? const SizedBox.shrink(),
                                  ),
                                  ?trailing,
                                ],
                              ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: width,
      height: height == 0 ? null : height,
      child: FButton(
        variant: variant,
        size: size._variant,
        mainAxisSize: width == double.infinity
            ? MainAxisSize.max
            : MainAxisSize.min,
        mainAxisAlignment: mainAxisAlignment,
        style: buttonStyle.copyWith(
          contentStyle: buttonStyle.contentStyle.copyWith(
            constraints: constraints,
            padding: EdgeInsetsGeometryDelta.value(contentPadding),
          ),
        ),
        focusNode: focusNode,
        onPress: enabled ? onPressed : null,
        prefix: leading,
        suffix: trailing,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}

class UiIconButton extends StatelessWidget {
  const UiIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.enabled = true,
    this.hoverBackgroundColor,
    this.size = UiControlSize.regular,
  }) : variant = FButtonVariant.primary;
  const UiIconButton.outline({
    super.key,
    required this.icon,
    this.onPressed,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.enabled = true,
    this.hoverBackgroundColor,
    this.size = UiControlSize.regular,
  }) : variant = FButtonVariant.outline;
  const UiIconButton.ghost({
    super.key,
    required this.icon,
    this.onPressed,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.enabled = true,
    this.hoverBackgroundColor,
    this.size = UiControlSize.regular,
  }) : variant = FButtonVariant.ghost;
  const UiIconButton.secondary({
    super.key,
    required this.icon,
    this.onPressed,
    this.width,
    this.height,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.enabled = true,
    this.hoverBackgroundColor,
    this.size = UiControlSize.regular,
  }) : variant = FButtonVariant.secondary;
  final Widget icon;
  final VoidCallback? onPressed;
  final double? width, height;
  final EdgeInsetsGeometry? padding;
  final Color? backgroundColor, foregroundColor, hoverBackgroundColor;
  final bool enabled;
  final FButtonVariant variant;
  final UiControlSize size;
  @override
  Widget build(BuildContext context) {
    final style = _buttonStyle(
      context,
      variant,
      size,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      hoverBackgroundColor: hoverBackgroundColor,
    );
    return SizedBox(
      width: width ?? size.extent,
      height: height ?? size.extent,
      child: FButton.icon(
        variant: variant,
        size: size._variant,
        onPress: enabled ? onPressed : null,
        style: style.copyWith(
          iconContentStyle: style.iconContentStyle.copyWith(
            constraints: const BoxConstraints(),
            padding: EdgeInsetsGeometryDelta.value(
              padding ?? const EdgeInsets.all(6),
            ),
          ),
        ),
        child: icon,
      ),
    );
  }
}

/// Native Forui text field with application controller callbacks.
class UiInput extends StatelessWidget {
  const UiInput({
    super.key,
    this.controller,
    this.label,
    this.placeholder,
    this.leading,
    this.trailing,
    this.autofocus = false,
    this.filled = false,
    this.obscureText = false,
    this.onChanged,
    this.onSubmitted,
    this.keyboardType,
    this.inputFormatters,
    this.maxLength,
    this.textAlign = TextAlign.start,
    this.style,
    this.maxLines = 1,
    this.controlSize,
  });
  final TextEditingController? controller;
  final Widget? label, placeholder, leading, trailing;
  final bool autofocus, obscureText, filled;
  final ValueChanged<String>? onChanged, onSubmitted;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int? maxLength, maxLines;
  final TextAlign textAlign;
  final TextStyle? style;
  final UiControlSize? controlSize;
  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    const outline = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide.none,
    );
    final field = FTextField(
      control: FTextFieldControl.managed(
        controller: controller,
        onChange: (value) => onChanged?.call(value.text),
      ),
      label: label,
      hint: placeholder is Text ? (placeholder as Text).data : null,
      autofocus: autofocus,
      obscureText: obscureText,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      maxLength: maxLength,
      maxLines: maxLines,
      textAlign: textAlign,
      onSubmit: onSubmitted,
      style: FTextFieldStyleDelta.delta(
        color: filled ? FVariants.all(colors.muted) : null,
        border: filled
            ? FVariants(
                outline,
                variants: {
                  [.focused]: outline.copyWith(
                    borderSide: BorderSide(
                      color: colors.foreground.withValues(alpha: .22),
                    ),
                  ),
                },
              )
            : null,
        constraints: controlSize == null
            ? null
            : BoxConstraints(minHeight: controlSize!.extent),
        contentPadding: controlSize == null
            ? null
            : EdgeInsetsGeometryDelta.value(controlSize!._padding),
        contentTextStyle: style == null ? null : FVariants.all(style!),
      ),
      prefixBuilder: leading == null && controlSize == null
          ? null
          : (_, _, _) => ConstrainedBox(
              // InputDecorator's minimum height sizes the outer box only. Its
              // painted border also accounts for the height of the prefix icon.
              constraints: BoxConstraints(minHeight: controlSize?.extent ?? 0),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: controlSize?._horizontalPadding ?? 12,
                  end: leading != null && controlSize != null ? 6 : 0,
                ),
                child: Center(widthFactor: 1, heightFactor: 1, child: leading),
              ),
            ),
      suffixBuilder: trailing == null ? null : (_, _, _) => trailing!,
    );
    return filled
        ? InputDecorationTheme(
            data: const InputDecorationThemeData(),
            child: field,
          )
        : field;
  }
}

class UiOption<T> {
  const UiOption({required this.value, required this.child});
  final T value;
  final Widget child;
}

/// 36×22 的设计稿开关，保留 Forui 控件、键盘语义和 44px 触控区域。
class UiSwitch extends StatelessWidget {
  const UiSwitch({super.key, required this.value, this.onChange});

  final bool value;
  final ValueChanged<bool>? onChange;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChange == null ? null : () => onChange!(!value),
      child: Center(
        child: OverflowBox(
          minWidth: 59,
          maxWidth: 59,
          minHeight: 39,
          maxHeight: 39,
          child: Transform.scale(
            scale: 36 / 51,
            child: FSwitch(value: value, onChange: onChange),
          ),
        ),
      ),
    ),
  );
}

/// Uses a Forui select field or a compact toolbar menu.
class UiSelect<T> extends StatelessWidget {
  const UiSelect({
    super.key,
    this.initialValue,
    required this.options,
    required this.selectedOptionBuilder,
    this.onChanged,
    this.minWidth = 120,
    this.placeholder,
    this.padding,
    this.trailing,
    this.controlSize = UiControlSize.regular,
  });
  final T? initialValue;
  final List<UiOption<T>> options;
  final Widget Function(BuildContext, T) selectedOptionBuilder;
  final ValueChanged<T?>? onChanged;
  final double minWidth;
  final Widget? placeholder, trailing;
  final EdgeInsetsGeometry? padding;
  final UiControlSize controlSize;
  @override
  Widget build(BuildContext context) {
    if (minWidth == 0 && initialValue != null) {
      return UiMenu(
        menuAnchor: Alignment.bottomCenter,
        childAnchor: Alignment.topCenter,
        items: [
          for (final option in options)
            UiMenuItem(
              child: option.child,
              selected: initialValue == option.value,
              onPressed: () => onChanged?.call(option.value),
            ),
        ],
        builder: (context, menu) => UiButton.ghost(
          size: controlSize,
          padding: padding,
          trailing: trailing,
          onPressed: menu.toggle,
          child: selectedOptionBuilder(context, initialValue as T),
        ),
      );
    }
    String format(T value) {
      final selected = selectedOptionBuilder(context, value);
      if (selected is Text) return selected.data ?? '';
      return value.toString();
    }

    return SizedBox(
      width: minWidth,
      child: FSelect<T>.rich(
        style: FSelectStyleDelta.delta(
          contentStyle: FSelectContentStyleDelta.delta(
            decoration: uiPopoverDecoration(context),
            padding: const EdgeInsetsGeometryDelta.value(uiMenuPadding),
            sectionStyle: FSelectSectionStyleDelta.delta(
              itemStyle: uiMenuItemStyle(context),
            ),
          ),
        ),
        control: FSelectControl.managed(
          initial: initialValue,
          onChange: onChanged,
        ),
        format: format,
        hint: placeholder is Text ? (placeholder as Text).data : null,
        children: [
          for (final option in options)
            FSelectItem<T>(title: option.child, value: option.value),
        ],
      ),
    );
  }
}

/// Keep explicit foreground/background overrides paired across all button layouts.
FButtonStyle _buttonStyle(
  BuildContext context,
  FButtonVariant variant,
  UiControlSize size, {
  Color? backgroundColor,
  Color? foregroundColor,
  Color? hoverBackgroundColor,
  ({Color? idle, Color hover})? borderColors,
  BorderRadius? borderRadius,
}) {
  final colors = context.theme.colors;
  final radius = borderRadius ?? size._borderRadius;
  final disabledBackground = backgroundColor == null || backgroundColor.a == 0
      ? backgroundColor
      : colors.disable(backgroundColor);
  final base = context.theme.buttonStyles
      .resolve({variant, context.platformVariant})
      .resolve({size._variant, context.platformVariant});
  Decoration decorate(Decoration original, {Color? color, Color? border}) {
    if (original is ShapeDecoration) {
      return ShapeDecoration(
        color: color ?? original.color,
        gradient: original.gradient,
        image: original.image,
        shadows: original.shadows,
        shape: RoundedRectangleBorder(
          side: border != null
              ? BorderSide(color: border)
              : original.shape is OutlinedBorder
              ? (original.shape as OutlinedBorder).side
              : BorderSide.none,
          borderRadius: radius,
        ),
      );
    }
    final box = original is BoxDecoration ? original : const BoxDecoration();
    return box.copyWith(
      color: color,
      border: border == null ? null : Border.all(color: border),
      borderRadius: radius,
    );
  }

  final interactionColor =
      hoverBackgroundColor ??
      (backgroundColor != null && backgroundColor.a > 0
          ? colors.hover(backgroundColor)
          : variant == FButtonVariant.ghost
          ? colors.foreground.withValues(alpha: .075)
          : null);
  final content = base.contentStyle;
  final icon = base.iconContentStyle;
  final disabledForeground = foregroundColor == null
      ? null
      : colors.disable(foregroundColor);
  return base.copyWith(
    focusedOutlineStyle: base.focusedOutlineStyle.copyWith(
      borderRadius: radius,
      spacing: 1,
    ),
    decoration: FVariants.raw(
      decorate(
        base.decoration.base,
        color: backgroundColor,
        border: borderColors?.idle,
      ),
      {
        for (final entry in base.decoration.variants.entries)
          entry.key: decorate(entry.value),
        FTappableVariant.disabled: decorate(
          base.decoration.resolve({FTappableVariant.disabled}),
          color: disabledBackground,
        ),
        for (final state in [
          FTappableVariant.hovered,
          FTappableVariant.pressed,
        ])
          state: decorate(
            base.decoration.resolve({state}),
            color: interactionColor,
            border: borderColors?.hover,
          ),
      },
    ),
    contentStyle: content.copyWith(
      textStyle: FVariants.raw(
        content.textStyle.base.copyWith(color: foregroundColor),
        {
          for (final entry in content.textStyle.variants.entries)
            entry.key: entry.value.copyWith(color: disabledForeground),
        },
      ),
      iconStyle: FVariants.raw(
        content.iconStyle.base.copyWith(
          color: foregroundColor,
          size: size._iconExtent,
        ),
        {
          for (final entry in content.iconStyle.variants.entries)
            entry.key: entry.value.copyWith(
              color: disabledForeground,
              size: size._iconExtent,
            ),
        },
      ),
    ),
    iconContentStyle: icon.copyWith(
      iconStyle: FVariants.raw(
        icon.iconStyle.base.copyWith(
          color: foregroundColor,
          size: size._iconExtent,
        ),
        {
          for (final entry in icon.iconStyle.variants.entries)
            entry.key: entry.value.copyWith(
              color: disabledForeground,
              size: size._iconExtent,
            ),
        },
      ),
    ),
  );
}
