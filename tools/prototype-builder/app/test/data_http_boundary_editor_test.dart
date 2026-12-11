import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_builder_app/data_http_boundary_editor.dart';

void main() {
  testWidgets(
    'HTTP toggle explicitly binds all domains and preserves store configuration',
    (tester) async {
      var architecture = const ArchitectureBlueprint(
        dataDomains: [
          BlueprintObject(
            id: 'data.one',
            kind: 'dataDomain', scope: ScopeKind.dataDomain,
            name: 'One',
            attributes: {
              'store': 'Redis',
              'implementationRef': 'zero-data-redis',
            },
          ),
          BlueprintObject(
            id: 'data.two',
            kind: 'dataDomain', scope: ScopeKind.dataDomain,
            name: 'Two',
            attributes: {'store': 'Redis'},
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => DataHttpBoundaryEditor(
                architecture: architecture,
                onChanged: (value) => setState(() => architecture = value),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(
        architecture.dataDomains.every(
          (domain) =>
              domain.attributes['httpAuthentication'] == 'service-bearer',
        ),
        isTrue,
      );
      expect(architecture.dataDomains.first.attributes['store'], 'Redis');
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(
        architecture.dataDomains.every(
          (domain) => !domain.attributes.containsKey('httpApiRef'),
        ),
        isTrue,
      );
      expect(
        architecture.dataDomains.first.attributes['implementationRef'],
        'zero-data-redis',
      );
    },
  );
}
