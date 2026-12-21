import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/cloud/cloud_account.dart';
import 'package:smartdocs/data/team_sync.dart';
import 'package:smartdocs/platform/bridge_memory.dart';

import 'support/fake_cloud.dart';

const config = CloudConfig(url: 'https://proj.supabase.test', key: 'sb_publishable_test');
const owner = '11111111-1111-1111-1111-111111111111';
const helper = '22222222-2222-2222-2222-222222222222';
const wsId = '33333333-3333-3333-3333-333333333333';
final token = 'a' * 64;

void stubWorkspace(FakeCloud cloud) {
  cloud
    ..on('GET /auth/v1/user', {'id': owner, 'email': 'Owner@Example.test'})
    ..on('GET /rest/v1/workspaces', [
      {'id': wsId, 'kind': 'company', 'name': 'Example Trading', 'seat_limit': 10},
    ])
    ..on('POST /rest/v1/rpc/list_members', [
      {'user_id': owner, 'email': 'owner@example.test', 'role': 'owner', 'joined_at': '2026-12-20T10:00:00Z'},
      {'user_id': helper, 'email': 'helper@example.test', 'role': 'uploader', 'joined_at': '2026-12-20T11:00:00Z'},
    ])
    ..on('GET /rest/v1/invitations', [
      {'id': 'inv1', 'email_normalized': 'new@example.test', 'role': 'viewer', 'expires_at': '2026-12-27T10:00:00Z'},
      {'id': 'inv2', 'email_normalized': 'old@example.test', 'role': 'viewer', 'expires_at': '2026-12-01T10:00:00Z'},
    ])
    ..on('GET /rest/v1/audit_events', [
      {
        'action': 'member.join',
        'actor_user_id': helper,
        'resource_id': helper,
        'detail': {'role': 'uploader'},
        'occurred_at': '2026-12-20T11:00:00Z',
      },
    ]);
}

DateTime now() => DateTime.utc(2026, 12, 20, 12);

