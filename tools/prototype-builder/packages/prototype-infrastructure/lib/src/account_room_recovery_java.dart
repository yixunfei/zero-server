/// 启动恢复编排；完整读取后仅在 owner 发布，不执行网络监听。
const accountRoomServiceRecoveryMethods = r'''
  /** 房间持久版本，仅由 owner 访问。 */
  private final Map<String, Long> roomVersions = new HashMap<>();

  /** 已提交存储但尚未确认结果的房间；owner 独占，后续编排必须先核对。 */
  private final java.util.Set<String> uncertainRooms = new java.util.HashSet<>();
  /** 在途房间写入；owner 独占，不用阻塞等待 IO。 */
  private final java.util.Set<String> savingRooms = new java.util.HashSet<>();

  /**
   * 提交已准备的隔离候选，确认后回到 owner 替换；包内编排入口，不记录命令或推送。
   * 调用方交出候选所有权后不得再修改；原实例必须仍是当前房间。
   * 生产编排须对 savingRooms/uncertainRooms 阻止后续同房间命令和断线修改。
   */
  CompletionStage<Void> commitCandidate(Room original, Room candidate,
      group.zn.zero.game.persistence.PersistentRooms store) {
    return commitCandidate(original, candidate, store, () -> { }, () -> { });
  }

  /** 保存与收据在同一 owner 完成任务内发布，避免两次排队之间插入其他命令。 */
  CompletionStage<ObjectNode> commitCommand(Room original, Room candidate,
      group.zn.zero.game.persistence.PersistentRooms store, String player, String commandId,
      String type, ObjectNode response) {
    ObjectNode receipt = response.deepCopy();
    CommandKey key = new CommandKey(candidate.id(), player, commandId);
    return commitCandidate(original, candidate, store, () -> {
          if (!identifier(player) || !identifier(commandId) || !identifier(candidate.id())
              || type == null || !type.startsWith("room.") || !receipt.path("ok").asBoolean()
              || !(type + ".response").equals(receipt.path("type").asText())
              || !commandId.equals(receipt.path("commandId").asText())
              || !candidate.id().equals(receipt.path("roomId").asText())
              || commands.containsKey(key) || commands.size() + savingRooms.size() >= 100000) {
            throw new IllegalStateException("command receipt admission rejected");
          }
        }, () -> publishCommand(key, type, receipt))
        .thenApply(ignored -> receipt.deepCopy()).toCompletableFuture().minimalCompletionStage();
  }

  /** onPublished 仅在确认保存且房间替换后由 owner 调用。 */
  private CompletionStage<Void> commitCandidate(Room original, Room candidate,
      group.zn.zero.game.persistence.PersistentRooms store, Runnable admission, Runnable onPublished) {
    if (original == candidate) return CompletableFuture.failedFuture(
        new IllegalArgumentException("candidate must be a distinct room instance"));
    java.util.Objects.requireNonNull(candidate, "candidate");
    java.util.Objects.requireNonNull(store, "store");
    return owner.submitValue(() -> prepareCandidate(original, candidate, admission))
        .whenComplete((ignored, error) -> {
          if (error != null) candidate.close();
        }).thenCompose(checkpoint -> persistCandidate(original, candidate, store, checkpoint, onPublished))
        .toCompletableFuture().minimalCompletionStage();
  }

  /** 保存已在 owner 接纳的检查点，完成后回同一 owner 发布；不再次执行准入。 */
  private CompletionStage<Void> persistCandidate(Room original, Room candidate,
      group.zn.zero.game.persistence.PersistentRooms store,
      group.zn.zero.game.persistence.RoomCheckpoint checkpoint,
      Runnable onPublished) {
    var published = new AtomicBoolean();
    return store.save(checkpoint).handle((saved, error) ->
        owner.<Void>submitValue(() -> {
          String id = checkpoint.id();
          savingRooms.remove(id);
          if (error != null || closed.get() || rooms.get(id) != original || !candidate.basedOn(original)) {
            uncertainRooms.add(id);
            candidate.close();
            if (error != null) throw new java.util.concurrent.CompletionException(error);
            throw new IllegalStateException("room changed while persistence was in flight");
          }
          rooms.put(id, candidate);
          published.set(true);
          candidate.releaseCandidateBaseline();
          roomVersions.put(id, saved.version());
          if (original != null) original.close();
          onPublished.run();
          return null;
        })).thenCompose(stage -> stage).whenComplete((ignored, error) -> {
          if (error != null && !published.get()) candidate.close();
        }).toCompletableFuture().minimalCompletionStage();
  }

  /** owner 独占：校验候选并捕获快照，同时登记在途占位；不执行 IO。 */
  private group.zn.zero.game.persistence.RoomCheckpoint prepareCandidate(
      Room original, Room candidate, Runnable admission) {
    String id = candidate.id();
    if (closed.get() || rooms.get(id) != original || !candidate.basedOn(original)
        || savingRooms.contains(id) || uncertainRooms.contains(id)) {
      candidate.close();
      throw new IllegalStateException("room write admission rejected");
    }
    admission.run();
    var checkpoint = candidate.checkpoint(roomVersions.getOrDefault(id, 0L), clock.getAsLong());
    savingRooms.add(id);
    return checkpoint;
  }

  /** 显式核对权威状态；仅完全一致时解除隔离，不替换状态或重试写入。 */
  CompletionStage<Boolean> reconcileUnchanged(String id,
      group.zn.zero.game.persistence.PersistentRooms store) {
    java.util.Objects.requireNonNull(store, "store");
    return owner.submitValue(() -> {
      if (closed.get() || savingRooms.contains(id) || !uncertainRooms.contains(id)) {
        throw new IllegalStateException("room is not available for reconciliation");
      }
      savingRooms.add(id);
      return rooms.get(id);
    }).thenCompose(original -> store.find(id).handle((found, error) -> owner.submitValue(() -> {
      savingRooms.remove(id);
      if (error != null) throw new java.util.concurrent.CompletionException(error);
      if (closed.get() || !uncertainRooms.contains(id)
          || rooms.get(id) != original) return false;
      boolean unchanged;
      if (original == null) {
        unchanged = found.isEmpty() && !roomVersions.containsKey(id);
      } else if (found.isPresent()) {
        var saved = found.orElseThrow();
        var current = original.checkpoint(roomVersions.getOrDefault(id, 0L), saved.checkpointAtMillis());
        unchanged = current.equals(saved);
      } else {
        unchanged = false;
      }
      if (unchanged) uncertainRooms.remove(id);
      return unchanged;
    })).thenCompose(stage -> stage)).toCompletableFuture().minimalCompletionStage();
  }

  /** 恢复完成标记，空库也只允许发布一次；owner 独占。 */
  private boolean recoveryPublished;

  /** 启动前恢复全部房间；调用方必须在监听前等待完成，失败不开放入口。 */
  public CompletionStage<Void> restoreRooms() {
    if (persistence == null) return CompletableFuture.failedFuture(
        new IllegalStateException("persistent rooms required for recovery"));
    return restoreRooms(persistence.rooms());
  }

  /** 同一启动读取与发布链；包内注入真实 Repository 服务用于集成验证。 */
  CompletionStage<Void> restoreRooms(group.zn.zero.game.persistence.PersistentRooms store) {
    return store.loadAll(100, 1024).thenCompose(this::installRecovered)
        .toCompletableFuture().minimalCompletionStage();
  }

  /** 将完整输入在 owner 上原子发布；包内入口支持启动编排验证，不执行存储 IO。 */
  CompletionStage<Void> installRecovered(java.util.List<group.zn.zero.game.persistence.RoomCheckpoint> checkpoints) {
    var input = java.util.List.copyOf(checkpoints);
    return owner.submitValue(() -> {
      if (closed.get() || recoveryPublished || !rooms.isEmpty() || !roomVersions.isEmpty()
          || !savingRooms.isEmpty() || !uncertainRooms.isEmpty() || input.size() > 1024) {
        throw new IllegalStateException("room recovery requires an empty open service");
      }
      Map<String, Room> recovered = new HashMap<>();
      Map<String, Long> versions = new HashMap<>();
      try {
        for (var checkpoint : input) {
          if (checkpoint.version() < 1) throw new IllegalArgumentException("stored version required");
          Room room = Room.recover(checkpoint, clock);
          if (recovered.putIfAbsent(checkpoint.id(), room) != null) {
            room.close();
            throw new IllegalStateException("duplicate recovered room");
          }
          versions.put(checkpoint.id(), checkpoint.version());
        }
      } catch (RuntimeException | Error failure) {
        recovered.values().forEach(Room::close);
        throw failure;
      }
      rooms.putAll(recovered);
      roomVersions.putAll(versions);
      recoveryPublished = true;
      return (Void) null;
    });
  }
''';

