# Local game protocol scaffold.

__PROTOCOL_CODEC_ANNOTATION__

client_to_server:
  login(String accountId, String token, String traceId); // Login with local demo account.
  enterScene(long uid, String sceneId, String traceId); // Enter demo scene.
  move(long uid, String sceneId, int x, int y, String traceId); // Move in demo scene.

__PROTOCOL_CODEC_ANNOTATION__
server_to_client:
  loginResult(long uid, String accountId, String sessionId, String traceId);
  sceneResult(long uid, String sceneId, int x, int y);
