/// 房间持久恢复行为测试；由组合契约测试承载。
const accountRoomRecoveryTests = r'''  /** 候选直到仓库确认才可见，确认后版本与运行时同时发布。 */
  @Test void candidatePublicationWaitsForPersistence() {
    var pending = new java.util.concurrent.ConcurrentLinkedQueue<Runnable>();
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(pending::add);
        ThreadPoolExecutor owner = RuntimeResources.pool("commit-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("commit-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      for (String field : java.util.List.of("commandId", "roomId", "type")) {
        Room mismatched = new Room("committed-room", "player-one");
        ObjectNode wrong = mismatched.create(null, "create");
        wrong.put(field, "other-value");
        assertThrows(java.util.concurrent.CompletionException.class, () -> service.commitCommand(
            null, mismatched, store, "player-one", "create", "room.create", wrong).toCompletableFuture().join());
        assertTrue(pending.isEmpty());
      }
      Room candidate = new Room("committed-room", "player-one");
      ObjectNode sourceResponse = candidate.create(null, "create");
      var stage = service.commitCommand(null, candidate, store, "player-one", "create",
          "room.create", sourceResponse);
      sourceResponse.put("commandId", "caller-mutated");
      var committed = stage.toCompletableFuture();
      assertTrue(stage.toCompletableFuture().cancel(false));
      // dispatch 穿过同一 owner 队列，保证提交准备已经执行，而无需 sleep。
      ObjectNode before = response(service, command("room.snapshot", "before", "committed-room"));
      assertEquals("SERVER_BUSY", before.path("code").asText());
      assertFalse(committed.isDone());
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.installRecovered(java.util.List.of()).toCompletableFuture().join());
      Runnable write = pending.poll();
      assertTrue(write != null);
      write.run();
      ObjectNode returned = committed.join();
      assertTrue(returned.path("ok").asBoolean());
      assertEquals("create", returned.path("commandId").asText());
      returned.put("commandId", "returned-mutated");
      ObjectNode query = command("room.commandStatus", "query", "committed-room");
      query.put("queryCommandId", "create");
      ObjectNode receipt = response(service, query);
      assertEquals("create", receipt.path("result").path("commandId").asText());
      Room duplicate = candidate.candidate(1, System.currentTimeMillis());
      assertThrows(java.util.concurrent.CompletionException.class, () -> service.commitCommand(
          candidate, duplicate, store, "player-one", "create", "room.create",
          receipt.path("result").deepCopy()).toCompletableFuture().join());
      assertTrue(pending.isEmpty());
      ObjectNode after = response(service, command("room.snapshot", "after", "committed-room"));
      assertTrue(after.path("ok").asBoolean(), after.toString());
      var stored = store.find("committed-room").toCompletableFuture();
      pending.remove().run();
      assertEquals(1L, stored.join().orElseThrow().version());
    }
  }

  /** 保存期间原实例变化时不覆盖，记录已写入但房间进入核对状态。 */
  @Test void changedOriginalDuringWriteRejectsPublication() {
    var pending = new java.util.concurrent.ConcurrentLinkedQueue<Runnable>();
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(pending::add);
        ThreadPoolExecutor owner = RuntimeResources.pool("changed-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("changed-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      Room original = new Room("changed-room", "player-one");
      var created = service.commitCandidate(null, original, store).toCompletableFuture();
      response(service, command("room.snapshot", "first-barrier", "changed-room"));
      pending.remove().run();
      created.join();
      Room candidate = original.candidate(1, System.currentTimeMillis());
      var committing = service.commitCandidate(original, candidate, store).toCompletableFuture();
      response(service, command("room.snapshot", "second-barrier", "changed-room"));
      // owner 队列静止且存储暂停，注入未受门禁约束的原实例变化。
      original.apply("room.ready", "player-one", null, "advance");
      pending.remove().run();
      assertThrows(java.util.concurrent.CompletionException.class, committing::join);
      assertEquals(group.zn.zero.room.PlayerSlot.READY,
          original.checkpoint(1, System.currentTimeMillis()).snapshot().members().getFirst().slot());
      assertEquals("ROOM_PERSISTENCE_UNAVAILABLE", response(service,
          command("room.snapshot", "quarantined", "changed-room")).path("code").asText());
      var stored = store.find("changed-room").toCompletableFuture();
      pending.remove().run();
      assertEquals(2L, stored.join().orElseThrow().version());
      assertEquals(group.zn.zero.room.PlayerSlot.JOINED,
          stored.join().orElseThrow().snapshot().members().getFirst().slot());
    }
  }

  /** 保存后 owner 已关闭：提交记录保留，调用失败，候选释放，不能宣称数据库回滚。 */
  @Test void committedWriteSurvivesRejectedPublication() {
    var pending = new java.util.concurrent.ConcurrentLinkedQueue<Runnable>();
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(pending::add);
        ThreadPoolExecutor owner = RuntimeResources.pool("late-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("late-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      Room candidate = new Room("late-room", "player-one");
      var committing = service.commitCandidate(null, candidate, store).toCompletableFuture();
      assertEquals("SERVER_BUSY", response(service,
          command("room.snapshot", "barrier", "late-room")).path("code").asText());
      service.close();
      pending.remove().run();
      assertThrows(java.util.concurrent.CompletionException.class, committing::join);
      assertThrows(RuntimeException.class,
          () -> candidate.apply("room.ready", "player-one", null, "ready"));
      var stored = store.find("late-room").toCompletableFuture();
      pending.remove().run();
      assertEquals(1L, stored.join().orElseThrow().version());
    }
  }

  /** 关闭 owner 后提交失败也必须释放从未发布的候选。 */
  @Test void rejectedOwnerSubmissionClosesCandidate() {
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(Runnable::run);
        ThreadPoolExecutor owner = RuntimeResources.pool("rejected-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("rejected-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      service.close();
      Room candidate = new Room("rejected-room", "player-one");
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.commitCandidate(null, candidate, store).toCompletableFuture().join());
      assertThrows(RuntimeException.class,
          () -> candidate.apply("room.ready", "player-one", null, "ready"));
      assertTrue(store.find("rejected-room").toCompletableFuture().join().isEmpty());
    }
  }

  /** 原实例在准备后前进，陈旧候选不写库；重新准备后仍可提交。 */
  @Test void staleCandidateIsRejectedBeforeStorage() {
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(Runnable::run);
        ThreadPoolExecutor owner = RuntimeResources.pool("stale-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("stale-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      Room original = new Room("stale-room", "player-one");
      service.commitCandidate(null, original, store).toCompletableFuture().join();
      Room stale = original.candidate(1, System.currentTimeMillis());
      assertTrue(response(service, command("room.ready", "advance", "stale-room")).path("ok").asBoolean());
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.commitCandidate(original, stale, store).toCompletableFuture().join());
      assertEquals(1L, store.find("stale-room").toCompletableFuture().join().orElseThrow().version());
      Room fresh = original.candidate(1, System.currentTimeMillis());
      service.commitCandidate(original, fresh, store).toCompletableFuture().join();
      var saved = store.find("stale-room").toCompletableFuture().join().orElseThrow();
      assertEquals(2L, saved.version());
      assertEquals(group.zn.zero.room.PlayerSlot.READY, saved.snapshot().members().getFirst().slot());
      assertFalse(fresh.basedOn(null));
      assertFalse(fresh.basedOn(fresh));
      Room next = fresh.candidate(2, System.currentTimeMillis());
      service.commitCandidate(fresh, next, store).toCompletableFuture().join();
      assertEquals(3L, store.find("stale-room").toCompletableFuture().join().orElseThrow().version());
    }
  }

  /** 仅连接换绑也使旧候选过期，事件序号相同不足以证明基线一致。 */
  @Test void changedConnectionInvalidatesCandidate() {
    try (Room original = new Room("connection-room", "player-one")) {
      var first = new io.netty.channel.embedded.EmbeddedChannel();
      var replacement = new io.netty.channel.embedded.EmbeddedChannel();
      try {
        original.apply("room.snapshot", "player-one", first, "first");
        try (Room candidate = original.candidate(1, System.currentTimeMillis())) {
          long sequence = original.checkpoint(1, System.currentTimeMillis()).snapshot().sequence();
          assertTrue(candidate.basedOn(original));
          original.apply("room.snapshot", "player-one", replacement, "replace");
          assertEquals(sequence, original.checkpoint(1, System.currentTimeMillis()).snapshot().sequence());
          assertFalse(candidate.basedOn(original));
          assertEquals("player-one", original.disconnected(replacement, System.currentTimeMillis()));
        }
      } finally {
        first.finishAndReleaseAll();
        replacement.finishAndReleaseAll();
      }
    }
  }

  /** CAS 冲突保留旧房间，候选不发布，待核对标记阻止继续写入。 */
  @Test void failedCommitKeepsOriginalAndRejectsFurtherWrites() {
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(Runnable::run);
        ThreadPoolExecutor owner = RuntimeResources.pool("failed-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("failed-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      Room original = new Room("failed-room", "player-one");
      service.commitCandidate(null, original, store).toCompletableFuture().join();
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.commitCandidate(original, original, store).toCompletableFuture().join());
      assertTrue(response(service, command("room.snapshot", "still-open", "failed-room")).path("ok").asBoolean());
      assertEquals(1L, store.find("failed-room").toCompletableFuture().join().orElseThrow().version());
      // 模拟权威记录已前进；服务仍持有 version 1。
      store.save(original.checkpoint(1, System.currentTimeMillis())).toCompletableFuture().join();
      Room candidate = original.candidate(1, System.currentTimeMillis());
      candidate.apply("room.ready", "player-one", null, "ready");
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.commitCandidate(original, candidate, store).toCompletableFuture().join());
      ObjectNode snapshot = response(service, command("room.snapshot", "check", "failed-room"));
      assertEquals("ROOM_PERSISTENCE_UNAVAILABLE", snapshot.path("code").asText());
      assertEquals(group.zn.zero.room.PlayerSlot.JOINED,
          original.checkpoint(1, System.currentTimeMillis()).snapshot().members().getFirst().slot());
      assertFalse(service.reconcileUnchanged("failed-room", store).toCompletableFuture().join());
      Room retry = original.candidate(1, System.currentTimeMillis());
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.commitCandidate(original, retry, store).toCompletableFuture().join());
      assertEquals(2L, store.find("failed-room").toCompletableFuture().join().orElseThrow().version());
    }
  }

  /** 两个服务实例共享仓库：已确认提交可加载恢复，旧连接不参与重连。 */
  @Test void committedRoomLoadsIntoNewService() {
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(Runnable::run)) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      try (ThreadPoolExecutor owner = RuntimeResources.pool("first-owner", 1);
          ThreadPoolExecutor io = RuntimeResources.pool("first-token", 1);
          RoomService first = new RoomService(owner, io,
              token -> new TokenIdentity(token, Long.MAX_VALUE))) {
        Room room = new Room("roundtrip-room", "player-one");
        first.commitCandidate(null, room, store).toCompletableFuture().join();
      }
      try (ThreadPoolExecutor owner = RuntimeResources.pool("second-owner", 1);
          ThreadPoolExecutor io = RuntimeResources.pool("second-token", 1);
          RoomService second = new RoomService(owner, io,
              token -> new TokenIdentity(token, Long.MAX_VALUE))) {
        second.restoreRooms(store).toCompletableFuture().join();
        ObjectNode resumed = response(second, command("room.join", "resume", "roundtrip-room"));
        assertTrue(resumed.path("ok").asBoolean(), resumed.toString());
        assertTrue(resumed.path("resumed").asBoolean(), resumed.toString());
        // 此测试重连走显式内存模式，不能声称它已落库。
        assertEquals(1L, store.find("roundtrip-room").toCompletableFuture().join().orElseThrow().version());
      }
    }
  }

  /** 已有房间失败后权威状态未变，显式核对解除隔离后只提交一次。 */
  @Test void unchangedExistingRoomCanBeReconciled() {
    var reject = new java.util.concurrent.atomic.AtomicBoolean(false);
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(task -> {
          if (reject.get()) throw new java.util.concurrent.RejectedExecutionException("test write rejected");
          task.run();
        });
        ThreadPoolExecutor owner = RuntimeResources.pool("same-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("same-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      Room original = new Room("same-room", "player-one");
      service.commitCandidate(null, original, store).toCompletableFuture().join();
      Room failed = original.candidate(1, System.currentTimeMillis());
      ObjectNode failedResponse = failed.apply("room.ready", "player-one", null, "ready");
      reject.set(true);
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.commitCommand(original, failed, store, "player-one", "ready",
              "room.ready", failedResponse).toCompletableFuture().join());
      reject.set(false);
      assertTrue(service.reconcileUnchanged("same-room", store).toCompletableFuture().join());
      ObjectNode query = command("room.commandStatus", "query", "same-room");
      query.put("queryCommandId", "ready");
      assertEquals("COMMAND_UNKNOWN", response(service, query).path("code").asText());
      Room retry = original.candidate(1, System.currentTimeMillis());
      retry.apply("room.ready", "player-one", null, "ready");
      service.commitCandidate(original, retry, store).toCompletableFuture().join();
      var saved = store.find("same-room").toCompletableFuture().join().orElseThrow();
      assertEquals(2L, saved.version());
      assertEquals(group.zn.zero.room.PlayerSlot.READY, saved.snapshot().members().getFirst().slot());
    }
  }

  /** 新建写入失败后即使房间表为空，也必须先核对而非混入启动恢复。 */
  @Test void failedCreationPreventsRecoveryPublication() {
    var reject = new java.util.concurrent.atomic.AtomicBoolean(true);
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(
            task -> {
              if (reject.get()) throw new java.util.concurrent.RejectedExecutionException("test write rejected");
              task.run();
            });
        ThreadPoolExecutor owner = RuntimeResources.pool("uncertain-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("uncertain-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      Room candidate = new Room("uncertain-room", "player-one");
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.commitCandidate(null, candidate, store).toCompletableFuture().join());
      assertEquals("ROOM_PERSISTENCE_UNAVAILABLE", response(service,
          command("room.snapshot", "check", "uncertain-room")).path("code").asText());
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.installRecovered(java.util.List.of()).toCompletableFuture().join());
      reject.set(false);
      assertTrue(service.reconcileUnchanged("uncertain-room", store).toCompletableFuture().join());
      service.commitCandidate(null, new Room("uncertain-room", "player-one"), store).toCompletableFuture().join();
      assertEquals(1L, store.find("uncertain-room").toCompletableFuture().join().orElseThrow().version());
    }
  }

  /** 核对读取暂停时拒绝第二次核对，失败释放门禁后可显式重试。 */
  @Test void reconciliationIsSingleFlight() {
    var reject = new java.util.concurrent.atomic.AtomicBoolean(true);
    var pending = new java.util.concurrent.ConcurrentLinkedQueue<Runnable>();
    try (var factory = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(task -> {
          if (reject.get()) throw new java.util.concurrent.RejectedExecutionException("test rejected");
          pending.add(task);
        });
        ThreadPoolExecutor owner = RuntimeResources.pool("single-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("single-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          factory.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      assertThrows(java.util.concurrent.CompletionException.class, () -> service.commitCandidate(
          null, new Room("single-room", "player-one"), store).toCompletableFuture().join());
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.reconcileUnchanged("single-room", store).toCompletableFuture().join());
      reject.set(false);
      assertThrows(NullPointerException.class, () -> service.reconcileUnchanged("single-room", null));
      var first = service.reconcileUnchanged("single-room", store).toCompletableFuture();
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.reconcileUnchanged("single-room", store).toCompletableFuture().join());
      assertFalse(first.isDone());
      assertEquals(1, pending.size());
      pending.remove().run();
      assertTrue(first.join());
    }
  }

  /** 读取执行器拒绝时不完成恢复，显式重试可用仓库仍成功。 */
  @Test void failedRecoveryReadDoesNotPublish() {
    try (var failed = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(
            task -> { throw new java.util.concurrent.RejectedExecutionException("test read rejected"); });
        var available = group.zn.zero.data.envelope.EnvelopeRepositoryFactory.inMemory(Runnable::run);
        ThreadPoolExecutor owner = RuntimeResources.pool("read-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("read-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE));
        Room source = new Room("read-room", "player-one")) {
      var brokenStore = new group.zn.zero.game.persistence.PersistentRooms(
          failed.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.restoreRooms(brokenStore).toCompletableFuture().join());
      var store = new group.zn.zero.game.persistence.PersistentRooms(
          available.create(group.zn.zero.game.persistence.GameRepositories.ROOMS));
      store.save(source.checkpoint(0, System.currentTimeMillis())).toCompletableFuture().join();
      service.restoreRooms(store).toCompletableFuture().join();
      ObjectNode resumed = response(service, command("room.join", "resume", "read-room"));
      assertTrue(resumed.path("resumed").asBoolean(), resumed.toString());
    }
  }

  /** 恢复失败不发布前半批，成功后禁止重复恢复。 */
  @Test void recoveryPublicationIsAllOrNothing() {
    try (ThreadPoolExecutor owner = RuntimeResources.pool("restore-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("restore-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE));
        Room source = new Room("restored-room", "player-one")) {
      var checkpoint = source.checkpoint(1, System.currentTimeMillis());
      assertThrows(java.util.concurrent.CompletionException.class, () -> service.installRecovered(
          java.util.List.of(checkpoint, checkpoint)).toCompletableFuture().join());
      service.installRecovered(java.util.List.of(checkpoint)).toCompletableFuture().join();
      ObjectNode result = response(service, command("room.join", "resume", "restored-room"));
      assertTrue(result.path("ok").asBoolean(), result.toString());
      assertTrue(result.path("resumed").asBoolean());
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.installRecovered(java.util.List.of()).toCompletableFuture().join());
    }
  }

  /** 空库完成恢复也不得重复发布，防止启动状态被空 Map 混淆。 */
  @Test void emptyRecoveryIsPublishedOnlyOnce() {
    try (ThreadPoolExecutor owner = RuntimeResources.pool("empty-owner", 1);
        ThreadPoolExecutor io = RuntimeResources.pool("empty-token", 1);
        RoomService service = new RoomService(owner, io,
            token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      service.installRecovered(java.util.List.of()).toCompletableFuture().join();
      assertThrows(java.util.concurrent.CompletionException.class,
          () -> service.installRecovered(java.util.List.of()).toCompletableFuture().join());
    }
  }

''';
