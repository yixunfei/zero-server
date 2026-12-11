import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const codec = BlueprintCodec();
  const base = BlueprintDocument(
    project: ProjectSpec(id: 'safe-draft', name: '安全草稿'),
  );
  const sentinel = 'never-persist-this-sentinel';

  void rejectsBoth(BlueprintDocument document) {
    final raw = jsonEncode(document.toJson());
    for (final operation in [
      () => codec.encode(document),
      () => codec.decode(raw)
    ]) {
      expect(operation, throwsA(isA<BlueprintSchemaException>()));
      try {
        operation();
      } on BlueprintSchemaException catch (error) {
        expect(error.toString(), isNot(contains(sentinel)));
      }
    }
  }

  test('rejects sensitive configuration records before encode and after import',
      () {
    rejectsBoth(BlueprintDocument(
      project: base.project,
      configuration: const [
        ConfigValue(
          path: 'auth.credential',
          type: 'string',
          value: sentinel,
          source: 'user',
          scope: ScopeKind.project,
          sensitive: true,
        ),
      ],
    ));
  });

  test('secret configuration paths cannot bypass safety by clearing sensitive',
      () {
    for (final field in [
      'mongo.password',
      'auth.credential',
      'auth.accessToken',
      'integration.api_key',
      'tls.private-key',
      'service.clientSecret',
    ]) {
      rejectsBoth(BlueprintDocument(
        project: base.project,
        configuration: [
          ConfigValue(
            path: field,
            type: 'string',
            value: sentinel,
            source: 'user',
            scope: ScopeKind.project,
          ),
        ],
      ));
    }
  });

  test('encode rejects nested secret keys as decode already does', () {
    for (final key in ['password', 'api_key', 'clientSecret', 'private_key']) {
      rejectsBoth(BlueprintDocument(
        project: base.project,
        extensions: {
          'connection': {key: sentinel},
        },
      ));
    }
  });

  test('syntax and header diagnostics never echo the supplied document', () {
    for (final source in [
      '{"unexpected":"$sentinel",',
      '{"schema":"$sentinel","schemaVersion":"1.0.0"}',
    ]) {
      try {
        codec.decode(source);
        fail('unsafe input unexpectedly decoded');
      } on BlueprintSchemaException catch (error) {
        expect(error.toString(), isNot(contains(sentinel)));
      }
    }
  });

  test('rejects source and repository URLs containing credentials', () {
    for (final url in [
      'https://user:$sentinel@repo.invalid/maven',
      'https://repo.invalid/maven?token=$sentinel',
      'https://repo.invalid/maven?API_KEY=$sentinel',
      'https://repo.invalid/maven?%70assword=$sentinel',
    ]) {
      rejectsBoth(BlueprintDocument(
        project: base.project,
        repositories: [RepositorySpec(id: 'external.repo', url: url)],
      ));
      rejectsBoth(BlueprintDocument(
        project: base.project,
        artifacts: [
          ArtifactSource(
            kind: SourceKind.github,
            id: 'external.source',
            version: 'v1',
            digest: 'sha256:example',
            license: 'MIT',
            url: url,
          ),
        ],
      ));
    }
  });

  test('rejects embedded database credentials in a configuration URI', () {
    for (final url in [
      'mongodb://user:$sentinel@localhost/game',
      'jdbc:postgresql://localhost/game?password=$sentinel',
    ]) {
      rejectsBoth(BlueprintDocument(
        project: base.project,
        configuration: [
          ConfigValue(
            path: 'stores.connection',
            type: 'URI+secretRef',
            value: url,
            source: 'user',
            scope: ScopeKind.project,
          ),
        ],
      ));
    }
  });

  test('rejects absolute local roots on ordinary persistence paths', () {
    for (final root in [
      r'C:\private\module',
      r'\\server\private',
      '/private/module'
    ]) {
      rejectsBoth(BlueprintDocument(
        project: base.project,
        artifacts: [
          ArtifactSource(
            kind: SourceKind.local,
            id: 'external.source',
            version: 'v1',
            digest: 'sha256:example',
            license: 'MIT',
            relativeRoot: root,
          ),
        ],
      ));
    }
  });

  test('source URL fields cannot hide local filesystem locations', () {
    for (final location in [
      'file:///C:/private/module',
      'C:/private/module',
      r'C:\private\module',
      '/private/module',
      r'\\server\private',
    ]) {
      rejectsBoth(BlueprintDocument(
        project: base.project,
        artifacts: [
          ArtifactSource(
            kind: SourceKind.local,
            id: 'local.source',
            version: 'v1',
            digest: 'sha256:example',
            license: 'MIT',
            relativeRoot: 'vendor',
            url: location,
          ),
        ],
      ));
      rejectsBoth(BlueprintDocument(
        project: base.project,
        repositories: [RepositorySpec(id: 'local.repo', url: location)],
      ));
    }
  });

  test('references and ordinary secret policy descriptions still round trip',
      () {
    final document = BlueprintDocument(
      project: base.project,
      configuration: const [
        ConfigValue(
          path: 'auth.providers[].credentialRef',
          type: 'secretRef',
          value: 'secret.auth-provider',
          source: 'user',
          scope: ScopeKind.project,
        ),
        ConfigValue(
          path: 'mongo.password',
          type: 'string',
          source: 'env:ZERO_MONGO_PASSWORD',
          scope: ScopeKind.project,
          sensitive: true,
        ),
        ConfigValue(
          path: 'auth.password.hashProfile',
          type: 'string',
          value: 'Argon2id',
          source: 'user',
          scope: ScopeKind.project,
        ),
      ],
      artifacts: const [
        ArtifactSource(
          kind: SourceKind.local,
          id: 'local.source',
          version: 'v1',
          digest: 'sha256:example',
          license: 'MIT',
          relativeRoot: 'vendor',
          credentialRef: 'secret.maven',
          metadata: {
            'secretRef': 'secret.integration',
            'environment': 'ZERO_API_KEY'
          },
        ),
      ],
      repositories: const [
        RepositorySpec(
          id: 'reviewed.repo',
          url: 'https://repo.invalid/maven?release=1',
          credentialRef: 'secret.maven',
        ),
      ],
    );
    final encoded = codec.encode(document);
    expect(codec.encode(codec.decode(encoded)), encoded);
  });
}
