import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

void main() {
  test(
      'all providers share HTTP closure, entrypoint and complete ownership reports',
      () async {
    final root = Directory('../../../..').absolute.path;
    for (final provider in ['json', 'postgresql', 'mongo', 'redis']) {
      final module = 'zero-data-$provider';
      final modules = switch (provider) {
        'postgresql' => postgresqlDataRepositoryModules,
        'mongo' => mongoDataRepositoryModules,
        'redis' => redisDataRepositoryModules,
        _ => jsonDataRepositoryModules,
      };
      final snapshot = await RepositorySourceLoader(modules: [
        ...modules,
        ...documentHttpRepositoryModules
      ]).load(root,
          selected: [module, 'zero-data-json-http', 'zero-runtime-bootstrap']);
      final blueprint = BlueprintDocument(
        project: ProjectSpec(id: provider, name: provider),
        configuration: [
          for (final p in documentHttpRuntimeParameters)
            ConfigValue(
                path: p.path,
                type: p.type,
                value: p.path.endsWith('maxConnections') ? 2 : p.defaultValue,
                unit: p.unit,
                source: 'test',
                scope: ScopeKind.project)
        ],
        architecture: ArchitectureBlueprint(components: const [
          BlueprintObject(
              id: 'store',
              kind: 'component',
              name: 'Store',
              scope: ScopeKind.component),
        ], dataDomains: [
          BlueprintObject(
              id: 'data.players',
              kind: 'dataDomain',
              name: 'Players',
              scope: ScopeKind.dataDomain,
              attributes: {
                'store': provider,
                'implementationRef': module,
                'generationMode': 'runtime',
                'componentRef': 'store',
                'httpApiRef': 'zero-data-json-http',
                'httpAuthentication': 'service-bearer',
              })
        ]),
      );
      final catalog = builtInCatalog();
      final plan = const PrototypeComposer()
          .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
      final renderer = switch (provider) {
        'postgresql' => PostgresqlDataDomainProjectRenderer(snapshot),
        'mongo' => MongoDataDomainProjectRenderer(snapshot),
        'redis' => RedisDataDomainProjectRenderer(snapshot),
        _ => JsonDataDomainProjectRenderer(snapshot),
      };
      final project = DocumentHttpProjectRenderer(renderer)
          .render(blueprint, plan, catalog);
      final files = {
        for (final file in project.files) file.path: file.contents
      };
      expect(
          files[
              'src/main/java/group/zn/zero/prototype/DocumentHttpServer.java'],
          contains('ServiceTokenAuthentication.load'));
      expect(
          files[
              'src/main/java/group/zn/zero/prototype/DocumentHttpServer.java'],
          contains('127.0.0.1'));
      final server = files[
          'src/main/java/group/zn/zero/prototype/DocumentHttpServer.java']!;
      expect(server, contains('return open(port, api -> api);'));
      expect(
          server, contains('UnaryOperator<Function<String, String>> factory'));
      expect(server.indexOf('Objects.requireNonNull(factory'),
          lessThan(server.indexOf('ServiceTokenAuthentication.load')));
      expect(server.indexOf('factory.apply(storage::execute)'),
          greaterThan(server.indexOf('storage = new')));
      expect(server.indexOf('factory.apply(storage::execute)'),
          lessThan(server.indexOf('server.start()')));
      expect(server, contains('new DocumentHttpHandler(application, auth'));
      expect(
          server, contains('options.maxConnections(), options.closeMillis()'));
      expect(server.indexOf('DocumentHttpRuntimeOptions.loadResource'),
          lessThan(server.indexOf('ServiceTokenAuthentication.load')));
      expect(files['src/main/resources/document-http-runtime.properties'],
          contains('runtime.documentHttp.maxConnections=2\n'));
      expect(files['configuration/document-http.json'],
          contains('project-single-http-entrypoint'));
      expect(files['README.md'],
          contains('new YourDocumentService(api)::execute'));
      expect(files['pom.xml'], contains('zero-data-json-http/src/main/java'));
      expect(files['pom.xml'], isNot(contains('netty-transport-native-epoll')));
      expect(
          RegExp('<artifactId>junit-jupiter</artifactId>')
              .allMatches(files['pom.xml']!),
          hasLength(1));
      final pom = XmlDocument.parse(files['pom.xml']!).rootElement;
      XmlElement surefire(XmlElement scope) => scope
          .getElement('build')!
          .getElement('plugins')!
          .findElements('plugin')
          .singleWhere((plugin) =>
              plugin.getElement('artifactId')?.innerText ==
              'maven-surefire-plugin');
      expect(surefire(pom).getElement('configuration')?.getElement('argLine'),
          isNull);
      final qualityProfiles = pom
              .getElement('profiles')
              ?.findElements('profile')
              .where((profile) =>
                  profile.getElement('id')?.innerText == 'quality') ??
          const <XmlElement>[];
      if (provider == 'mongo') {
        expect(
            surefire(qualityProfiles.single)
                .getElement('configuration')!
                .getElement('argLine')!
                .innerText,
            startsWith('-javaagent:target/'));
      } else {
        expect(qualityProfiles, isEmpty);
      }
      expect(files['configuration/document-http.json'],
          contains('ZERO_DOCUMENT_HTTP_AUTH_FILE'));
      final ownership =
          jsonDecode(files['reports/file-ownership.json']!) as Map;
      expect(
          (ownership['files'] as List).map((value) => value['path']).toSet(),
          files.keys
              .where((path) => path != 'reports/file-ownership.json')
              .toSet());
      expect(
          (jsonDecode(files['reports/data-domain-implementation.json']!)
              as Map)['authentication'],
          'service-bearer-sha256-exact-domain-operation');
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
