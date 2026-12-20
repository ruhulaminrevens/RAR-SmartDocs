import 'package:flutter/material.dart';

import '../../cloud/cloud_account.dart';
import '../../data/local_vault.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Where files come from, where they are kept, and the workspace itself.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.repository, required this.run, this.cloud, this.onOpenMembers});

  final DocumentRepository repository;
  final RunAction run;
  final CloudAccount? cloud;
  final VoidCallback? onOpenMembers;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final _name = TextEditingController(text: widget.repository.workspace.name);
  late String _kind = widget.repository.workspace.kind;

  final _smtpHost = TextEditingController();
  final _smtpUser = TextEditingController();
  final _smtpPass = TextEditingController();
  final _smtpFrom = TextEditingController();
  final _smtpName = TextEditingController(text: 'RAR SmartDocs');
  int _smtpPort = 465;
  String _tab = 'Storage';
  MailSettings? _shown;

  @override
  void dispose() {
    _name.dispose();
    for (final c in [_smtpHost, _smtpUser, _smtpPass, _smtpFrom, _smtpName]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _confirmDrive(DocumentRepository repo) async {
    final count = repo.storage().waitingForCloud;
    final connect = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect and sync?'),
        content: Text('$count filed documents are waiting. New filings will also sync to the Google account you choose until you disconnect or reload.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          PrimaryButton(label: 'Continue to Google', onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (mounted && connect == true) widget.run(repo.connectCloud);
  }

  void _fillFrom(MailSettings? m) {
    if (m == null || identical(m, _shown)) return;
    _shown = m;
    _smtpHost.text = m.host;
    _smtpUser.text = m.username;
    _smtpFrom.text = m.fromEmail;
    _smtpName.text = m.fromName;
    _smtpPort = m.port;
  }

  void _hostinger() => setState(() {
        _smtpHost.text = 'smtp.hostinger.com';
        _smtpPort = 465;
        if (_smtpFrom.text.isEmpty) _smtpFrom.text = _smtpUser.text;
      });

  void _gmail() => setState(() {
        _smtpHost.text = 'smtp.gmail.com';
        _smtpPort = 465;
        if (_smtpFrom.text.isEmpty) _smtpFrom.text = _smtpUser.text;
      });

  List<Widget> _mailServer(TextTheme t) {
    final cloud = widget.cloud;
    if (cloud == null || !cloud.enabled) {
      return [Text('এই build-এ sign-in চালু নেই।', style: t.bodySmall)];
    }
    if (cloud.state != CloudState.signedIn) {
      return [
        Text('Sign-in link আর member invite-এর email আপনার নিজের mailbox থেকে পাঠাতে এখানে email server বসাবেন। আগে Members-এ sign in করুন।',
            style: t.bodySmall),
        if (widget.onOpenMembers != null) ...[
          const SizedBox(height: 12),
          SecondaryButton(label: 'Members-এ যান', icon: Icons.group_outlined, onPressed: widget.onOpenMembers),
        ],
      ];
    }
    if (!cloud.isPlatformAdmin) {
      return [Text('Email server শুধু এই SmartDocs-এর মালিক বদলাতে পারেন।', style: t.bodySmall)];
    }
    final m = cloud.mailSettings;
    _fillFrom(m);
    final busy = cloud.busy;
    final status = m == null
        ? 'এখনো বসানো হয়নি। ততক্ষণ Supabase-এর নিজের mail server ঘণ্টায় ২টা email পাঠায়, আর শুধু project-এর মালিকের email-এ।'
        : m.failing
            ? 'শেষ চেষ্টা কাজ করেনি: ${m.lastError ?? ''}'
            : m.lastOkAt != null
                ? 'কাজ করছে। শেষ email গেছে ${formatWhen(m.lastOkAt!)}।'
                : 'Save করা হয়েছে। "Test email পাঠান" দিয়ে মিলিয়ে নিন।';
    Widget field(TextEditingController c, String label, {bool obscure = false, TextInputType? type, String? hint}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: TextField(
              controller: c,
              obscureText: obscure,
              keyboardType: type,
              autocorrect: false,
              enableSuggestions: !obscure,
              decoration: InputDecoration(labelText: label, hintText: hint),
            ),
          ),
        );
    return [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(m == null ? Icons.mail_outline_rounded : (m.failing ? Icons.error_outline_rounded : Icons.mark_email_read_outlined),
            size: 18, color: m == null ? AppColors.muted : (m.failing ? AppColors.red : AppColors.green)),
        const SizedBox(width: 8),
        Expanded(child: Text(status, style: t.bodySmall)),
      ]),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        ActionChip(label: const Text('Hostinger mailbox'), onPressed: _hostinger),
        ActionChip(label: const Text('Gmail (App Password)'), onPressed: _gmail),
      ]),
      const SizedBox(height: 14),
      field(_smtpHost, 'SMTP server', hint: 'smtp.hostinger.com'),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('Port'),
          ChoiceChip(label: const Text('465 · SSL'), selected: _smtpPort == 465, onSelected: (_) => setState(() => _smtpPort = 465)),
          ChoiceChip(label: const Text('2525'), selected: _smtpPort == 2525, onSelected: (_) => setState(() => _smtpPort = 2525)),
        ]),
      ),
      field(_smtpUser, 'Username (সাধারণত পুরো email ঠিকানা)', type: TextInputType.emailAddress),
      field(_smtpPass, m?.hasPassword == true ? 'Password (খালি রাখলে আগেরটাই থাকবে)' : 'Password', obscure: true),
      field(_smtpFrom, '"From" email (যে ঠিকানা থেকে যাবে)', type: TextInputType.emailAddress),
      field(_smtpName, '"From" নাম'),
      Text('Port 587 আর 25 এখানে কাজ করে না, তাই 465 (SSL) দিন। Password Supabase Vault-এ গোপনে থাকে, browser-এ আর ফেরত আসে না।',
          style: monoStyle.copyWith(fontSize: 12)),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        PrimaryButton(
          label: 'Save',
          icon: Icons.check_rounded,
          onPressed: busy
              ? null
              : () => widget.run(() async {
                    final r = await cloud.saveMailSettings(
                      host: _smtpHost.text,
                      port: _smtpPort,
                      username: _smtpUser.text,
                      password: _smtpPass.text,
                      fromEmail: _smtpFrom.text,
                      fromName: _smtpName.text,
                    );
                    if (cloud.lastError == null) _smtpPass.clear();
                    return r;
                  }),
        ),
        SecondaryButton(
          label: 'Test email পাঠান',
          icon: Icons.send_rounded,
          onPressed: busy || m == null ? null : () => widget.run(cloud.sendTestMail),
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final t = Theme.of(context).textTheme;
    final s = repo.storage();
    final busy = repo.busyMessage != null;

    Widget section(String kicker, String title, List<Widget> children) => GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(kicker, style: t.labelSmall?.copyWith(color: AppColors.cyan)),
              const SizedBox(height: 4),
              Text(title, style: t.titleLarge),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        );

    Widget line(IconData icon, String title, String body, {Widget? action}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon: icon, size: 36, color: AppColors.cyan),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(body, style: t.bodySmall),
                    if (action != null) ...[const SizedBox(height: 10), action],
                  ],
                ),
              ),
            ],
          ),
        );

    final driveText = !s.configured
        ? 'Google-এর Client ID যুক্ত হলে এখানে "Connect" চালু হবে। ততক্ষণ file এই browser-এ থাকে, আর Export ZIP দিয়ে যেকোনো সময় নামাতে পারেন।'
        : s.connected
            ? 'যুক্ত। ${s.inCloud}টা file Drive-এ যাচাই করা, ${s.waitingForCloud}টা বাকি।'
            : 'App শুধু নিজের বানানো "RAR SmartDocs" folder আর তার ভেতরের file দেখতে পায়। আপনার Drive-এর বাকি কিছুতে হাত দেয় না।';

    return PageFrame(children: [
      PageHeader(
        kicker: 'SOURCES · STORAGE · WORKSPACE',
        title: 'Workspace settings',
        actions: [if (repo.isSample) const SampleBanner()],
      ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final tab in ['Storage', 'Import', 'Workspace', if (!repo.isSample && widget.cloud != null) 'Email'])
          ChoiceChip(
            label: Text(tab), selected: _tab == tab,
            onSelected: (_) => setState(() => _tab = tab),
          ),
      ]),
      if (_tab == 'Import') section('SOURCES', 'File কোথা থেকে আসবে', [
        line(Icons.upload_file_outlined, 'এই device থেকে file',
            'ছবি (JPG, PNG, WebP) আর PDF, একবারে অনেকগুলো। Window-এ টেনে এনে ছাড়লেও হয়।',
            action: SecondaryButton(label: 'Add documents', onPressed: busy ? null : () => widget.run(() => repo.addFiles()))),
        line(Icons.folder_open_outlined, 'Folder scan (PC বা laptop)',
            'একটা folder বাছুন, যেমন Downloads বা অফিসের document folder। ভেতরের সব sub-folder সহ ছবি আর PDF নেওয়া হয়। একই file দুবার এলে বাদ যায়।',
            action: SecondaryButton(label: 'Scan a folder', onPressed: busy ? null : () => widget.run(() => repo.addFiles(folder: true)))),
        line(Icons.chat_outlined, 'WhatsApp',
            'WhatsApp Desktop বা Web-এ file খুলে Download করুন, তারপর Downloads folder scan করুন। '
                'Phone-এ: Android app এলে WhatsApp থেকে সরাসরি "Share → SmartDocs" করা যাবে। '
                'প্রতিটা নতুন file নিজে থেকে আনতে WhatsApp Business API লাগবে (Meta-র অনুমোদন দরকার)।'),
        line(Icons.phone_android_outlined, 'Phone (Android, iPhone)',
            'এখন phone-এর browser-এ এই site খুলে "Add documents" দিয়ে gallery বা camera থেকে file দেওয়া যায়। আলাদা app পরের ধাপে।'),
      ]),
      if (_tab == 'Storage') section('STORAGE', 'File কোথায় থাকবে', [
        line(Icons.storage_outlined, 'এই browser', '${s.filesInVault}টা file · ${formatSize(s.bytesInVault)}। Browser-এর data মুছলে এটাও মুছবে, তাই Drive বা ZIP-এ copy রাখুন।',
            action: SecondaryButton(label: 'Export ZIP', icon: Icons.archive_outlined, onPressed: busy ? null : () => widget.run(repo.exportZip))),
        line(Icons.cloud_outlined, 'Google Drive (আপনার নিজের)', driveText,
            action: s.configured
                ? PrimaryButton(
                    label: s.connected ? 'Sync now' : 'Connect Google Drive',
                    icon: Icons.cloud_upload_outlined,
                    onPressed: busy || repo.isSample ? null : () {
                      if (s.connected) {
                        widget.run(repo.syncToCloud);
                      } else {
                        _confirmDrive(repo);
                      }
                    },
                  )
                : null),
        if (repo is LiveRepository && s.connected)
          SecondaryButton(label: 'Disconnect this session', icon: Icons.link_off_rounded,
            onPressed: busy ? null : () => widget.run(repo.disconnectCloud)),
        const Divider(),
        Text('Drive connect করলে filed documents আপলোড হবে। নতুন filed documents-ও এই session-এ sync হবে।', style: t.bodySmall),
      ]),
      if (_tab == 'Email' && !repo.isSample && widget.cloud != null)
        ListenableBuilder(
          listenable: widget.cloud!,
          builder: (context, _) => section('EMAIL', 'Email server (SMTP)', _mailServer(t)),
        ),
      if (_tab == 'Workspace') section('WORKSPACE', 'Company না personal', [
        Text('This browser has one local vault. Changing its label or template does not switch accounts or move existing Drive copies.', style: t.bodySmall),
        const SizedBox(height: 12),
        if (repo.isSample)
          Text('Demo workspace বদলানো যায় না। উপরে "My vault"-এ যান।', style: t.bodySmall)
        else ...[
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'নাম (যেমন company-র নাম, বা "Family")'),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 10, children: [
            ChoiceChip(
              label: const Text('Company · ১০ জন পর্যন্ত'),
              selected: _kind == 'company',
              onSelected: (_) => setState(() => _kind = 'company'),
            ),
            ChoiceChip(
              label: const Text('Personal · ৩ জন পর্যন্ত'),
              selected: _kind == 'personal',
              onSelected: (_) => setState(() => _kind = 'personal'),
            ),
          ]),
          const SizedBox(height: 10),
          Text('Company-তে Trade License, TIN, BIN, BSTI-র মতো folder; personal-এ NID, শিক্ষা, ব্যাংক, সম্পত্তির মতো folder।', style: t.bodySmall),
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'Save',
            icon: Icons.check_rounded,
            onPressed: busy ? null : () {
              if (_name.text.trim().isEmpty || _name.text.trim().length > 64) {
                widget.run(() async => 'Enter a name of 1–64 characters.');
                return;
              }
              if (!repo.isEmpty && _kind != repo.workspace.kind) {
                widget.run(() async => 'Changing templates requires an empty vault. Your existing folders are unchanged.');
                return;
              }
              (repo as LiveRepository).setWorkspace(name: _name.text, kind: _kind);
              widget.run(() async => 'Workspace save হয়েছে।');
            },
          ),
          const SizedBox(height: 14),
          Text(
            'অন্যদের যুক্ত করতে (company-তে ১০ জন, personal-এ ৩ জন) Members-এ গিয়ে sign in করুন।',
            style: monoStyle.copyWith(fontSize: 12),
          ),
        ],
      ]),
    ]);
  }
}
