import 'account_wallet_acceptance_project.dart';
import 'account_wallet_acceptance_session.dart';
import 'account_wallet_acceptance_wire.dart';

/// Actual wallet protocol; tool-owned fixture never overwrites user files.
Future<void> main(List<String> args) => accountWalletMain(args,
    AccountWalletKind.wallet, (context) => _Acceptance(context).execute());

class _Acceptance {
  final AccountWalletContext context;
  _Acceptance(this.context);
  AccountWalletSession get session => context.session;
  final List<AccountWalletServer> servers = [];
  final List<AccountWalletClient> clients = [];
  late AccountWalletServer login;
  late AccountWalletServer game;
  late AccountWalletClient loginClient;
  late String username;
  late String password;
  late String token;
  late int uid;
  final String suffix = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  Future<void> execute() async {
    context.details['boundaries'] = [
      'single-member-replica-set',
      'no-outbox-delivery',
      'no-failover',
      'no-kill-during-inflight-commit'
    ];
    await context.stage('start-actual-mains', () async {
      login = await start('LoginServer', 'LOGIN_SERVER_READY');
      game = await start('PrototypeServer', 'GAME_SERVER_READY');
    });
    loginClient = await client(login.port);
    username = 'wallet_$suffix';
    password = session.strongPassword();
    await context.stage('account-and-client-authority-boundaries', () async {
      await loginClient
          .ok('account.register', {'username': username, 'password': password});
      await authenticate();
      final peer = await client(game.port);
      uid = (await peer
          .ok('player.profile', {'sessionToken': token}))['playerId'] as int;
      final fields = {'sessionToken': token, 'currencyId': 'gold'};
      final initial = await peer.ok('wallet.query', fields);
      requireAccountWallet(
          initial['balanceMinor'] == 0, 'new wallet must be empty');
      await peer.error(
          'wallet.grant', {...fields, 'amountMinor': 100}, 'FORBIDDEN');
      await peer.error('wallet.query', {...fields, 'currencyId': 'unknown'},
          'WALLET_UNKNOWN_CURRENCY');
      await peer.error('wallet.result', {...fields, 'transactionId': 'missing'},
          'WALLET_RESULT_UNKNOWN');
      await peer.error('wallet.query', {...fields, 'sessionToken': 'invalid'},
          'SESSION_UNAVAILABLE');
    });
    await context.stage(
        'trusted-wallet-credit-replay-conflict-debit-and-rejection',
        trustedFixture);
    await authenticate();
    await context.stage('wallet-query-and-player-isolation', () async {
      await verifyWallet(await client(game.port));
      await otherPlayerIsolation();
    });
    await context.stage('restart-and-durable-replay', () async {
      await game.stop();
      game = await start('PrototypeServer', 'GAME_SERVER_READY');
      await authenticate();
      final restored = await client(game.port);
      final profile =
          await restored.ok('player.profile', {'sessionToken': token});
      requireAccountWallet(
          profile['playerId'] == uid, 'UID changed after game restart');
      await verifyWallet(restored);
      await trustedFixture();
      await verifyWallet(restored);
    });
    await context.stage('natural-shutdown-and-port-release', () async {
      for (final client in clients) {
        await client.close();
      }
      for (final server in servers.reversed) {
        await server.stop();
      }
    });
    context.checks.addAll([
      'postgresql-register-login',
      'redis-token-derived-uid',
      'client-grant-forbidden',
      'unknown-currency-denied',
      'unknown-result-not-failure',
      'invalid-token-denied',
      'trusted-credit-debit-replay-conflict-rejection',
      'wire-balance-and-receipt',
      'cross-player-receipt-isolation',
      'game-process-restart',
      'trusted-process-restart-replay'
    ]);
    context.checks.add('actual-main-natural-exit-and-ports-released');
  }

  Future<void> authenticate() async {
    final result = await loginClient
        .ok('account.login', {'username': username, 'password': password});
    token = result['sessionToken'] as String;
  }

  Future<void> verifyWallet(AccountWalletClient peer) async {
    final fields = {'sessionToken': token, 'currencyId': 'gold'};
    final balance = await peer.ok('wallet.query', fields);
    if (balance['balanceMinor'] != 70 || balance['accountVersion'] != 2) {
      throw StateError('wallet balance/version incorrect');
    }
    final receipt = await peer
        .ok('wallet.result', {...fields, 'transactionId': '$suffix-credit'});
    if (receipt['status'] != 'APPLIED' || receipt['balanceAfter'] != 100) {
      throw StateError('original receipt changed');
    }
    final rejected = await peer
        .ok('wallet.result', {...fields, 'transactionId': '$suffix-rejected'});
    if (rejected['status'] != 'REJECTED' ||
        rejected['reasonCode'] != 'WALLET_INSUFFICIENT_BALANCE') {
      throw StateError('rejected receipt missing');
    }
  }

  Future<void> otherPlayerIsolation() async {
    final name = 'other_$suffix';
    await loginClient
        .ok('account.register', {'username': name, 'password': password});
    final other = await loginClient
        .ok('account.login', {'username': name, 'password': password});
    final peer = await client(game.port);
    final fields = {
      'sessionToken': other['sessionToken'],
      'currencyId': 'gold'
    };
    final balance =
        await peer.ok('wallet.query', {...fields, 'playerId': '$uid'});
    if (balance['balanceMinor'] != 0)
      throw StateError('client UID accessed another wallet');
    await peer.error(
        'wallet.result',
        {...fields, 'transactionId': '$suffix-credit'},
        'WALLET_RESULT_UNKNOWN');
  }

  Future<void> trustedFixture() async {
    final file = await accountWalletFixture(
        'WalletAcceptanceFixture.java', context.details);
    final output = await session.runJava(context.project,
        context.environment.mongoPersistence(), file, ['$uid', suffix]);
    requireAccountWallet(output.split('\n').contains('TRUSTED_WALLET_OK'),
        'trusted wallet fixture marker absent');
  }

  Future<AccountWalletClient> client(int port) async {
    final result = await AccountWalletClient.connect(port, context);
    clients.add(result);
    return result;
  }

  Future<AccountWalletServer> start(String mainClass, String marker) async {
    final result =
        await session.server(context.project, context.environment, mainClass);
    servers.add(result);
    return result;
  }
}
