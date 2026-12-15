import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/widgets/file_explorer_tree_panel.dart';

Widget _testApp(Widget child) {
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: S.localizationsDelegates,
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: child),
  );
}

const _tree = [
  {
    'type': 'folder',
    'title': 'Disc 1',
    'children': [
      {
        'type': 'text',
        'title': 'script.txt',
        'hash': 'text',
      },
    ],
  },
];

void main() {
  testWidgets('renders header, progress, and current folder contents',
      (tester) async {
    String? openedPath;

    await tester.pumpWidget(
      _testApp(
        FileExplorerTreePanel(
          isLoading: false,
          empty: false,
          emptyMessage: 'No files',
          title: 'Resource Files',
          rootLabel: 'RJ123456',
          trailing: IconButton(
            icon: const Icon(Icons.translate),
            onPressed: () {},
          ),
          progressMessage: 'Translating 1/2',
          items: _tree,
          currentPath: '',
          onOpenFolder: (path) => openedPath = path,
          onNavigatePath: (_) {},
          onNavigateUp: () {},
          onFileTap: (_, __, ___) {},
        ),
      ),
    );

    expect(find.text('Resource Files'), findsOneWidget);
    expect(find.byIcon(Icons.translate), findsOneWidget);
    expect(find.text('Translating 1/2'), findsOneWidget);
    expect(find.text('Disc 1'), findsOneWidget);
    expect(find.text('script.txt'), findsNothing);

    await tester.tap(find.text('Disc 1'));
    expect(openedPath, 'Disc 1');
  });

  testWidgets('shows children and breadcrumb inside a folder',
      (tester) async {
    String? tappedTitle;
    String? navigatedPath;

    await tester.pumpWidget(
      _testApp(
        FileExplorerTreePanel(
          isLoading: false,
          empty: false,
          emptyMessage: 'No files',
          title: 'Resource Files',
          rootLabel: 'RJ123456',
          items: _tree,
          currentPath: 'Disc 1',
          onOpenFolder: (_) {},
          onNavigatePath: (path) => navigatedPath = path,
          onNavigateUp: () {},
          onFileTap: (_, title, __) => tappedTitle = title,
        ),
      ),
    );

    expect(find.text('Disc 1'), findsOneWidget);
    expect(find.text('script.txt'), findsOneWidget);
    expect(find.text('RJ123456'), findsOneWidget);

    await tester.tap(find.text('script.txt'));
    expect(tappedTitle, 'script.txt');

    await tester.tap(find.text('RJ123456'));
    expect(navigatedPath, '');
  });

  testWidgets('loading state hides panel content', (tester) async {
    await tester.pumpWidget(
      _testApp(
        const FileExplorerTreePanel(
          isLoading: true,
          empty: false,
          emptyMessage: 'No files',
          title: 'Resource Files',
          items: [],
          currentPath: '',
          onOpenFolder: _noopString,
          onNavigatePath: _noopString,
          onNavigateUp: _noopVoid,
          onFileTap: _noopTap,
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Resource Files'), findsNothing);
  });
}

void _noopString(String _) {}
void _noopVoid() {}

void _noopTap(dynamic _, String __, String ___) {}