void main() {
  test('without a server address sign-in is unavailable', () {
    final account = CloudAccount(MemoryBridge(), config: CloudConfig.none, transport: FakeCloud());
    expect(account.state, CloudState.unavailable);
  });

  test('sends a sign-in link that comes back to this page', () async {
    final bridge = MemoryBridge()..pageUrl = 'https://files.example.test/?x=1#top';
    final cloud = FakeCloud()..on('POST /auth/v1/otp', {});
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);

    expect(await account.sendLink('not-an-email'), contains('email'));
    expect(cloud.calls, isEmpty);

    final message = await account.sendLink(' Owner@Example.test ');
    expect(message, contains('owner@example.test'));
    expect(account.state, CloudState.linkSent);
    expect((cloud.bodies['POST /auth/v1/otp'] as Map)['email'], 'owner@example.test');
  });

  test('explains when the built-in mail server will not send to an address', () async {
    final cloud = FakeCloud()
      ..on('POST /auth/v1/otp', {'code': 400, 'error_code': 'email_address_not_authorized', 'msg': 'Email address "x" cannot be used'}, status: 400);
    final account = CloudAccount(MemoryBridge(), config: config, transport: cloud, clock: now);
    final message = await account.sendLink('someone@example.test');
    expect(message, contains('SMTP'));
    expect(account.state, CloudState.signedOut);
  });

  test('says plainly when an address is refused', () async {
    final cloud = FakeCloud()
      ..on('POST /auth/v1/otp', {'code': 400, 'error_code': 'email_address_invalid', 'msg': 'Email address "x" is invalid'}, status: 400);
    final account = CloudAccount(MemoryBridge(), config: config, transport: cloud, clock: now);
    expect(await account.sendLink('someone@example.test'), contains('ঠিকানাটা আবার দেখুন'));
  });

  test('signs in from the link, tidies the address and loads the workspace', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT&token_type=bearer&type=magiclink';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);

    final message = await account.start();
    expect(message, contains('owner@example.test'));
    expect(bridge.pageUrl, 'https://files.example.test/');
    expect(account.state, CloudState.signedIn);
    expect(account.workspace!.name, 'Example Trading');
    expect(account.myRole, 'owner');
    expect(account.canManage, isTrue);
    expect(account.assignableRoles, ['admin', 'uploader', 'viewer']);
    expect(account.members, hasLength(2));
    expect(account.invites.map((i) => i.email), ['new@example.test'], reason: 'expired invites are hidden');
    expect(account.events.single.actor, 'helper@example.test');
    expect(cloud.auth['GET /rest/v1/workspaces'], 'Bearer AT');

    // The session survives a reload.
    final again = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    expect(again.state, CloudState.signedIn);
    expect(again.email, 'owner@example.test');
  });

  test('an invite link is kept until sign-in, then accepted', () async {
    final bridge = MemoryBridge()..pageUrl = 'https://files.example.test/?invite=$token';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    cloud.on('POST /rest/v1/rpc/accept_invitation', wsId);

    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    final first = await account.start();
    expect(first, contains('ডাকা হয়েছে'));
    expect(account.hasPendingInvite, isTrue);
    expect(bridge.pageUrl, 'https://files.example.test/', reason: 'the token leaves the address bar');

    bridge.pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final reloaded = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    final second = await reloaded.start();
    expect(second, contains('যোগ দিয়েছেন'));
    expect((cloud.bodies['POST /rest/v1/rpc/accept_invitation'] as Map)['p_token'], token);
    expect(reloaded.hasPendingInvite, isFalse);
  });

  test('an invite for another email stays for the right account', () async {
    final bridge = MemoryBridge()
      ..settings['cloud.invite.v1'] = token
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    cloud.on('POST /rest/v1/rpc/accept_invitation', {'message': 'invitation_email_mismatch'}, status: 403);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    expect(await account.start(), contains('অন্য email'));
    expect(account.hasPendingInvite, isTrue);
  });

  test('makes an invite link for the chosen role and explains a full workspace', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    await account.start();

    cloud.on('POST /rest/v1/rpc/create_invitation', token);
    final message = await account.invite('New@Example.test', 'viewer');
    expect(message, contains('new@example.test'));
    expect(account.lastInviteLink, 'https://files.example.test/?invite=$token');
    expect(cloud.bodies['POST /rest/v1/rpc/create_invitation'],
        {'p_workspace_id': wsId, 'p_email': 'new@example.test', 'p_role': 'viewer'});

    cloud.on('POST /rest/v1/rpc/create_invitation', {'code': 'P0001', 'message': 'seat_limit_reached'}, status: 400);
    expect(await account.invite('more@example.test', 'viewer'), contains('জায়গা নেই'));
  });

  test('renews an expired token once and retries', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    await account.start();

    var first = true;
    cloud.handlers['GET /rest/v1/workspaces'] = (uri, headers, body) {
      if (first) {
        first = false;
        return const CloudReply(401, '{"message":"JWT expired"}');
      }
      return CloudReply(200, jsonEncode([
        {'id': wsId, 'kind': 'company', 'name': 'Example Trading', 'seat_limit': 10},
      ]));
    };
    cloud.on('POST /auth/v1/token', {'access_token': 'AT2', 'refresh_token': 'RT2', 'expires_in': 3600});
    expect(await account.refresh(), isNull);
    expect((cloud.bodies['POST /auth/v1/token'] as Map)['refresh_token'], 'RT');
    expect(cloud.auth['POST /rest/v1/rpc/list_members'], 'Bearer AT2');
    expect(account.state, CloudState.signedIn);
  });

  test('a refused renewal signs out instead of looping', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    await account.start();

    cloud.on('GET /rest/v1/workspaces', {'message': 'JWT expired'}, status: 401);
    cloud.on('POST /auth/v1/token', {'msg': 'invalid'}, status: 400);
    expect(await account.refresh(), contains('আবার sign in'));
    expect(account.state, CloudState.signedOut);
  });

  test('an uploader cannot hand out roles or see invitations', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    cloud.on('GET /auth/v1/user', {'id': helper, 'email': 'helper@example.test'});
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    await account.start();
    expect(account.myRole, 'uploader');
    expect(account.canManage, isFalse);
    expect(cloud.calls, isNot(contains('GET /rest/v1/invitations')));
  });

  test('a person with no workspace yet can create one', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    cloud.on('GET /rest/v1/workspaces', []);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    await account.start();
    expect(account.workspace, isNull);

    cloud.on('POST /rest/v1/rpc/create_workspace', wsId);
    cloud.on('GET /rest/v1/workspaces', [
      {'id': wsId, 'kind': 'personal', 'name': 'Family', 'seat_limit': 10},
    ]);
    expect(await account.createWorkspace('personal', '  Family '), contains('Family'));
    expect(cloud.bodies['POST /rest/v1/rpc/create_workspace'], {'p_kind': 'personal', 'p_name': 'Family'});
    expect(account.workspace!.seatLimit, 10);
  });

  group('own mail server', () {
    test('sign-in link goes through it when it is set', () async {
      final cloud = FakeCloud()..on('POST /functions/v1/mail', {'sent': true});
      final account = CloudAccount(MemoryBridge(), config: config, transport: cloud, clock: now);
      expect(await account.sendLink('owner@example.test'), contains('owner@example.test'));
      expect(cloud.bodies['POST /functions/v1/mail'], {'kind': 'signin', 'email': 'owner@example.test'});
      expect(cloud.calls, isNot(contains('POST /auth/v1/otp')));
      expect(account.state, CloudState.linkSent);
    });

    test('falls back to the built-in mailer when none is set', () async {
      final cloud = FakeCloud()
        ..on('POST /functions/v1/mail', {'code': 'not_configured'}, status: 409)
        ..on('POST /auth/v1/otp', {});
      final account = CloudAccount(MemoryBridge(), config: config, transport: cloud, clock: now);
      await account.sendLink('owner@example.test');
      expect(cloud.calls, contains('POST /auth/v1/otp'));
      expect(account.state, CloudState.linkSent);
    });

    test('a rate limit says when to try again and does not fall back', () async {
      final cloud = FakeCloud()..on('POST /functions/v1/mail', {'code': 'too_soon'}, status: 429);
      final account = CloudAccount(MemoryBridge(), config: config, transport: cloud, clock: now);
      expect(await account.sendLink('owner@example.test'), contains('এক মিনিট'));
      expect(cloud.calls, isNot(contains('POST /auth/v1/otp')));
    });

    test('a link with a token hash signs in and leaves the address bar', () async {
      final bridge = MemoryBridge()..pageUrl = 'https://files.example.test/?signin=abc123&type=magiclink';
      final cloud = FakeCloud();
      stubWorkspace(cloud);
      cloud.on('POST /auth/v1/verify', {
        'access_token': 'AT',
        'refresh_token': 'RT',
        'expires_in': 3600,
        'user': {'id': owner, 'email': 'owner@example.test'},
      });
      final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
      expect(await account.start(), contains('owner@example.test'));
      expect(cloud.bodies['POST /auth/v1/verify'], {'type': 'magiclink', 'token_hash': 'abc123'});
      expect(bridge.pageUrl, 'https://files.example.test/');
      expect(account.state, CloudState.signedIn);
    });

    test('a used link explains itself', () async {
      final bridge = MemoryBridge()..pageUrl = 'https://files.example.test/?signin=abc123&type=magiclink';
      final cloud = FakeCloud()
        ..on('POST /auth/v1/verify', {'code': 403, 'error_code': 'otp_expired', 'msg': 'Token has expired or is invalid'}, status: 403);
      final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
      expect(await account.start(), contains('মেয়াদ শেষ'));
      expect(account.state, CloudState.signedOut);
    });

    Future<(CloudAccount, FakeCloud)> admin() async {
      final bridge = MemoryBridge()
        ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
      final cloud = FakeCloud();
      stubWorkspace(cloud);
      cloud
        ..on('POST /rest/v1/rpc/is_platform_admin', true)
        ..on('POST /rest/v1/rpc/get_mail_settings', [
          {
            'host': 'smtp.example.test',
            'port': 465,
            'username': 'mail@example.test',
            'from_email': 'mail@example.test',
            'from_name': 'SmartDocs',
            'enabled': true,
            'has_password': true,
            'updated_at': '2026-12-20T12:00:00Z',
            'last_ok_at': null,
            'last_error': 'Invalid login',
            'last_error_at': '2026-12-20T12:05:00Z',
          },
        ]);
      final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
      await account.start();
      return (account, cloud);
    }

    test('an admin sees the settings without the password', () async {
      final (account, _) = await admin();
      expect(account.isPlatformAdmin, isTrue);
      expect(account.mailSettings!.host, 'smtp.example.test');
      expect(account.mailSettings!.hasPassword, isTrue);
      expect(account.mailSettings!.failing, isTrue);
    });

    test('saving with an empty password keeps the stored one', () async {
      final (account, cloud) = await admin();
      cloud.on('POST /rest/v1/rpc/save_mail_settings', null, status: 204);
      final message = await account.saveMailSettings(
          host: ' smtp.example.test ', port: 465, username: 'mail@example.test', password: '', fromEmail: 'mail@example.test', fromName: 'SmartDocs');
      expect(message, contains('save'));
      expect((cloud.bodies['POST /rest/v1/rpc/save_mail_settings'] as Map)['p_password'], isNull);
      expect((cloud.bodies['POST /rest/v1/rpc/save_mail_settings'] as Map)['p_host'], 'smtp.example.test');
    });

    test('a failed test email shows what the mail server said', () async {
      final (account, cloud) = await admin();
      cloud.on('POST /functions/v1/mail', {'code': 'smtp_failed', 'detail': 'Invalid login: 535 Authentication failed'}, status: 502);
      final message = await account.sendTestMail();
      expect(message, contains('535 Authentication failed'));
      expect(cloud.bodies['POST /functions/v1/mail'], {'kind': 'test'});
      expect(cloud.auth['POST /functions/v1/mail'], 'Bearer AT');
    });

    test('emails an invite link to the invited address', () async {
      final (account, cloud) = await admin();
      cloud
        ..on('POST /rest/v1/rpc/create_invitation', token)
        ..on('POST /functions/v1/mail', {'sent': true, 'to': 'new@example.test'});
      await account.invite('new@example.test', 'viewer');
      expect(await account.emailInvite(), contains('new@example.test'));
      expect(cloud.bodies['POST /functions/v1/mail'], {'kind': 'invite', 'token': token});
    });

    test('someone who does not run the server sees no settings', () async {
      final bridge = MemoryBridge()
        ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
      final cloud = FakeCloud();
      stubWorkspace(cloud);
      cloud.on('POST /rest/v1/rpc/is_platform_admin', false);
      final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
      await account.start();
      expect(account.isPlatformAdmin, isFalse);
      expect(account.mailSettings, isNull);
      expect(cloud.calls, isNot(contains('POST /rest/v1/rpc/get_mail_settings')));
    });
  });

  test('team vaults: roles per workspace, document list and saves', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT&token_type=bearer&type=magiclink';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    cloud
      ..on('GET /rest/v1/workspace_members', [
        {'workspace_id': wsId, 'role': 'owner'},
      ])
      ..on('GET /rest/v1/documents', [
        {'sha256': 'a' * 64, 'file_name': 'TIN.pdf', 'status': 'filed'},
      ])
      ..on('POST /rest/v1/rpc/save_document', {'sha256': 'b' * 64, 'status': 'waiting'});
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    expect(account.teamSpaces, isEmpty);
    await account.start();
    expect(account.teamSpacesKnown, isTrue);
    final team = account.teamSpaces.single;
    expect([team.id, team.name, team.role, team.canEdit], [wsId, 'Example Trading', 'owner', true]);

    final rows = await account.pullDocuments(wsId);
    expect(rows.single['file_name'], 'TIN.pdf');
    expect(cloud.auth['GET /rest/v1/documents'], 'Bearer AT');

    final saved = await account.saveDocument(wsId, {'sha256': 'b' * 64});
    expect(saved['status'], 'waiting');
    expect((cloud.bodies['POST /rest/v1/rpc/save_document'] as Map)['p_workspace_id'], wsId);

    cloud.on('POST /rest/v1/rpc/save_document', {'message': 'forbidden'}, status: 403);
    await expectLater(account.saveDocument(wsId, {'sha256': 'b' * 64}), throwsA(isA<TeamSyncDenied>()));

    await account.signOut();
    expect(account.teamSpaces, isEmpty);
  });

  test('company group: many companies at once, one invite link for several', () async {
    final bridge = MemoryBridge()
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT&token_type=bearer&type=magiclink';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    const ws2 = '44444444-4444-4444-4444-444444444444';
    cloud
      ..on('GET /rest/v1/workspace_members', [
        {'workspace_id': wsId, 'role': 'owner'},
        {'workspace_id': ws2, 'role': 'admin'},
      ])
      ..on('POST /rest/v1/rpc/create_workspace', ws2)
      ..on('POST /rest/v1/rpc/create_invitation', 'b' * 64);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    await account.start();

    final made = await account.createCompanies(['North Example Ltd', ' example trading ', '', 'Delta Example Corp', 'North Example Ltd']);
    expect(made, contains('2টা company তৈরি'));
    expect(made, contains('2টা নাম আগে থেকেই ছিল'));
    expect(cloud.calls.where((c) => c == 'POST /rest/v1/rpc/create_workspace'), hasLength(2));
    expect((cloud.bodies['POST /rest/v1/rpc/create_workspace'] as Map)['p_kind'], 'company');

    cloud.on('GET /rest/v1/workspaces', [
      {'id': wsId, 'kind': 'company', 'name': 'Example Trading', 'seat_limit': 10},
      {'id': ws2, 'kind': 'company', 'name': 'North Example Ltd', 'seat_limit': 10},
    ]);
    await account.refresh();
    expect(account.manageableWorkspaces.map((w) => w.id), [wsId, ws2]);
    cloud.calls.clear();
    final msg = await account.inviteToMany(' Staff@Example.test ', 'viewer', [wsId, ws2, 'not-mine']);
    expect(msg, contains('2টা company'));
    expect(cloud.calls.where((c) => c == 'POST /rest/v1/rpc/create_invitation'), hasLength(2));
    expect(account.lastInviteLink, contains('invite=${'b' * 64}'));
  });

  test('accepting one invite also joins sister companies that invited the same email', () async {
    final bridge = MemoryBridge()
      ..settings['cloud.invite.v1'] = token
      ..pageUrl = 'https://files.example.test/#access_token=AT&expires_in=3600&refresh_token=RT';
    final cloud = FakeCloud();
    stubWorkspace(cloud);
    cloud
      ..on('POST /rest/v1/rpc/accept_invitation', wsId)
      ..on('POST /rest/v1/rpc/accept_my_invitations', 3);
    final account = CloudAccount(bridge, config: config, transport: cloud, clock: now);
    expect(await account.start(), contains('আরও 3টা company'));
  });
}
