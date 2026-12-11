import 'package:prototype_infrastructure/src/service_runtime_social_java.dart';
import 'package:test/test.dart';

void main() {
  test('chat entry declares exact commands and rejects identity injection', () {
    expect(
        serviceChatOperationsJava,
        contains(
            'public JsonObject execute(final String subject, final JsonObject request)'));
    for (final fields in [
      'Set.of("operation", "channel", "operationId", "text")',
      'Set.of("operation", "channel", "afterSequence", "limit")',
      'Set.of("operation", "channel", "epoch", "operationId")',
    ]) {
      expect(serviceChatOperationsJava,
          contains('ServiceJson.keys(request, $fields)'));
    }
    expect(serviceChatOperationsJava,
        isNot(contains('string(request, "subject")')));
    expect(
        serviceChatOperationsJava, isNot(contains('string(request, "owner")')));
  });

  test('chat separates committed message from notification failure', () {
    expect(serviceChatOperationsJava,
        contains('CHAT_COMMITTED_NOTIFICATION_FAILED'));
    expect(serviceChatOperationsJava,
        contains('out.addProperty("committed", true)'));
    expect(serviceChatOperationsJava, contains('out.add("result", result)'));
    expect(serviceChatOperationsJava,
        contains('publishWatermark(chat.history(subject, channel, 0, 1))'));
    expect(serviceChatOperationsJava, contains('topics.publishAtVersion('));
    expect(serviceChatOperationsJava,
        contains('published.applied() ? "PUBLISHED" : "CURRENT_OR_NEWER"'));
    expect(serviceChatOperationsJava,
        contains('Integer.toString(published.acceptedSubscribers())'));
    expect(serviceChatOperationsJava,
        contains('Integer.toString(published.disconnectedSubscribers())'));
    expect(serviceChatOperationsJava, isNot(contains('topics.publish(')));
    expect(serviceChatOperationsJava, isNot(contains('failure.getMessage()')));
  });

  test('chat watermark is canonical and topic hashes whole validated channel',
      () {
    final watermark = serviceChatOperationsJava
        .split('private static JsonObject watermark(')[1]
        .split('private static JsonObject message(')[0];
    for (final field in ['epoch', 'channel', 'firstSequence', 'lastSequence']) {
      expect(watermark, contains('addProperty("$field"'));
    }
    expect(watermark, isNot(contains('messages')));
    expect(watermark, isNot(contains('text')));
    expect(
        serviceChatOperationsJava, contains('watermark(epoch, channel, 0, 0)'));
    expect(serviceChatOperationsJava,
        contains('MessageDigest.getInstance("SHA-256")'));
    expect(serviceChatOperationsJava, isNot(contains('substring(')));
  });

  test('friends commands use the existing owner with explicit strict versions',
      () {
    expect(
        serviceFriendshipOperationsJava,
        contains(
            'Set.of("operation", "target", "expectedVersion", "operationId")'));
    expect(serviceFriendshipOperationsJava,
        contains('Set.of("operation", "afterTarget", "limit")'));
    expect(serviceFriendshipOperationsJava,
        contains('Set.of("operation", "epoch", "operationId")'));
    expect(
        serviceFriendshipOperationsJava,
        contains(
            'ServiceJson.longValue(request, "expectedVersion", 0, Long.MAX_VALUE - 1)'));
    for (final operation in ['request', 'accept', 'remove']) {
      expect(
          serviceFriendshipOperationsJava,
          contains(
              'friends.$operation(subject, target, version, operationId)'));
    }
    expect(serviceFriendshipOperationsJava,
        isNot(contains('BoundedTopicSnapshots')));
    expect(serviceFriendshipOperationsJava, isNot(contains('Room')));
    expect(serviceFriendshipOperationsJava,
        isNot(contains('string(request, "subject")')));
    expect(serviceFriendshipOperationsJava,
        isNot(contains('failure.getMessage()')));
  });

  test(
      'both adapters preserve original receipt epoch and status without retries',
      () {
    for (final source in [
      serviceChatOperationsJava,
      serviceFriendshipOperationsJava
    ]) {
      expect(source, contains('result.addProperty("epoch", receipt.epoch())'));
      expect(source,
          contains('result.addProperty("status", receipt.status().name())'));
      expect(
          source, contains('result.addProperty("operationId", operationId)'));
      expect(source, isNot(contains('new Thread')));
      expect(source, isNot(contains('Executors.')));
      expect(source, isNot(contains('Thread.sleep')));
    }
  });
}
