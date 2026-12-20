import 'package:flutter/material.dart';

import '../../data/local_vault.dart';
import '../../data/repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/common.dart';

/// Where files come from, where they are kept, and the workspace itself.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.repository, required this.run});

  final DocumentRepository repository;
  final RunAction run;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final _name = TextEditingController(text: widget.repository.workspace.name);
  late String _kind = widget.repository.workspace.kind;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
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
        title: 'Setup',
        actions: [if (repo.isSample) const SampleBanner()],
      ),
      section('SOURCES', 'File কোথা থেকে আসবে', [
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
      section('STORAGE', 'File কোথায় থাকবে', [
        line(Icons.storage_outlined, 'এই browser', '${s.filesInVault}টা file · ${formatSize(s.bytesInVault)}। Browser-এর data মুছলে এটাও মুছবে, তাই Drive বা ZIP-এ copy রাখুন।',
            action: SecondaryButton(label: 'Export ZIP', icon: Icons.archive_outlined, onPressed: busy ? null : () => widget.run(repo.exportZip))),
        line(Icons.cloud_outlined, 'Google Drive (আপনার নিজের)', driveText,
            action: s.configured
                ? PrimaryButton(
                    label: s.connected ? 'Sync now' : 'Connect Google Drive',
                    icon: Icons.cloud_upload_outlined,
                    onPressed: busy ? null : () => widget.run(s.connected ? repo.syncToCloud : repo.connectCloud),
                  )
                : null),
        line(Icons.cloud_queue_outlined, 'OneDrive', 'পরের ধাপে। একই নিয়মে আপনার OneDrive-এ folder সাজিয়ে রাখবে।'),
      ]),
      section('WORKSPACE', 'Company না personal', [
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
            onPressed: () {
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
