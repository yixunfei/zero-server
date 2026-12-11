import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  final original = {
    'sourceSha256': 'a' * 64,
    'objects': {'sender': 'port.sender', 'broker': 'broker.kafka'},
    'arrows': {'straight': 'link.straight'},
  };

  test('old reference provenance serializes without routes', () {
    final provenance = ReferenceMappingProvenance.fromJson(original);
    expect(provenance.toJson(), original);
    expect(provenance.mappedArrows, {'straight'});
  });

  test('reference paths retain both arrow IDs and their order', () {
    final document = {
      ...original,
      'routes': {'link.kafka': ['send', 'receive']},
    };
    final provenance = ReferenceMappingProvenance.fromJson(document);
    expect(provenance.toJson(), document);
    expect(provenance.mappedArrows, {'straight', 'send', 'receive'});
  });

  test('a role container keeps its canonical raw object and stays unique', () {
    final document = {
      ...original,
      'objects': {'loginLabel': 'role.login', 'redis': 'port.redis'},
      'roleContainers': {'loginBox': 'loginLabel'},
    };
    final provenance = ReferenceMappingProvenance.fromJson(document);
    expect(provenance.toJson(), document);
    expect(provenance.objects['loginLabel'], 'role.login');
    for (final containers in [
      {'loginLabel': 'loginLabel'},
      {'loginBox': 'role.login'},
      {'loginBox': 'otherBox', 'otherBox': 'loginLabel'},
      {'straight': 'loginLabel'},
    ]) {
      expect(
        () => ReferenceMappingProvenance.fromJson({
          ...document,
          'roleContainers': containers,
        }),
        throwsFormatException,
      );
    }
  });

  test('reference paths cannot reuse mapped arrows or semantic relations', () {
    for (final routes in [
      {'link.kafka': ['send', 'send']},
      {'link.kafka': ['send', 'straight']},
      {'link.kafka': ['send', 'sender']},
      {'link.straight': ['send', 'receive']},
      {'link.kafka': ['send']},
      {'link.kafka': ['send', 'receive'], 'link.other': ['also', 'receive']},
    ]) {
      expect(
        () => ReferenceMappingProvenance.fromJson({...original, 'routes': routes}),
        throwsFormatException,
      );
    }
  });

  test('a role container can retain an existing endpoint mapping', () {
    final document = {
      ...original,
      'objects': {'gameLabel': 'role.game', 'gameBox': 'port.game.logExport'},
      'roleContainers': {'gameBox': 'gameLabel'},
    };
    final provenance = ReferenceMappingProvenance.fromJson(document);
    expect(provenance.toJson(), document);
    expect(provenance.objects['gameBox'], 'port.game.logExport');
    expect(provenance.roleContainers['gameBox'], 'gameLabel');
  });
}
