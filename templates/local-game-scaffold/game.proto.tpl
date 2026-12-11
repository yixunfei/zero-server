// Version 1. Field numbers are a persisted wire contract; never reuse removed numbers.
syntax = "proto3";
package zero.localgame.v1;
option java_package = "__PACKAGE__.protobuf";
option java_outer_classname = "GameMessages";
option csharp_namespace = "Zero.LocalGame.V1";

message Login {
  string accountId = 1;
  string token = 2;
  string traceId = 3;
}

message EnterScene {
  int64 uid = 1;
  string sceneId = 2;
  string traceId = 3;
}

message Move {
  int64 uid = 1;
  string sceneId = 2;
  int32 x = 3;
  int32 y = 4;
  string traceId = 5;
}

message LoginResult {
  int64 uid = 1;
  string accountId = 2;
  string sessionId = 3;
  string traceId = 4;
}

message SceneResult {
  int64 uid = 1;
  string sceneId = 2;
  int32 x = 3;
  int32 y = 4;
}
