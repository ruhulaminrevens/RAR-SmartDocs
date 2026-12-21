import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../cloud/cloud_account.dart';
import '../../data/local_vault.dart';
import '../../data/repository.dart';
import '../../platform/rar_ai.dart' if (dart.library.js_interop) '../../platform/rar_ai_web.dart' as assistant;
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/motion.dart' show showGlideDialog;
import '../widgets/common.dart';

/// Sign-in, the workspace's members, invitations and roles.
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key, required this.cloud, required this.repository, required this.run});

  final CloudAccount cloud;
  final DocumentRepository repository;
  final RunAction run;

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final _email = TextEditingController();
  final _inviteEmail = TextEditingController();
  late final _wsName = TextEditingController(text: widget.repository.isSample ? '' : widget.repository.workspace.name);
  late String _wsKind = widget.repository.isSample ? 'company' : widget.repository.workspace.kind;
  bool _adding = false;
  String _inviteRole = 'uploader';
  final _companies = TextEditingController();

  /// Extra companies (besides the open one) the next invite also covers.
  final _alsoInvite = <String>{};

  @override
  void dispose() {
    _email.dispose();
    _inviteEmail.dispose();
    _wsName.dispose();
    _companies.dispose();
    super.dispose();
  }

  CloudAccount get cloud => widget.cloud;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cloud,
      builder: (context, _) {
        final ws = cloud.workspace;
        return PageFrame(children: [
          PageHeader(
            kicker: ws == null ? 'MEMBERS' : 'MEMBERS · ${ws.name.toUpperCase()}',
            title: 'Team & sign-in',
            actions: [
              if (cloud.state == CloudState.signedIn) ...[
                _Pill(icon: Icons.person_outline_rounded, text: cloud.email ?? ''),
                SecondaryButton(
                  label: 'Refresh',
                  icon: Icons.refresh_rounded,
                  onPressed: cloud.busy ? null : () => widget.run(cloud.refresh),
                ),
                SecondaryButton(
                  label: 'Sign out',
                  icon: Icons.logout_rounded,
                  onPressed: cloud.busy ? null : () => widget.run(cloud.signOut),
                ),
              ],
            ],
          ),
          Text('প্রতিটা workspace একটা team vault: সেখানকার member-রা একই নথির তালিকা দেখেন। এই device-এর নিজের vault কারও সাথে share হয় না। অন্যের device-এ sign in করলে private window ব্যবহার করুন।',
              style: TextStyle(color: Palette.of(context).muted)),
          if (cloud.busy) LinearProgressIndicator(minHeight: 2, color: Palette.of(context).accent, backgroundColor: Colors.transparent),
          ...switch (cloud.state) {
            CloudState.unavailable => [_unavailable()],
            CloudState.signedOut => [_signIn()],
            CloudState.linkSent => [_linkSent()],
            CloudState.signedIn => ws == null || _adding ? [
              _createWorkspace(),
              if (ws != null) TextButton(onPressed: () => setState(() => _adding = false), child: const Text('Cancel')),
            ] : _workspace(ws),
          },
        ]);
      },
    );
  }

  Widget _card(String kicker, String title, List<Widget> children) {
    final t = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kicker, style: t.labelSmall?.copyWith(color: Palette.of(context).accent)),
          const SizedBox(height: 4),
          Text(title, style: t.titleLarge),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _unavailable() => _card('SIGN-IN', 'এই build-এ sign-in চালু নেই', [
        Text('Server-এর ঠিকানা যুক্ত হলে এখানে email দিয়ে sign in আর member ডাকা যাবে।',
            style: Theme.of(context).textTheme.bodySmall),
      ]);

  Widget _signIn() {
    final t = Theme.of(context).textTheme;
    return _card('SIGN-IN', 'Email দিয়ে sign in', [
      if (cloud.hasPendingInvite) ...[
        _Note(
          icon: Icons.mail_outline_rounded,
          text: 'আপনাকে একটা workspace-এ ডাকা হয়েছে। যে email-এ invite এসেছে সেটা দিয়ে sign in করুন, তাহলে নিজে থেকেই যোগ হয়ে যাবেন।',
        ),
        const SizedBox(height: 14),
      ],
      Text('Password লাগে না। Email-এ একটা link যাবে, এই browser-এ সেটা খুললেই sign in।', style: t.bodySmall),
      const SizedBox(height: 14),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Email'),
          onSubmitted: (_) => _send(),
        ),
      ),
      const SizedBox(height: 12),
      PrimaryButton(label: 'Sign-in link পাঠান', icon: Icons.send_rounded, onPressed: cloud.busy ? null : _send),
      const SizedBox(height: 14),
      Text('Sign in ছাড়াও এই browser-এ file রাখা, সাজানো আর ZIP আগের মতোই চলবে।', style: monoStyle(context).copyWith(fontSize: 12)),
    ]);
  }

  void _send() => widget.run(() => cloud.sendLink(_email.text));

  Widget _linkSent() => _card('SIGN-IN', 'Email দেখুন', [
        _Note(
          icon: Icons.mark_email_read_outlined,
          text: '${cloud.linkSentTo}-এ link গেছে। এই browser-এই link-টা খুলুন। না এলে Spam folder দেখুন।',
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          SecondaryButton(
            label: 'আবার পাঠান',
            icon: Icons.send_rounded,
            onPressed: cloud.busy ? null : () => widget.run(() => cloud.sendLink(cloud.linkSentTo!)),
          ),
          SecondaryButton(label: 'অন্য email', onPressed: cloud.cancelLink),
        ]),
      ]);

  Widget _createWorkspace() => _card('WORKSPACE', 'আপনার team-এর workspace বানান', [
        Text('এখানে বানানো workspace-এ member ডাকা যায়। আপনি owner থাকবেন।', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: TextField(
            controller: _wsName,
            decoration: const InputDecoration(labelText: 'নাম (যেমন company-র নাম, বা "Family")'),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [
          ChoiceChip(
            label: const Text('Business · ১০ জন পর্যন্ত'),
            selected: _wsKind == 'company',
            onSelected: (_) => setState(() => _wsKind = 'company'),
          ),
          ChoiceChip(
            label: const Text('Personal · ১০ জন পর্যন্ত'),
            selected: _wsKind == 'personal',
            onSelected: (_) => setState(() => _wsKind = 'personal'),
          ),
        ]),
        const SizedBox(height: 14),
        PrimaryButton(
          label: 'Workspace বানান',
          icon: Icons.add_business_outlined,
          onPressed: cloud.busy
              ? null
              : () => widget.run(() async {
                    final before = cloud.workspace?.id;
                    final m = await cloud.createWorkspace(_wsKind, _wsName.text);
                    if (mounted && cloud.workspace != null && cloud.workspace?.id != before) {
                      setState(() => _adding = false);
                    }
                    return m;
                  }),
        ),
        const Divider(height: 34),
        Text('অনেকগুলো company একসাথে', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text('এক login-এর নিচে সব sister company। প্রতি লাইনে একটা নাম লিখুন; প্রতিটা আলাদা Business workspace হবে, আপনি owner।',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: TextField(
            controller: _companies,
            minLines: 4,
            maxLines: 10,
            decoration: const InputDecoration(labelText: 'Company-র নাম, প্রতি লাইনে একটা', alignLabelWithHint: true),
          ),
        ),
        const SizedBox(height: 12),
        SecondaryButton(
          label: 'সব company বানান',
          icon: Icons.domain_add_outlined,
          onPressed: cloud.busy
              ? null
              : () => widget.run(() async {
                    final m = await cloud.createCompanies(_companies.text.split('\n'));
                    if (mounted && cloud.workspaces.isNotEmpty && m != null && m.contains('তৈরি')) {
                      _companies.clear();
                      setState(() => _adding = false);
                    }
                    return m;
                  }),
        ),
      ]);

  List<Widget> _workspace(CloudWorkspace ws) {
    final t = Theme.of(context).textTheme;
    final me = cloud.myRole;
    return [
      Align(alignment: Alignment.centerLeft,child: SecondaryButton(label: 'Add team',icon: Icons.group_add_outlined,onPressed: () => setState(() => _adding = true))),
      if (cloud.workspaces.length > 1)
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final w in cloud.workspaces)
            ChoiceChip(label: Text(w.name), selected: w.id == ws.id, onSelected: (_) => cloud.chooseWorkspace(w.id)),
        ]),
      _card(
        ws.kind == 'personal' ? 'PERSONAL WORKSPACE' : 'COMPANY WORKSPACE',
        '${cloud.members.length} of ${ws.seatLimit} seats used',
        [
          if (me != null) Text('আপনার role: ${roleLabel(me)} · ${roleHelp(me)}', style: t.bodySmall),
          const SizedBox(height: 10),
          for (final m in cloud.members) _memberRow(m),
        ],
      ),
      if (assistant.available &&
          !widget.repository.isSample &&
          cloud.state == CloudState.signedIn &&
          !cloud.busy &&
          cloud.lastError == null &&
          ws.kind == 'company' &&
          cloud.workspace?.id == ws.id &&
          cloud.myRoles[ws.id] == me &&
          cloud.canManage)
        _card('RAR-AI', 'আলাদা ট্যাবে খুলবে', [
          Text('কোনো ফাইল বা সদস্যের তথ্য পাঠানো হবে না।', style: t.bodySmall),
          const SizedBox(height: 10),
          SecondaryButton(label: 'Open RAR-AI', icon: Icons.open_in_new, onPressed: assistant.open),
        ]),
      if (cloud.canManage) _inviteCard(ws),
      if (cloud.canManage && cloud.invites.isNotEmpty)
        _card('PENDING', 'যাদের ডাকা হয়েছে', [
          for (final i in cloud.invites)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                IconTile(icon: Icons.schedule_send_outlined, size: 34, color: Palette.of(context).amber),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.email, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${roleLabel(i.role)} · মেয়াদ ${formatDay(i.expiresAt)}', style: t.bodySmall),
                  ]),
                ),
                SecondaryButton(
                  label: 'বাতিল',
                  color: Palette.of(context).red,
                  onPressed: cloud.busy ? null : () => widget.run(() => cloud.revokeInvite(i.id)),
                ),
              ]),
            ),
        ]),
      _card('DOCUMENTS', 'File কোথায় থাকে', [
        Text(
          'Member-রা কে কোন কাজ করতে পারবে সেটা এখানে ঠিক হয়। File এখনো প্রতিটা browser-এ আলাদা থাকে; '
          'Owner-এর Google Drive folder share করে সবার সাথে file ভাগ করা পরের ধাপে আসছে।',
          style: t.bodySmall,
        ),
      ]),
    ];
  }

  Widget _memberRow(CloudMember m) {
    final t = Theme.of(context).textTheme;
    final mine = m.email == cloud.email;
    final me = cloud.myRole;
    final canEdit = !mine &&
        m.role != 'owner' &&
        (me == 'owner' || (me == 'admin' && m.role != 'admin'));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Palette.of(context).selection, borderRadius: BorderRadius.circular(10)),
          child: Text(m.email.isEmpty ? '?' : m.email[0].toUpperCase(),
              style: TextStyle(fontFamily: AppFonts.display, fontWeight: FontWeight.w700, color: Palette.of(context).secondary)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(mine ? '${m.email} (আপনি)' : m.email, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
            Text('যোগ দিয়েছেন ${formatDay(m.joinedAt)}', style: t.bodySmall),
          ]),
        ),
        const SizedBox(width: 8),
        if (canEdit)
          DropdownButton<String>(
            value: m.role,
            underline: const SizedBox.shrink(),
            dropdownColor: Palette.of(context).panelRaised,
            items: [
              for (final r in {...cloud.assignableRoles, m.role})
                DropdownMenuItem(value: r, child: Text(roleLabel(r))),
            ],
            onChanged: cloud.busy
                ? null
                : (r) {
                    if (r != null && r != m.role) widget.run(() => cloud.changeRole(m.userId, r));
                  },
          )
        else
          StatusChip(tone: m.role == 'owner' ? Tone.accent : Tone.info, label: roleLabel(m.role)),
        if (canEdit || (mine && m.role != 'owner')) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: mine ? 'Workspace ছেড়ে দিন' : 'বাদ দিন',
            icon: Icon(mine ? Icons.logout_rounded : Icons.person_remove_outlined, color: Palette.of(context).red),
            onPressed: cloud.busy ? null : () => _confirmRemove(m, mine),
          ),
        ],
      ]),
    );
  }

  Future<void> _confirmRemove(CloudMember m, bool mine) async {
    final yes = await showGlideDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.of(context).panelRaised,
        title: Text(mine ? 'Workspace ছেড়ে দেবেন?' : '${m.email}-কে বাদ দেবেন?'),
        content: Text(mine
            ? 'আবার যোগ দিতে নতুন invite লাগবে।'
            : 'উনি আর এই workspace দেখতে পারবেন না। পরে আবার ডাকা যায়।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('না')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(mine ? 'ছেড়ে দিন' : 'বাদ দিন')),
        ],
      ),
    );
    if (yes == true) widget.run(() => cloud.removeMember(m.userId));
  }

  Widget _inviteCard(CloudWorkspace ws) {
    final t = Theme.of(context).textTheme;
    final roles = cloud.assignableRoles;
    if (!roles.contains(_inviteRole)) _inviteRole = roles.last;
    final full = cloud.members.length >= ws.seatLimit;
    final link = cloud.lastInviteLink;
    return _card('INVITE', 'নতুন member ডাকুন', [
      if (full)
        Text('সব seat ভরা। কাউকে বাদ দিলে নতুন কাউকে ডাকা যাবে।', style: t.bodySmall)
      else ...[
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: TextField(
            controller: _inviteEmail,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'যাকে ডাকবেন তার email'),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final r in roles)
            Tooltip(
              message: roleHelp(r),
              child: ChoiceChip(
                label: Text(roleLabel(r)),
                selected: _inviteRole == r,
                onSelected: (_) => setState(() => _inviteRole = r),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        Text(roleHelp(_inviteRole), style: t.bodySmall),
        if (cloud.manageableWorkspaces.length > 1) ...[
          const SizedBox(height: 14),
          Text('আর কোন company-তে একই role-এ ডাকবেন? একটা link-এই সবগুলোতে যোগ হবে।', style: t.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final w in cloud.manageableWorkspaces)
              if (w.id != ws.id)
                FilterChip(
                  label: Text(w.name),
                  selected: _alsoInvite.contains(w.id),
                  onSelected: (on) => setState(() => on ? _alsoInvite.add(w.id) : _alsoInvite.remove(w.id)),
                ),
          ]),
        ],
        const SizedBox(height: 14),
        PrimaryButton(
          label: _alsoInvite.isEmpty ? 'Invite link বানান' : 'Invite link বানান (${_alsoInvite.length + 1}টা company)',
          icon: Icons.link_rounded,
          onPressed: cloud.busy
              ? null
              : () => widget.run(() => _alsoInvite.isEmpty
                  ? cloud.invite(_inviteEmail.text, _inviteRole)
                  : cloud.inviteToMany(_inviteEmail.text, _inviteRole, [ws.id, ..._alsoInvite])),
        ),
      ],
      if (link != null) ...[
        const SizedBox(height: 16),
        _Note(
          icon: Icons.key_outlined,
          text: '${cloud.lastInviteEmail}-এর link। এটা শুধু একবার দেখানো হচ্ছে, আর কেবল ওই email দিয়েই কাজ করবে।',
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Palette.of(context).wash,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(color: Palette.of(context).lineStrong),
          ),
          child: SelectableText(link, style: monoStyle(context).copyWith(fontSize: 12)),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 10, children: [
          SecondaryButton(
            label: 'Copy link',
            icon: Icons.copy_rounded,
            onPressed: () => widget.run(() async {
              await Clipboard.setData(ClipboardData(text: link));
              return 'Link copy হয়েছে।';
            }),
          ),
          SecondaryButton(
            label: 'Email-এ পাঠান',
            icon: Icons.mail_outline_rounded,
            onPressed: cloud.busy ? null : () => widget.run(cloud.emailInvite),
          ),
          SecondaryButton(
            label: 'WhatsApp-এ পাঠান',
            icon: Icons.chat_outlined,
            onPressed: () => cloud.shareOnWhatsApp(
                'RAR SmartDocs-এ "${ws.name}" workspace-এ আপনাকে ডাকছি। এই link খুলে ${cloud.lastInviteEmail} দিয়ে sign in করুন: $link'),
          ),
        ]),
      ],
    ]);
  }
}

