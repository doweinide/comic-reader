import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

Widget withForuiTheme(BuildContext context, Widget? child) =>
    AppUiTheme(child: FToaster(child: child!));

Finder findForuiTooltip(WidgetTester tester, String label) {
  final context = tester.element(find.byType(FToaster).first);
  return find.byWidgetPredicate((widget) {
    if (widget is! FTooltip) return false;
    final controller = FTooltipController(vsync: tester);
    final content = widget.tipBuilder(context, controller);
    controller.dispose();
    return content is Text && content.data == label;
  });
}
