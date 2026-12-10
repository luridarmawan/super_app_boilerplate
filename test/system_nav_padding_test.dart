import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_app/shared/widgets/system_nav_padding.dart';

void main() {
  Future<double> height(WidgetTester tester) async {
    late double value;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            value = systemNavBarHeight(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return value;
  }

  testWidgets('systemNavBarHeight is the height of the system navigation bar', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);

    // Tanpa bilah navigasi.
    expect(await height(tester), 0);

    // Navigasi tiga tombol.
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    expect(await height(tester), 48);

    // Perangkat yang hanya melaporkan area gestur.
    tester.view.viewPadding = FakeViewPadding.zero;
    tester.view.padding = FakeViewPadding.zero;
    tester.view.systemGestureInsets = const FakeViewPadding(bottom: 24);
    expect(await height(tester), 24);
  });
}