/// The workspace's activity, newest first. Owners and admins see everything;
/// uploaders see their own actions.
class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key, required this.cloud, required this.onOpenMembers});

  final CloudAccount cloud;
  final VoidCallback onOpenMembers;

  static String actionLabel(String action) => switch (action) {
        'workspace.create' => 'Workspace তৈরি',
        'invitation.create' => 'Invite পাঠানো',
        'invitation.revoke' => 'Invite বাতিল',
        'member.join' => 'Member যোগ দিয়েছেন',
        'member.role_change' => 'Role বদল',
        'member.remove' => 'Member বাদ বা চলে গেছেন',
        _ => action,
      };

  static IconData actionIcon(String action) => switch (action) {
        'workspace.create' => Icons.add_business_outlined,
        'invitation.create' => Icons.schedule_send_outlined,
        'invitation.revoke' => Icons.cancel_schedule_send_outlined,
        'member.join' => Icons.person_add_alt_1_outlined,
        'member.role_change' => Icons.manage_accounts_outlined,
        'member.remove' => Icons.person_remove_outlined,
        _ => Icons.history_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: cloud,
      builder: (context, _) {
        final signedIn = cloud.state == CloudState.signedIn && cloud.workspace != null;
        return PageFrame(children: [
          PageHeader(
            kicker: signedIn ? 'AUDIT LOG · ${cloud.workspace!.name.toUpperCase()}' : 'AUDIT LOG',
            title: 'কে কখন কী করেছে',
            actions: [
              if (signedIn)
                SecondaryButton(label: 'Refresh', icon: Icons.refresh_rounded, onPressed: cloud.busy ? null : cloud.refresh),
            ],
          ),
          Panel(
            child: !signedIn
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Sign in করে workspace বানালে এখানে member যোগ, role বদল আর invite-এর হিসাব থাকবে।', style: t.bodySmall),
                    const SizedBox(height: 12),
                    PrimaryButton(label: 'Members-এ যান', icon: Icons.group_outlined, onPressed: onOpenMembers),
                  ])
                : cloud.events.isEmpty
                    ? Text(cloud.canManage ? 'এখনো কিছু হয়নি।' : 'আপনার role-এ এখানে শুধু নিজের কাজ দেখা যায়, এখনো কিছু নেই।', style: t.bodySmall)
                    : Column(children: [
                        for (final e in cloud.events)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(children: [
                              IconTile(icon: actionIcon(e.action), size: 34, color: Palette.of(context).accent),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(actionLabel(e.action), style: const TextStyle(fontWeight: FontWeight.w600)),
                                  Text([e.actor, if (e.detail.isNotEmpty) e.detail].join(' · '), style: t.bodySmall),
                                ]),
                              ),
                              Text(formatWhen(e.at), style: monoStyle(context).copyWith(fontSize: 12)),
                            ]),
                          ),
                      ]),
          ),
        ]);
      },
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Palette.of(context).selection,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: Palette.of(context).line),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: Palette.of(context).accent),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: Palette.of(context).accent))),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Palette.of(context).wash,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.of(context).line),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: Palette.of(context).muted),
        const SizedBox(width: 8),
        Text(text, style: const TextStyle(fontSize: 13)),
      ]),
    );
  }
}
