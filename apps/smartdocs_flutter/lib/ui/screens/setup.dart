import '../../platform/onedrive.dart' if (dart.library.js_interop) '../../platform/onedrive_web.dart' as one;
import 'package:flutter/material.dart';

import '../../cloud/cloud_account.dart';
import '../../data/local_vault.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../domain/releases.dart';
import '../../platform/bridge.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import '../widgets/motion.dart' show showGlideDialog;
import '../widgets/common.dart';
import '../widgets/pictures.dart';
import '../widgets/whats_new.dart';

/// Where files come from, where they are kept, and the workspace itself.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.repository, required this.run, this.cloud, this.onOpenMembers, required this.onTab, required this.mode, required this.onTheme, required this.preferences, required this.initialTab});

  final DocumentRepository repository;
  final RunAction run;
  final ValueChanged<String> onTab;
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onTheme;
  final bool preferences;
  final String initialTab;
  final CloudAccount? cloud;
  final VoidCallback? onOpenMembers;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  Future<StorageQuota?>? _quota;
  late final _display = TextEditingController(text:(widget.repository as LiveRepository).displayName);
  late final _phone = TextEditingController(text:(widget.repository as LiveRepository).phone);

  final _smtpHost = TextEditingController();
  final _smtpUser = TextEditingController();
  final _smtpPass = TextEditingController();
  final _smtpFrom = TextEditingController();
  final _smtpName = TextEditingController(text: 'RAR SmartDocs');
  int _smtpPort = 465;
  late String _tab = widget.initialTab;
  MailSettings? _shown;

  @override
  void dispose() {
    _display.dispose();
    _phone.dispose();
    for (final c in [_smtpHost, _smtpUser, _smtpPass, _smtpFrom, _smtpName]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _editVault(LiveRepository repo, {String? create}) async {
    final rename = create == null;
    final title = rename ? 'Rename vault' : create == 'company' ? 'Add business' : 'Add personal vault';
    final id = repo.activeId;
    var name = rename ? repo.workspace.name : '';
    final form = GlobalKey<FormState>();
    final result = await showGlideDialog<String>(context: context, builder: (ctx) {
      void save() {
        if (form.currentState!.validate()) Navigator.pop(ctx, name.trim());
      }
      return AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Form(key: form, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!rename) ...[
              Text(create == 'company'
                ? 'Personal-এর সব category, সঙ্গে Trade License, BIN ও অন্যান্য ব্যবসার কাগজ।'
                : 'নিজের বা পরিবারের কাগজপত্র আলাদা রাখুন। Personal ব্যবহার বিনামূল্যে।'),
              const SizedBox(height: 16),
            ],
            TextFormField(
              initialValue: name, autofocus: true, maxLength: 64,
              decoration: InputDecoration(labelText: create == 'company' ? 'Business name' : 'Vault name'),
              textInputAction: TextInputAction.done,
              onChanged: (value) => name = value,
              onFieldSubmitted: (_) => save(),
              validator: (raw) {
                final clean = raw?.trim().toLowerCase() ?? '';
                if (clean.isEmpty) return 'Enter a name';
                if (repo.spaces.any((s) => (!rename || s.id != id) && s.name.toLowerCase() == clean)) {
                  return 'A vault with this name already exists';
                }
                return null;
              },
            ),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: save, child: Text(rename ? 'Save' : 'Create vault')),
        ],
      );
    });
    if (result == null || !mounted) return;
    widget.run(() async {
      if (repo.busyMessage != null || repo.activeId != id) return 'Vault changed. Try again.';
      if (create == null) {
        repo.setWorkspace(name: result, kind: repo.workspace.kind);
        return 'Renamed on this device. Drive copies are unchanged.';
      }
      repo.switchSpace(repo.ensureSpace(result, create).id);
      return 'Opened $result';
    });
  }

  /// Who is signed in, which vault is open and how the files are kept, at a
  /// glance above the settings.
  Widget _accountCard(LiveRepository repo) {
    final p = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final cloud = widget.cloud;
    final signedIn = cloud != null && cloud.state == CloudState.signedIn;
    final name = repo.displayName.trim().isNotEmpty ? repo.displayName.trim() : (cloud?.email?.split('@').first ?? 'Guest');
    final s = repo.storage();
    final drive = !s.connected ? 'Drive off' : repo.driveLinked ? 'Drive linked' : 'Drive · 1 hour';
    Widget chip(IconData icon, String label, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
          ]),
        );
    return Panel(
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        ProfileAvatar(name: name, repository: repo, size: 56),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge),
            Text(signedIn ? (cloud.email ?? '') : 'Guest · this browser only', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [
              chip(signedIn ? Icons.verified_user_outlined : Icons.person_off_outlined, signedIn ? 'Signed in' : 'Guest', signedIn ? p.green : p.amber),
              chip(repo.workspace.kind == 'personal' ? Icons.person_outline_rounded : Icons.business_rounded, repo.workspace.name, p.accent),
              chip(Icons.cloud_outlined, drive, s.connected ? (repo.driveLinked ? p.green : p.amber) : p.dim),
              chip(Icons.info_outline_rounded, 'v$currentAppVersion', p.secondary),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _navigation(List<String> tabs, {required bool compact}) {
    final palette = Palette.of(context);
    final theme = Theme.of(context).textTheme;
    const icons = {
      'Profile': Icons.person_outline, 'Workspace': Icons.folder_outlined,
      'Appearance': Icons.contrast, 'Backup': Icons.backup_outlined,
      'App': Icons.install_mobile_outlined, 'Storage': Icons.cloud_outlined,
      'Import': Icons.file_download_outlined, 'Email': Icons.mail_outline,
    };
    const labels = {
      'Profile': 'Account', 'Workspace': 'Vaults', 'Appearance': 'Appearance',
      'Backup': 'Backup', 'App': 'App', 'Storage': 'Storage',
      'Import': 'Import', 'Email': 'Email',
    };
    const notes = {
      'Profile': 'Photo, name, companies', 'Workspace': 'Switch, add, rename',
      'Appearance': 'Dark or light', 'Backup': 'Save and restore',
      'App': 'Install and version', 'Storage': 'Clouds and sync',
      'Import': 'Files, folder, camera', 'Email': 'Mail server',
    };
    void select(String next) {
      setState(() => _tab = next);
      widget.onTab(next);
    }
    return LayoutBuilder(builder: (ctx, constraints) {
      if (compact) {
        return PopupMenuButton<String>(
          tooltip: 'Choose settings section',
          position: PopupMenuPosition.under,
          onSelected: select,
          constraints: BoxConstraints.tightFor(width: constraints.maxWidth.clamp(200.0, 420.0).toDouble()),
          itemBuilder: (_) => [
            for (final tab in tabs)
              PopupMenuItem(value: tab, child: Row(children: [
                Icon(icons[tab], size: 20), const SizedBox(width: 12),
                Expanded(child: Text(labels[tab] ?? tab)),
                if (_tab == tab) Icon(Icons.check, color: palette.green),
              ])),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14,vertical: 12),
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(color: palette.panel,borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.lineStrong)),
            child: Row(children: [
              Icon(icons[_tab],color: palette.accent,size:20),
              const SizedBox(width: 10),
              Expanded(child: Text(labels[_tab] ?? _tab,style: theme.titleMedium)),
              const Icon(Icons.keyboard_arrow_down_rounded),
            ]),
          ),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final tab in tabs)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Semantics(
              selected: _tab == tab,
              button: true,
              child: Material(
                color: _tab == tab ? palette.selection : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadii.control),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  onTap: () => select(tab),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(children: [
                      Icon(icons[tab], size: 20, color: _tab == tab ? palette.accent : palette.muted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(labels[tab] ?? tab, style: TextStyle(fontWeight: FontWeight.w600,
                              color: _tab == tab ? palette.accent : palette.text)),
                          Text(notes[tab] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: theme.bodySmall?.copyWith(color: palette.dim)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _workspaces(LiveRepository repo) {
    final palette = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final busy = repo.busyMessage != null;
    final spaces = repo.spaces;
    final active = spaces.firstWhere((s) => s.id == repo.activeId);
    final others = spaces.where((s) => s.id != active.id);
    Widget entry(IconData? icon, String title, VoidCallback? action, {String? note, VaultSpace? logo}) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: logo == null ? Icon(icon, color: palette.accent) : SpaceLogo(repository: repo, space: logo, size: 34),
      title: Text(title, style: t.titleMedium),
      subtitle: note == null ? null : Text(note, style: t.bodySmall),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: action,
    );
    return Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
      Text('Active vault', style:t.bodySmall),
      const SizedBox(height: 8),
      Row(children: [
        SpaceLogo(repository: repo, space: active, size: 40),
        const SizedBox(width:12),
        Expanded(child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(active.name, style:t.titleLarge),
          Text('${active.detail} · ${repo.storage().filesInVault} filed · ${repo.ownWaiting} pending',style:t.bodySmall),
          if (active.team)
            Text(repo.teamError ?? 'Members-এর সবাই এই vault-এর একই নথির তালিকা দেখেন। File থাকে যিনি যোগ করেছেন তাঁর device আর Drive-এ।',
                style: t.bodySmall?.copyWith(color: repo.teamError == null ? palette.dim : palette.amber)),
        ])),
        if (!active.team)
          IconButton(tooltip: 'Rename vault', onPressed:busy ? null : () => _editVault(repo),
            icon: const Icon(Icons.edit_outlined, size:20)),
      ]),
      if (others.isNotEmpty) ...[
        const Divider(height: 26),
        Text('Switch vault', style:t.bodySmall),
        for (final s in others)
          entry(null, s.name, busy ? null : () => repo.switchSpace(s.id), note: s.detail, logo: s),
      ],
      const Divider(height: 26),
      entry(Icons.add_business_outlined,'Add business', busy ? null : () => _editVault(repo,create:'company'),
        note:'Trade License বা BIN চিনতে পারলে আলাদা Business vault তৈরি হবে।'),
      entry(Icons.create_new_folder_outlined,'Add personal vault',busy ? null : () => _editVault(repo,create:'personal'),
        note:'নিজের বা পরিবারের জন্য বিনামূল্যে।'),
      const Divider(height: 22),
      entry(Icons.group_outlined,'Manage members', widget.onOpenMembers,
        note:'Owner সহ ১০ জন। যাঁদের যোগ করবেন, তাঁরা team vault-এ একই নথির তালিকা দেখবেন। এই device-এর নিজের vault কারও সাথে share হয় না।'),
    ]));
  }

  /// The person's photo, with buttons to set or remove it.
  Widget _photo(LiveRepository repo) {
    final has = repo.hasPicture(PictureStore.profileSlot);
    final name = repo.displayName.trim().isNotEmpty ? repo.displayName.trim() : (widget.cloud?.email?.split('@').first ?? 'Guest');
    return Row(children: [
      ProfileAvatar(name: name, repository: repo, size: 72),
      const SizedBox(width: 16),
      Expanded(child: Wrap(spacing: 8, runSpacing: 8, children: [
        SecondaryButton(label: has ? 'Change photo' : 'Upload photo', icon: Icons.photo_camera_outlined, dense: true,
          onPressed: () => widget.run(() => choosePicture(repo, PictureStore.profileSlot))),
        if (has) TextButton(onPressed: () => widget.run(() async {
          await repo.setPicture(PictureStore.profileSlot, null);
          return 'Profile photo সরানো হয়েছে।';
        }), child: const Text('Remove')),
      ])),
    ]);
  }

  /// Every company of this profile: its logo, and a tap to open it.
  Widget _companies(LiveRepository repo) {
    final palette = Palette.of(context);
    final t = Theme.of(context).textTheme;
    final busy = repo.busyMessage != null;
    return Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text('Your companies', style: t.titleLarge)),
      const SizedBox(height: 6),
      Text('নামে চাপ দিলে সেই company খুলবে, camera icon-এ চাপ দিলে logo বসবে। Photo ও logo শুধু এই device-এ থাকে।', style: t.bodySmall),
      const SizedBox(height: 10),
      for (final s in repo.spaces)
        ListTile(
          key: ValueKey('company-${s.id}'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.control)),
          selected: s.id == repo.activeId,
          selectedTileColor: palette.selection,
          leading: SpaceLogo(repository: repo, space: s, size: 40),
          title: Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleMedium),
          subtitle: Text(s.id == repo.activeId ? '${s.detail} · এখন খোলা' : s.detail, style: t.bodySmall),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (repo.hasPicture(s.id))
              IconButton(tooltip: 'Remove logo', icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => widget.run(() async {
                  await repo.setPicture(s.id, null);
                  return '${s.name}-এর logo সরানো হয়েছে।';
                })),
            IconButton(tooltip: repo.hasPicture(s.id) ? 'Change logo' : 'Upload logo',
              icon: Icon(Icons.add_a_photo_outlined, size: 20, color: palette.accent),
              onPressed: () => widget.run(() => choosePicture(repo, s.id))),
          ]),
          onTap: busy || s.id == repo.activeId ? null : () => repo.switchSpace(s.id),
        ),
      const Divider(height: 22),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: SizedBox(width: 40, child: Icon(Icons.add_business_outlined, color: palette.accent)),
        title: Text('Add business', style: t.titleMedium),
        onTap: busy ? null : () => _editVault(repo, create: 'company'),
      ),
    ]));
  }

  Future<void> _confirmDrive(DocumentRepository repo) async {
    final count = repo.storage().waitingForCloud;
    final connect = await showGlideDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect and sync?'),
        content: Text('$count filed documents are waiting. New filings will also sync to the Google account you choose until you disconnect or reload.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          PrimaryButton(label: 'Continue', onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (mounted && connect == true) widget.run(repo.connectCloud);
  }

  Future<void> _confirmOneDrive(LiveRepository repo) async {
    final count = repo.storage().waitingForOneDrive;
    final connect = await showGlideDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect OneDrive?'),
        content: Text('$count filed documents are waiting. SmartDocs uses least-scope AppFolder access (Apps/RAR SmartDocs) and checks SHA-256 after upload.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          PrimaryButton(label: 'Continue', onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (mounted && connect == true) widget.run(repo.connectOneDrive);
  }

  Future<void> _connectWebDavDialog(LiveRepository repo) async {
    var url = repo.webDavSavedUrl;
    var user = repo.webDavSavedUser;
    var pass = '';
    final form = GlobalKey<FormState>();
    final ok = await showGlideDialog<bool>(
      context: context,
      builder: (ctx) {
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(ctx, true);
        }
        return AlertDialog(
          title: const Text('Connect WebDAV / Nextcloud'),
          scrollable: true,
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('নিজস্ব Nextcloud বা অফিস NAS-এর HTTPS WebDAV ঠিকানা দিন। Password শুধু এই session-এর memory-তে থাকে, কোথাও save হয় না।'),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: url,
                  autofocus: url.isEmpty,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'WebDAV HTTPS URL',
                    hintText: 'https://cloud.example.com/remote.php/dav/files/user/',
                  ),
                  onChanged: (v) => url = v,
                  validator: (v) {
                    final s = v?.trim() ?? '';
                    if (s.isEmpty) return 'Enter your WebDAV HTTPS URL';
                    if (!s.startsWith('https://')) return 'Use an https:// URL';
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  initialValue: user,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Username (optional)'),
                  onChanged: (v) => user = v,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  obscureText: true,
                  autofocus: url.isNotEmpty,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(labelText: 'App Password (session only)'),
                  onChanged: (v) => pass = v,
                  onFieldSubmitted: (_) => submit(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            PrimaryButton(label: 'Connect', onPressed: submit),
          ],
        );
      },
    );
    if (!mounted || ok != true) return;
    widget.run(() => repo.connectWebDav(serverUrl: url, username: user, password: pass));
  }

  Future<void> _connectDropboxDialog(LiveRepository repo) async {
    var token = '';
    final form = GlobalKey<FormState>();
    final ok = await showGlideDialog<bool>(
      context: context,
      builder: (ctx) {
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(ctx, true);
        }
        return AlertDialog(
          title: const Text('Connect Dropbox'),
          scrollable: true,
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Dropbox App Console থেকে পাওয়া scoped Access Token দিন। Token শুধু এই session-এর memory-তে থাকে এবং প্রতিটি file Dropbox content_hash দিয়ে যাচাই করা হয়।'),
                const SizedBox(height: 14),
                TextFormField(
                  obscureText: true,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(labelText: 'Dropbox Access Token (session only)'),
                  onChanged: (v) => token = v,
                  onFieldSubmitted: (_) => submit(),
                  validator: (v) => (v == null || v.trim().length < 16) ? 'Enter a valid Dropbox access token' : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            PrimaryButton(label: 'Connect', onPressed: submit),
          ],
        );
      },
    );
    if (!mounted || ok != true) return;
    widget.run(() => repo.connectDropbox(token));
  }

  Future<String?> _askNewPassphrase({required String title}) async {
    var pass = '';
    final form = GlobalKey<FormState>();
    return showGlideDialog<String>(
      context: context,
      builder: (ctx) {
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(ctx, pass);
        }
        return AlertDialog(
          title: Text(title),
          scrollable: true,
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('AES-256-GCM encryption (PBKDF2-SHA256). আপনার passphrase কোথাও সংরক্ষণ করা হয় না — ভুলে গেলে এই backup খোলা যাবে না।'),
                const SizedBox(height: 14),
                TextFormField(
                  obscureText: true,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Backup passphrase (min 8 chars)'),
                  onChanged: (v) => pass = v,
                  validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirm passphrase'),
                  onFieldSubmitted: (_) => submit(),
                  validator: (v) => v != pass ? 'Passphrases do not match' : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: submit, child: const Text('Encrypt')),
          ],
        );
      },
    );
  }

  Future<String?> _askUnlockPassphrase() async {
    if (!mounted) return null;
    var pass = '';
    return showGlideDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Encrypted backup'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('এই backup-টি encrypted (.smartdocs.enc)। খুলতে আপনার passphrase দিন।'),
            const SizedBox(height: 12),
            TextField(
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Passphrase'),
              onChanged: (v) => pass = v,
              onSubmitted: (_) => Navigator.pop(ctx, pass),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, pass), child: const Text('Unlock')),
        ],
      ),
    );
  }

  Future<bool> _confirmRestore(LiveRepository repo, String source, int count) async {
    if (!mounted) return false;
    return await showGlideDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Restore $count files?'),
        content: Text('From $source to ${repo.workspace.name}. Only restore your own backups. Reconnect cloud storage after review.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restore')),
        ],
      ),
    ) ?? false;
  }

  Future<void> _restoreFromGoogleDrive(LiveRepository repo) async {
    widget.run(() async {
      final versions = await repo.listGoogleDriveBackups();
      if (!mounted) return null;
      if (versions.isEmpty) {
        return 'Google Drive-এ RAR SmartDocs → ${repo.workspace.name} → Backups ফোল্ডারে কোনো backup পাওয়া যায়নি।';
      }
      final picked = await showGlideDialog<CloudBackupEntry>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Select Google Drive backup'),
          content: SizedBox(
            width: 440,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final entry in versions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(entry.encrypted ? Icons.lock_outline_rounded : Icons.backup_outlined),
                    title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${formatWhen(entry.modifiedAt.toLocal())} · ${formatSize(entry.size)}${entry.encrypted ? " · Encrypted" : " · Unencrypted"}'),
                    onTap: () => Navigator.pop(ctx, entry),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ],
        ),
      );
      if (picked == null || !mounted) return null;
      return repo.restoreFromGoogleDrive(
        picked,
        (source, count) => _confirmRestore(repo, source, count),
        askPassphrase: _askUnlockPassphrase,
      );
    });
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

  // Signed-out visitors see the tab too, so the owner can find where the
  // mail server goes before signing in. Invited members never see it.
  bool get _showEmailTab {
    final cloud = widget.cloud;
    if (cloud == null || !cloud.enabled || widget.repository.isSample) return false;
    return cloud.state != CloudState.signedIn || cloud.isPlatformAdmin;
  }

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
          SecondaryButton(label: 'Members', icon: Icons.group_outlined, onPressed: widget.onOpenMembers),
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
            size: 18, color: m == null ? Palette.of(context).muted : (m.failing ? Palette.of(context).red : Palette.of(context).green)),
        const SizedBox(width: 8),
        Expanded(child: Text(status, style: t.bodySmall)),
      ]),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        ActionChip(label: const Text('Hostinger'), onPressed: _hostinger),
        ActionChip(label: const Text('Gmail'), onPressed: _gmail),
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
          style: monoStyle(context).copyWith(fontSize: 12)),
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
          label: 'Send test',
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

    Widget section(String title, List<Widget> children) => Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              Text(title, style: t.titleLarge),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        );

    // On a phone the controls use the full panel width instead of sitting
    // indented beside the icon, so choices and buttons fit on fewer rows.
    final narrowLine = MediaQuery.sizeOf(context).width < 600;
    Widget line(IconData icon, String title, String body, {Widget? action}) {
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(body, style: t.bodySmall),
          if (action != null && !narrowLine) ...[const SizedBox(height: 10), action],
        ],
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconTile(icon: icon, size: 36, color: Palette.of(context).accent),
                const SizedBox(width: 14),
                Expanded(child: text),
              ],
            ),
            if (action != null && narrowLine) ...[
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerLeft, child: action),
            ],
          ],
        ),
      );
    }

    final live = repo is LiveRepository ? repo : null;
    final lasting = live?.driveCanStayLinked ?? false;
    final account = live?.driveAccount;
    final linked = live?.driveLinked ?? false;
    final driveText = !s.configured
        ? 'Google-এর Client ID যুক্ত হলে এখানে "Connect" চালু হবে। ততক্ষণ file এই browser-এ থাকে, আর Export ZIP দিয়ে যেকোনো সময় নামাতে পারেন।'
        : s.connected
            ? 'যুক্ত${account == null ? '' : ' ($account)'}। ${s.inCloud}টা file Drive-এ যাচাই করা, ${s.waitingForCloud}টা বাকি।'
                '${linked ? ' দিনের পর দিন connect থাকবে, নিজে নিজে নতুন অনুমতি নেয়।' : lasting && (live?.driveLinkMissing ?? false) ? ' এখন প্রায় ১ ঘণ্টার connect। দিনের পর দিন রাখতে "Stay linked" একবার চাপুন।' : lasting ? ' দিনের পর দিনের link মিলিয়ে দেখছি…' : ' Sign in করলে Drive দিনের পর দিন connect থাকবে; না হলে প্রায় ১ ঘণ্টা।'}'
            : 'App শুধু নিজের বানানো "RAR SmartDocs" folder আর তার ভেতরের file দেখতে পায়। আপনার Drive-এর বাকি কিছুতে হাত দেয় না।'
                '${lasting ? ' একবার connect করলেই দিনের পর দিন connect থাকবে।' : ''}';

    final tabs = widget.preferences
        ? ['Profile','Workspace','Appearance','Backup','App']
        : ['Storage','Import',if (_showEmailTab) 'Email'];
    final sections = <Widget>[
      if (_tab == 'Import') section('File কোথা থেকে আসবে', [
        line(Icons.upload_file_outlined, 'এই device থেকে file',
            'ছবি (JPG, PNG, WebP), VCF আর PDF, একবারে অনেকগুলো। Window-এ টেনে এনে ছাড়লেও হয়।',
            action: SecondaryButton(label: 'Add files', onPressed: busy ? null : () => widget.run(() => repo.addFiles()))),
        line(Icons.folder_open_outlined, 'Folder scan (PC বা laptop)',
            'একটা folder বাছুন, যেমন Downloads বা অফিসের document folder। ভেতরের সব sub-folder সহ ছবি আর PDF নেওয়া হয়। একই file দুবার এলে বাদ যায়।',
            action: SecondaryButton(label: 'Scan folder', onPressed: busy ? null : () => widget.run(() => repo.addFiles(folder: true)))),
        line(Icons.document_scanner_outlined, 'Camera scan',
            'Phone-এর camera দিয়ে কাগজের নথির এক বা একাধিক পাতার ছবি তুলুন। পাতা ঘোরানো, বাদ দেওয়া আর পরিষ্কার করার পর একটা PDF হয়ে vault-এ যায়।',
            action: SecondaryButton(label: 'Camera scan', onPressed: busy ? null : () => widget.run(repo.scanDocument))),
        line(Icons.chat_outlined, 'WhatsApp',
            'Android: App ট্যাব থেকে SmartDocs install করুন। তারপর WhatsApp-এ ছবি বা PDF ধরে রেখে Share → SmartDocs চাপলে নথি সরাসরি vault-এ আসে। '
                'Computer: WhatsApp Desktop বা Web থেকে Download করে Downloads folder scan করুন। '
                'প্রতিটা নতুন file নিজে থেকে আনতে WhatsApp Business API লাগবে (Meta-র অনুমোদন দরকার)।'),
        line(Icons.phone_android_outlined, 'Phone (Android, iPhone)',
            'Phone-এর browser-এ এই site খুলে Add files বা Camera scan ব্যবহার করুন। Install করলে app-এর মতো আলাদা window-এ খোলে, internet না থাকলেও খোলে। iPhone-এ Share → Add to Home Screen।'),
      ]),
      if (_tab == 'Storage') ...[
        section('Storage & Sync', [
          line(
            Icons.storage_outlined,
            'এই browser (Offline copy)',
            '${s.filesInVault}টা file · ${formatSize(s.bytesInVault)}। Browser-এর data মুছলে এটাও মুছবে, তাই cloud বা encrypted backup রাখুন।',
            action: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (repo is LiveRepository)
                  FutureBuilder<StorageQuota?>(
                    // Asked once per visit: a new question on every rebuild
                    // made the line vanish and return, shifting the page.
                    future: _quota ??= repo.localStorageQuota(),
                    builder: (ctx, snap) {
                      final q = snap.data;
                      if (q == null || q.quotaBytes <= 0) return const SizedBox.shrink();
                      final ratio = (q.usedBytes / q.quotaBytes).clamp(0.0, 1.0);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Browser storage: ${formatSize(q.usedBytes)} used of ${formatSize(q.quotaBytes)}',
                              style: t.bodySmall,
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(value: ratio, minHeight: 5),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                SecondaryButton(
                  label: 'Export ZIP',
                  icon: Icons.archive_outlined,
                  onPressed: busy ? null : () => widget.run(repo.exportZip),
                ),
              ],
            ),
          ),
          if (repo is LiveRepository) ...[
            const Divider(),
            line(
              Icons.hub_outlined,
              'Primary storage & Secondary backup cloud',
              'প্রতিটি vault-এর জন্য Primary ও Secondary cloud আলাদাভাবে বেছে নিন। Provider বদলালে Sync & Migrate চাপলেই সব নথি নতুন cloud-এ চলে যাবে।',
              action: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Primary storage', style: t.labelMedium),
                  const SizedBox(height: 8),
                  ChoiceGrid<CloudProvider>(
                    options: CloudProvider.values,
                    selected: repo.primaryStorage,
                    label: (p) => p.label,
                    onSelected: busy ? null : repo.setPrimaryStorage,
                  ),
                  const SizedBox(height: 14),
                  Text('Secondary backup cloud', style: t.labelMedium),
                  const SizedBox(height: 8),
                  ChoiceGrid<CloudProvider>(
                    options: [
                      CloudProvider.local,
                      for (final p in CloudProvider.values.where((c) => c != CloudProvider.local && c != repo.primaryStorage)) p,
                    ],
                    selected: repo.secondaryStorage,
                    label: (p) => p == CloudProvider.local ? 'None' : p.label,
                    onSelected: busy ? null : repo.setSecondaryStorage,
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-sync new filings'),
                    subtitle: Text(
                      'চালু থাকলে নতুন file approve বা auto-file হলেই connected cloud-গুলোতে folder অনুযায়ী sync হবে।',
                      style: t.bodySmall,
                    ),
                    value: repo.autoSync,
                    onChanged: busy ? null : repo.setAutoSync,
                  ),
                  if (s.connected || s.oneDriveConnected || s.webDavConnected || s.dropboxConnected) ...[
                    const SizedBox(height: 6),
                    PrimaryButton(
                      label: 'Sync all',
                      icon: Icons.sync_rounded,
                      onPressed: busy ? null : () => widget.run(repo.syncAllClouds),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const Divider(),
          line(
            Icons.cloud_outlined,
            'Google Drive (আপনার নিজের)',
            driveText,
            action: s.configured
                ? ButtonRow(children: [
                    PrimaryButton(
                      dense: true,
                      label: s.connected ? 'Sync now' : 'Connect Drive',
                      icon: Icons.cloud_upload_outlined,
                      onPressed: busy || repo.isSample
                          ? null
                          : () {
                              if (s.connected) {
                                widget.run(repo.syncToCloud);
                              } else {
                                _confirmDrive(repo);
                              }
                            },
                    ),
                    // Only when the server has answered that no lasting link
                    // exists: never as a guess while the app is still asking.
                    if (repo is LiveRepository && s.connected && lasting && !linked && repo.driveLinkMissing)
                      SecondaryButton(
                        label: 'Stay linked',
                        icon: Icons.all_inclusive_rounded,
                        dense: true,
                        onPressed: busy ? null : () => widget.run(repo.keepDriveConnected),
                      ),
                    if (repo is LiveRepository && s.connected)
                      SecondaryButton(
                        label: 'Disconnect',
                        icon: Icons.link_off_rounded,
                        dense: true,
                        onPressed: busy ? null : () => widget.run(repo.disconnectCloud),
                      ),
                  ])
                : null,
          ),
          if (repo is LiveRepository) ...[
            const Divider(),
            line(
              Icons.cloud_queue_outlined,
              'Microsoft OneDrive (AppFolder)',
              !s.oneDriveConfigured
                  ? 'OneDrive integration এই environment-এ চালু নেই।'
                  : s.oneDriveConnected
                      ? 'যুক্ত। ${s.inOneDrive}টা file OneDrive-এ SHA-256 যাচাই করা, ${s.waitingForOneDrive}টা বাকি (Apps/RAR SmartDocs/${repo.workspace.name})।'
                      : 'App শুধু Apps/RAR SmartDocs ফোল্ডারে category ও year অনুযায়ী নথি সাজিয়ে রাখে। আপনার OneDrive-এর বাকি ফাইলে হাত দেয় না।',
              action: s.oneDriveConfigured
                  ? ButtonRow(
                      children: [
                        PrimaryButton(
                          label: s.oneDriveConnected ? 'Sync now' : 'Connect OneDrive',
                    dense: true,
                          icon: Icons.cloud_upload_outlined,
                          onPressed: busy
                              ? null
                              : () {
                                  if (s.oneDriveConnected) {
                                    widget.run(repo.syncToOneDrive);
                                  } else {
                                    _confirmOneDrive(repo);
                                  }
                                },
                        ),
                        if (s.oneDriveConnected)
                          SecondaryButton(
                            label: 'Disconnect',
                      dense: true,
                            icon: Icons.link_off_rounded,
                            onPressed: busy ? null : () => widget.run(repo.disconnectOneDrive),
                          ),
                      ],
                    )
                  : null,
            ),
            const Divider(),
            line(
              Icons.dns_outlined,
              'WebDAV / Nextcloud (Self-hosted / Office NAS)',
              s.webDavConnected
                  ? 'যুক্ত। ${s.inWebDav}টা file WebDAV-এ SHA-256 যাচাই করা, ${s.waitingForWebDav}টা বাকি (RAR SmartDocs/${repo.workspace.name})।'
                  : 'নিজস্ব অফিস সার্ভার, NAS বা Nextcloud-এ HTTPS দিয়ে category অনুযায়ী নথি সংরক্ষণ ও SHA-256 readback যাচাই করুন। Reload-এর পরও connect থাকে; Disconnect চাপলে এই device থেকে password মুছে যায়।',
              action: ButtonRow(
                children: [
                  PrimaryButton(
                    label: s.webDavConnected ? 'Sync now' : 'Connect WebDAV',
                    dense: true,
                    icon: Icons.cloud_upload_outlined,
                    onPressed: busy
                        ? null
                        : () {
                            if (s.webDavConnected) {
                              widget.run(repo.syncToWebDav);
                            } else {
                              _connectWebDavDialog(repo);
                            }
                          },
                  ),
                  if (s.webDavConnected)
                    SecondaryButton(
                      label: 'Disconnect',
                      dense: true,
                      icon: Icons.link_off_rounded,
                      onPressed: busy ? null : () => widget.run(repo.disconnectWebDav),
                    ),
                ],
              ),
            ),
            const Divider(),
            line(
              Icons.cloud_done_outlined,
              'Dropbox (Alternative Cloud)',
              s.dropboxConnected
                  ? 'যুক্ত (${repo.dropboxAccountLabel})। ${s.inDropbox}টা file Dropbox-এ content_hash যাচাই করা, ${s.waitingForDropbox}টা বাকি (/RAR SmartDocs/${repo.workspace.name})।'
                  : 'Dropbox-এ category ও year অনুযায়ী folder করে নথি sync করুন। প্রতিটি file Dropbox content_hash দিয়ে যাচাই হয়। Reload-এর পরও connect থাকে; Disconnect চাপলে token মুছে যায়।',
              action: ButtonRow(
                children: [
                  PrimaryButton(
                    label: s.dropboxConnected ? 'Sync now' : 'Connect Dropbox',
                    dense: true,
                    icon: Icons.cloud_upload_outlined,
                    onPressed: busy
                        ? null
                        : () {
                            if (s.dropboxConnected) {
                              widget.run(repo.syncToDropbox);
                            } else {
                              _connectDropboxDialog(repo);
                            }
                          },
                  ),
                  if (s.dropboxConnected)
                    SecondaryButton(
                      label: 'Disconnect',
                      dense: true,
                      icon: Icons.link_off_rounded,
                      onPressed: busy ? null : () => widget.run(repo.disconnectDropbox),
                    ),
                ],
              ),
            ),
          ],
          const Divider(),
          Text('Cloud connect করলে filed documents category অনুযায়ী upload ও checksum যাচাই হবে।', style: t.bodySmall),
        ]),
        if (repo is LiveRepository) ...[
          const SizedBox(height: Space.lg),
          section('Team Vault Privacy & Access', [
            line(
              Icons.admin_panel_settings_outlined,
              'Restricted categories · Owner & Admin only',
              'Team Vault-এ NID, Passport, Bank, Medical, Deed, Visa, Birth/Marriage ও Identity নথি শুধু Owner ও Admin দেখতে ও যোগ করতে পারবেন (Supabase RLS দ্বারা সুরক্ষিত)। Uploader ও Viewer এগুলো দেখতে পারবেন না।',
            ),
            const Divider(),
            Text(
              'Team Vault-এ মূল ফাইল কখনোই Supabase-এ যায় না। নিচের policy ঠিক করে OCR থেকে পড়া লেখা (সর্বোচ্চ ৪,০০০ অক্ষর) Supabase-এ sync হবে কি না।',
              style: t.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final policy in OcrSyncPolicy.values)
                  ChoiceChip(
                    label: Text(policy.label),
                    selected: repo.ocrSyncPolicy == policy,
                    onSelected: busy ? null : (_) => repo.setOcrSyncPolicy(policy),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(repo.ocrSyncPolicy.note, style: t.bodySmall),
          ]),
        ],
      ],
      if (_tab == 'Email' && !repo.isSample && widget.cloud != null)
        ListenableBuilder(
          listenable: widget.cloud!,
          builder: (context, _) => section('Email server (SMTP)', _mailServer(t)),
        ),
      if (_tab == 'Profile' && repo is LiveRepository)
        section('Profile information', [
          _photo(repo),
          const SizedBox(height: 16),
          Text(widget.cloud?.email ?? 'Guest · this browser', style: t.titleMedium),
          const SizedBox(height: 6),
          Text('নাম ও ফোন এই browser-এ এই profile-এর জন্য সংরক্ষিত থাকবে। Sign-in email অপরিবর্তিত থাকবে।', style: t.bodySmall),
          const SizedBox(height: 18),
          TextField(controller: _display, maxLength: 60, decoration: const InputDecoration(labelText: 'Display name', prefixIcon: Icon(Icons.person_outline))),
          const SizedBox(height: 8),
          TextField(controller: _phone, maxLength: 24, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)', prefixIcon: Icon(Icons.phone_outlined))),
          const SizedBox(height: 10),
          PrimaryButton(label: 'Save', icon: Icons.check, onPressed: () => widget.run(() async {
            if (_display.text.trim().isEmpty) return 'Enter a display name.';
            if (!RegExp(r'^[0-9০-৯ +()-]*$').hasMatch(_phone.text)) return 'Check your phone number.';
            repo.editProfile(_display.text, _phone.text);
            return 'Profile saved on this device.';
          })),
        ]),
      if (_tab == 'Profile' && repo is LiveRepository) ...[
        const SizedBox(height: Space.lg),
        _companies(repo),
      ],
      if (_tab == 'Appearance') section('Colour theme', [
        Text('Dark is the default. System default follows your device. Your choice is saved here.', style: t.bodySmall),
        const SizedBox(height: 14),
        for (final (value, label, icon) in [
          (ThemeMode.system, 'System default', Icons.brightness_auto_outlined),
          (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
          (ThemeMode.light, 'Light', Icons.light_mode_outlined),
        ])
          ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: Icon(icon), title: Text(label),
            trailing: Icon(widget.mode == value ? Icons.check_circle : Icons.circle_outlined,
              color: widget.mode == value ? Palette.of(context).accent : Palette.of(context).dim),
            onTap: () => widget.onTheme(value)),
      ]),
      if (_tab == 'Backup' && repo is LiveRepository)
        section('Backup & restore', [
          Text('${repo.workspace.name} · ${repo.storage().filesInVault} filed · ${repo.ownWaiting} pending'),
          const SizedBox(height: 10),
          line(
            Icons.schedule_outlined,
            'Backup schedule reminder',
            repo.backupScheduleStatus,
            action: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final sched in BackupSchedule.values)
                  ChoiceChip(
                    label: Text(sched.label),
                    selected: repo.backupSchedule == sched,
                    onSelected: busy ? null : (_) => repo.setBackupSchedule(sched),
                  ),
              ],
            ),
          ),
          const Divider(),
          line(
            Icons.enhanced_encryption_outlined,
            'Encrypted backup (Recommended)',
            'AES-256-GCM encrypted .smartdocs.enc · Originals, OCR, categories, expiry & review status (128 MiB max). Protected by your passphrase.',
            action: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PrimaryButton(
                  label: 'Encrypted',
                  icon: Icons.lock_outline_rounded,
                  onPressed: busy
                      ? null
                      : () async {
                          final pass = await _askNewPassphrase(title: 'Create encrypted backup');
                          if (pass != null && mounted) {
                            widget.run(() => repo.backup(passphrase: pass));
                          }
                        },
                ),
                SecondaryButton(
                  label: 'Plain',
                  onPressed: busy ? null : () => widget.run(() => repo.backup()),
                ),
              ],
            ),
          ),
          const Divider(),
          if (repo.teamWorkspaceId == null)
            line(Icons.data_object, 'Vault database · JSON',
              'Local vault only. Includes originals and OCR. Unencrypted. Import on another device using Restore backup. Use binary backup above 90 MiB.',
              action: SecondaryButton(label: 'Export JSON', onPressed: busy ? null : () => widget.run(() => repo.backup(jsonFile: true)))),
          if (repo.teamWorkspaceId == null) ...[
            const Divider(),
            line(Icons.cloud_upload_outlined, 'Cloud backup',
              'Originals and OCR · 128 MiB maximum. Use encrypted backup for sensitive documents. Google Drive uses the connected account; Microsoft OneDrive opens account picker.',
              action: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final target in BackupTarget.values)
                    ChoiceChip(label: Text(target.label), selected: repo.backupTarget == target,
                      onSelected: busy ? null : (_) => repo.chooseBackupTarget(target)),
                ]),
                const SizedBox(height: 12),
                Text('Last verified on this device',style:t.bodySmall),
                Text('Google Drive · ${repo.lastVerified("google")}'),
                Text('OneDrive · ${repo.lastVerified("microsoft")}'),
                const SizedBox(height: 12),
                if (!s.connected && repo.backupTarget != BackupTarget.microsoft)
                  Text('Connect Google Drive in Sources & storage first.',style:t.bodySmall),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (one.available || repo.backupTarget == BackupTarget.google)
                      PrimaryButton(
                        label: 'Cloud backup',
                        icon: Icons.lock_outline_rounded,
                        onPressed: busy || (!s.connected && repo.backupTarget != BackupTarget.microsoft)
                            ? null
                            : () async {
                                final name = repo.workspace.name;
                                final target = repo.backupTarget;
                                final pass = await _askNewPassphrase(title: 'Encrypted backup to ${target.label}');
                                if (pass != null && mounted && repo.workspace.name == name && repo.backupTarget == target) {
                                  widget.run(() => repo.backupToCloud(one.upload, passphrase: pass));
                                }
                              },
                      ),
                    if (one.available || repo.backupTarget == BackupTarget.google)
                      SecondaryButton(
                        label: 'Back up',
                        onPressed: busy || (!s.connected && repo.backupTarget != BackupTarget.microsoft)
                            ? null
                            : () async {
                                final name = repo.workspace.name;
                                final target = repo.backupTarget;
                                final ok = await showGlideDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text('Back up $name?'),
                                    content: Text('Upload unencrypted originals, pending files and OCR to ${target.label}? Only use accounts you trust.'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Back up')),
                                    ],
                                  ),
                                );
                                if (ok == true && mounted && repo.workspace.name == name && repo.backupTarget == target) {
                                  widget.run(() => repo.backupToCloud(one.upload));
                                }
                              },
                      ),
                  ],
                ),
              ])),
            line(
              Icons.folder_outlined,
              'Restore from Google Drive',
              s.connected
                  ? 'RAR SmartDocs → ${repo.workspace.name} → Backups থেকে যেকোনো আগের version বেছে সরাসরি restore করুন (encrypted ও unencrypted উভয়ই)।'
                  : 'সরাসরি restore করতে আগে Sources & storage-এ Google Drive connect করুন, অথবা Drive থেকে .smartdocs/.smartdocs.enc ফাইল ডাউনলোড করে নিচের Restore backup ব্যবহার করুন।',
              action: s.connected
                  ? SecondaryButton(
                      label: 'From Drive',
                      icon: Icons.history_rounded,
                      onPressed: busy ? null : () => _restoreFromGoogleDrive(repo),
                    )
                  : null,
            ),
            if (one.available)
              line(Icons.cloud_download_outlined, 'Restore from OneDrive',
                'Select a verified backup (.smartdocs or .smartdocs.enc). Existing documents stay unchanged.',
                action: SecondaryButton(label: 'Choose file', onPressed: busy ? null : () => widget.run(() => repo.restore(
                  (source, count) => _confirmRestore(repo, source, count),
                  cloudPick: one.pick,
                  askPassphrase: _askUnlockPassphrase,
                )))),
          ],
          line(Icons.restore_rounded, 'Restore from this device',
            'Local vault-এ .smartdocs, .smartdocs.enc (encrypted) অথবা .json বেছে নিন। একই ধরনের vault বাছুন। যাচাই শেষে নতুন file যোগ হবে। পুরোনো file বদলাবে না।',
            action: SecondaryButton(label: 'Restore', onPressed: busy ? null : () => widget.run(() => repo.restore(
              (source, count) => _confirmRestore(repo, source, count),
              askPassphrase: _askUnlockPassphrase,
            )))),
        ]),
      if (_tab == 'App' && repo is LiveRepository)
        section('RAR SmartDocs · v$currentAppVersion', [
          line(
            Icons.system_update_alt_rounded,
            'App updates & cache',
            'নতুন ভার্সন deploy হলে নিচে Update popup আসবে। Clear cache করলে শুধু app cache মুছে নতুন ভার্সন লোড হবে — আপনার vault-এর ফাইল ও settings নিরাপদ থাকবে।',
            action: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SecondaryButton(
                  label: 'Check updates',
                  icon: Icons.refresh_rounded,
                  onPressed: busy
                      ? null
                      : () => widget.run(() async {
                            final next = await repo.bridge.checkForUpdate();
                            if (next != null && next.isNotEmpty) {
                              return 'নতুন update (v$next) পাওয়া গেছে — নিচের Update বাটনে চাপ দিন।';
                            }
                            return 'আপনি সর্বশেষ সংস্করণে (v$currentAppVersion) আছেন।';
                          }),
                ),
                SecondaryButton(
                  label: "What's new",
                  icon: Icons.auto_awesome_outlined,
                  onPressed: () => showWhatsNewDialog(context, highlightVersion: currentAppVersion),
                ),
                OutlinedButton.icon(
                  icon: Icon(Icons.cleaning_services_outlined, size: 18, color: Palette.of(context).red),
                  label: Text('Clear cache', style: TextStyle(color: Palette.of(context).red)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Palette.of(context).red.withAlpha(110)),
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: busy ? null : () => repo.bridge.clearCacheAndReload(),
                ),
              ],
            ),
          ),
          const Divider(),
          line(Icons.install_desktop, 'Install SmartDocs',
            'Browser app · Chrome / Edge menu → Install app. iPhone or iPad → Share → Add to Home Screen.',
            action: PrimaryButton(label:'Install app', onPressed: () => widget.run(repo.bridge.installApp))),
          const Divider(),
          line(Icons.archive_outlined, 'Web download',
            'Hosting ZIP for a web server. Android APK and Windows EXE are not included.',
            action: SecondaryButton(label:'Download web ZIP', onPressed: () => repo.bridge.openLink(
              'https://github.com/ruhulaminrevens/RAR-SmartDocs/releases/download/web-v0.3.0/RAR-SmartDocs-Web-0.3.0.zip'))),
          TextButton(onPressed: () => repo.bridge.openLink('https://github.com/ruhulaminrevens/RAR-SmartDocs/releases'), child: const Text('Release history')),
        ]),
      if (_tab == 'Workspace' && repo is LiveRepository) _workspaces(repo),
    ];
    return PageFrame(children: [
      Semantics(header: true, child: Text(widget.preferences ? 'Settings' : 'Sources & storage',
        style: MediaQuery.sizeOf(context).width < 600 ? t.headlineSmall : t.displaySmall)),
      if (widget.preferences && repo is LiveRepository) _accountCard(repo),
      LayoutBuilder(builder: (ctx, c) {
        final compact = c.maxWidth < 710 || MediaQuery.textScalerOf(ctx).scale(14) > 17;
        final navigation = _navigation(tabs, compact: compact);
        if (compact) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            navigation, const SizedBox(height: Space.lg), ...sections,
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 228, child: navigation),
          const SizedBox(width: Space.xl),
          Flexible(child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: sections),
          )),
        ]);
      }),
    ]);
  }
}