/// 持久房间适配方法；由既有 Room 模板承载，状态机仍唯一属于 zero-room。
const accountRoomRecoveryMethods = r'''
  /** 候选来源序号；普通新房间未关联已有实例。仅 owner 读写。 */
  private long candidateSourceSequence = -1;
  /** 候选准备时的连接映射，独立于候选后续换绑；不持久化。 */
  private Map<String, Channel> candidateSourceChannels = Map.of();

  /** 检查候选基线仍与原实例一致，owner 独占调用。 */
  boolean basedOn(Room original) {
    return original == null ? candidateSourceSequence == -1
        : candidateSourceSequence == original.backend.snapshot(original.id).sequence()
            && candidateSourceChannels.equals(original.channels);
  }

  /** 发布后释放旧连接引用，已发布实例不再具有待提交候选身份；owner 独占。 */
  void releaseCandidateBaseline() {
    candidateSourceSequence = -2;
    candidateSourceChannels = Map.of();
  }

  /** 从已验证检查点启动恢复，无连接；仅在监听启动前的 owner 使用。 */
  public static Room recover(group.zn.zero.game.persistence.RoomCheckpoint checkpoint,
      java.util.function.LongSupplier clock) {
    return new Room(checkpoint, clock, true);
  }

  /** 构建未发布候选或启动恢复实例；不执行 IO、不创建后台线程。 */
  private Room(group.zn.zero.game.persistence.RoomCheckpoint checkpoint,
      java.util.function.LongSupplier clock, boolean recovering) {
    this.clock = java.util.Objects.requireNonNull(clock, "clock");
    this.id = checkpoint.snapshot().roomId();
    this.capacity = checkpoint.snapshot().capacity();
    this.window = checkpoint.reconnectWindowMillis();
    if (capacity < 2 || capacity > 8 || window <= 0) {
      throw new IllegalArgumentException("checkpoint is outside room composition bounds");
    }
    this.creator = null;
    var state = recovering ? checkpoint.recoveryState()
        : new group.zn.zero.room.RoomRecoveryState(checkpoint.snapshot(), checkpoint.stats(), window);
    backend.restore(state.snapshot(), state.stats(), state.reconnectWindowMillis());
  }

  /** 导出同一 owner 提交的不可变候选；无 IO，时间必须由调用方显式捕获。 */
  public group.zn.zero.game.persistence.RoomCheckpoint checkpoint(long version, long capturedAtMillis) {
    return new group.zn.zero.game.persistence.RoomCheckpoint(id.value(), version,
        backend.snapshot(id), backend.stats(id), window, capturedAtMillis);
  }

  /** 创建隔离候选，复制连接映射而非共享映射；调用方负责关闭未采用候选。 */
  public Room candidate(long version, long capturedAtMillis) {
    Room candidate = new Room(checkpoint(version, capturedAtMillis), clock, false);
    candidate.candidateSourceSequence = backend.snapshot(id).sequence();
    candidate.candidateSourceChannels = Map.copyOf(channels);
    candidate.channels.putAll(channels);
    return candidate;
  }
''';
