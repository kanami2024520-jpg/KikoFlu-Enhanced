import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/models/work.dart';
import 'package:kikoeru_flutter/src/providers/work_card_display_provider.dart';
import 'package:kikoeru_flutter/src/providers/works_provider.dart';
import 'package:kikoeru_flutter/src/screens/work_card_display_settings_screen.dart';
import 'package:kikoeru_flutter/src/widgets/works_grid_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _work = Work(
  id: 1,
  title: 'A test work with a reasonably long title',
  name: 'Circle',
);

Widget _testApp(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: child,
    ),
  );
}

Future<void> _pumpAsyncPreferenceLoad(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'large card setting reduces grid column count without changing default',
      (tester) async {
    await tester.pumpWidget(
      _testApp(
        const MediaQuery(
          data: MediaQueryData(size: Size(400, 800)),
          child: WorksGridView(
            works: [_work],
            layoutType: LayoutType.bigGrid,
          ),
        ),
      ),
    );
    await _pumpAsyncPreferenceLoad(tester);

    expect(
      tester
          .widget<SliverGrid>(find.byType(SliverGrid))
          .gridDelegate,
      isA<SliverGridDelegateWithFixedCrossAxisCount>()
          .having((delegate) => delegate.crossAxisCount, 'crossAxisCount', 2),
    );

    final container =
        ProviderScope.containerOf(tester.element(find.byType(WorksGridView)));
    await container
        .read(workCardDisplayProvider.notifier)
        .updateCardSize(WorkCardSize.large);
    await tester.pump();

    expect(
      tester
          .widget<SliverGrid>(find.byType(SliverGrid))
          .gridDelegate,
      isA<SliverGridDelegateWithFixedCrossAxisCount>()
          .having((delegate) => delegate.crossAxisCount, 'crossAxisCount', 1),
    );
  });

  testWidgets('small grid keeps a distinct layout with extra large cards',
      (tester) async {
    await tester.pumpWidget(
      _testApp(
        const MediaQuery(
          data: MediaQueryData(size: Size(400, 800)),
          child: WorksGridView(
            works: [_work],
            layoutType: LayoutType.smallGrid,
          ),
        ),
      ),
    );
    await _pumpAsyncPreferenceLoad(tester);

    final container =
        ProviderScope.containerOf(tester.element(find.byType(WorksGridView)));
    await container
        .read(workCardDisplayProvider.notifier)
        .updateCardSize(WorkCardSize.extraLarge);
    await tester.pump();

    expect(
      tester
          .widget<SliverGrid>(find.byType(SliverGrid))
          .gridDelegate,
      isA<SliverGridDelegateWithFixedCrossAxisCount>()
          .having((delegate) => delegate.crossAxisCount, 'crossAxisCount', 2),
    );
  });

  testWidgets('uses the actual constrained width for narrow grid windows',
      (tester) async {
    final originalPhysicalSize = tester.view.physicalSize;
    final originalDevicePixelRatio = tester.view.devicePixelRatio;
    addTearDown(() {
      tester.view.physicalSize = originalPhysicalSize;
      tester.view.devicePixelRatio = originalDevicePixelRatio;
    });
    tester.view.physicalSize = const Size(300, 600);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      _testApp(
        const MediaQuery(
          data: MediaQueryData(size: Size(800, 600)),
          child: WorksGridView(
            works: [_work],
            layoutType: LayoutType.bigGrid,
          ),
        ),
      ),
    );
    await _pumpAsyncPreferenceLoad(tester);

    expect(
      tester
          .widget<SliverGrid>(find.byType(SliverGrid))
          .gridDelegate,
      isA<SliverGridDelegateWithFixedCrossAxisCount>()
          .having((delegate) => delegate.crossAxisCount, 'crossAxisCount', 1),
    );
    expect(find.byType(AspectRatio), findsOneWidget);
    expect(
      tester.widget<AspectRatio>(find.byType(AspectRatio)).aspectRatio,
      closeTo(4 / 3, 0.001),
    );
  });

  testWidgets('settings screen exposes card font family and size sliders',
      (tester) async {
    await tester.pumpWidget(_testApp(const WorkCardDisplaySettingsScreen()));
    await _pumpAsyncPreferenceLoad(tester);

    expect(find.text('Card font'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkCardDisplaySettingsScreen)),
    );
    final notifier = container.read(workCardDisplayProvider.notifier);
    await notifier.updateFontFamily('DejaVu Sans');
    await notifier.updateTitleFontScale(1.3);
    await notifier.updateBodyFontScale(0.9);
    await tester.pump();

    final settings = container.read(workCardDisplayProvider);
    expect(settings.fontFamily, 'DejaVu Sans');
    expect(settings.titleFontScale, closeTo(1.3, 0.001));
    expect(settings.bodyFontScale, closeTo(0.9, 0.001));
    expect(find.text('DejaVu Sans'), findsOneWidget);
  });
}
